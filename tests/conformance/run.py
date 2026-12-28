#!/usr/bin/env python3
"""Build dilocc0 from hex0 and check native executions. See README.md."""

import argparse
import hashlib
import json
import math
import os
import platform
import resource
import signal
import struct
import subprocess
import sys
import tempfile
from itertools import chain
from pathlib import Path

from cases import cases
from generate import generated
from limits import limits
from model import Case

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SEEDS = ROOT / "bootstrap/experiments/x86_64-linux"
MIB = 1 << 20


class Failure(Exception):
    """A test failure, including differences in binary data."""


def same(label, actual, expected):
    if actual == expected:
        return
    offset = next((i for i, (a, b) in enumerate(zip(actual, expected)) if a != b),
                  min(len(actual), len(expected)))
    start = max(0, offset - 32)
    raise Failure(f"{label} differs at byte {offset}\n"
                  f"    expected ({len(expected)} bytes) {expected[start:start+96]!r}\n"
                  f"    observed ({len(actual)} bytes) {actual[start:start+96]!r}")


def execute(path, data, timeout, *, data_limit=None, bad_read=False):
    """Only run single-process native programs here. Bound even runaway writes."""
    def constrain():
        for kind, cap in ((resource.RLIMIT_CORE, 0), (resource.RLIMIT_FSIZE, 8 * MIB),
                          (resource.RLIMIT_STACK, 8 * MIB), (resource.RLIMIT_AS, 32 * MIB),
                          (resource.RLIMIT_DATA, data_limit or 8 * MIB)):
            hard = resource.getrlimit(kind)[1]
            if hard != resource.RLIM_INFINITY:
                cap = min(cap, hard)
            resource.setrlimit(kind, (cap, cap))
        if bad_read:
            os.close(0)

    with tempfile.TemporaryFile() as out, tempfile.TemporaryFile() as err:
        try:
            process = subprocess.run([path], cwd=path.parent, input=data, stdout=out,
                                     stderr=err, timeout=timeout, preexec_fn=constrain)
        except subprocess.TimeoutExpired:
            raise Failure(f"{path.name} timed out after {timeout:g}s") from None
        if process.returncode < 0:
            number = -process.returncode
            try:
                name = signal.Signals(number).name
            except ValueError:
                name = f"signal {number}"
            raise Failure(f"{path.name} killed by {name}")
        out.seek(0)
        err.seek(0)
        return process.returncode, out.read(), err.read()


def executable(path, payload):
    path.write_bytes(payload)
    path.chmod(0o700)


def bootstrap(directory, timeout):
    """Reassemble each stage twice. No external assembler, linker or compiler."""
    seed = (SEEDS / "hex0.elf").read_bytes()
    previous = directory / "hex0"
    executable(previous, seed)
    stages = [("hex0", SEEDS / "hex0.hex"), ("hex0c", SEEDS / "hex0c.hex")]
    stages.extend((f"hex{i}", SEEDS / f"hex{i}.hexsrc") for i in range(1, 5))
    stages.append(("dilocc0", ROOT / "bootstrap/dilocc0/dilocc0.hex4src"))
    for name, source in stages:
        data = source.read_bytes()
        status, image, error = execute(previous, data, timeout)
        if status != 0 or error or not image.startswith(b"\x7fELF"):
            raise Failure(f"building {name} exited {status}, stderr {error[:200]!r}")
        if name == "hex0":
            same("hex0 reproduction", image, seed)
        else:
            status, repeat, error = execute(previous, data, timeout)
            if status != 0 or error:
                raise Failure(f"rebuilding {name} exited {status}, stderr {error[:200]!r}")
            same(name, repeat, image)
        previous = directory / name
        executable(previous, image)
    print(f"Bootstrap OK through {previous.name}  sha256 {hashlib.sha256(image).hexdigest()}", flush=True)
    return previous


def check_elf(image):
    """Validate the documented stage0 executable layout before execution."""
    if len(image) <= 232 or image[:7] != b"\x7fELF\x02\x01\x01":
        raise Failure(f"invalid or truncated little-endian ELF64 ({len(image)} bytes)")
    if (struct.unpack_from("<HHIQQ", image, 16) != (2, 62, 1, 0x4000e8, 64)
            or struct.unpack_from("<HHH", image, 52) != (64, 56, 3)):
        raise Failure("wrong ELF type, architecture, entry or program header layout")
    # File-backed RX code, zero-filled RW data and a non-executable GNU stack.
    for i, expected in enumerate(((1, 5, 0, 0x400000, len(image), len(image)),
                                  (1, 6, 0, 0x600000, 0, 4096),
                                  (0x6474e551, 6, 0, 0, 0, 0))):
        actual = struct.unpack_from("<IIQQ8xQQ", image, 64 + 56*i)
        if actual != expected:
            raise Failure(f"ELF segment {i} expected {expected}, observed {actual}")


def check(case, compiler, timeout, evidence):
    source = case.program()
    expected = 0 if case.reject is None else 2
    if case.compiler_fault:
        expected = 1
    for attempt in (1, 2):
        label = f"compile-{attempt}"
        status, image, error = execute(compiler, source, timeout,
                                       bad_read=case.compiler_fault == "read",
                                       data_limit=256 * 1024 if case.compiler_fault == "mmap" else None)
        evidence[f"{label}.stdout"] = image
        evidence[f"{label}.stderr"] = error
        if status != expected:
            raise Failure(f"{label} expected exit {expected}, observed {status}, "
                          f"stdout {len(image)} bytes, stderr {error[:200]!r}")
        if case.reject is not None:
            same(f"{label} partial output", image, b"")
        same(f"{label} stderr", error, case.reject or b"")
    if case.reject is not None:
        return
    same("ELF across compilations", image, evidence["compile-1.stdout"])
    check_elf(image)
    if case.expected_image_size is not None and len(image) != case.expected_image_size:
        raise Failure(f"ELF expected {case.expected_image_size} bytes, observed {len(image)}")
    path = compiler.parent / "program"
    executable(path, image)
    status, out, err = execute(path, case.stdin, timeout, data_limit=case.runtime_data_limit)
    evidence.update({"run.stdout": out, "run.stderr": err})
    if status != case.status:
        raise Failure(f"run expected exit {case.status}, observed {status}, "
                      f"stdout {out[:96]!r}, stderr {err[:96]!r}")
    same("run stdout", out, case.stdout)
    same("run stderr", err, case.stderr)


def preserve(root, case, reason, evidence, timeout):
    root.mkdir(parents=True, exist_ok=True)
    label = "".join(c if c.isalnum() or c == "-" else "_" for c in case.name[:48])
    folder = Path(tempfile.mkdtemp(dir=root, prefix=f"{label}-"))
    manifest = dict(name=case.name, timeout=timeout, status=case.status,
                    compiler_fault=case.compiler_fault,
                    runtime_data_limit=case.runtime_data_limit,
                    expected_image_size=case.expected_image_size,
                    reject=None if case.reject is None else case.reject.hex())
    (folder / "case.json").write_text(json.dumps(manifest, indent=2) + "\n")
    (folder / "failure.txt").write_text(f"{reason}\n")
    for name, data in {"source.dilo": case.program(), "stdin": case.stdin,
                       "expected.stdout": case.stdout, "expected.stderr": case.stderr,
                       **evidence}.items():
        (folder / name).write_bytes(data)
    return folder


def replay(folder):
    fields = json.loads((folder / "case.json").read_text())
    if fields["reject"] is not None:
        fields["reject"] = bytes.fromhex(fields["reject"])
    timeout = fields.pop("timeout", 3)
    case = Case(**fields, source=(folder / "source.dilo").read_bytes(),
                stdin=(folder / "stdin").read_bytes(),
                stdout=(folder / "expected.stdout").read_bytes(),
                stderr=(folder / "expected.stderr").read_bytes())
    return case, timeout


def existing():
    # Keep running after a failed script. Kill its subprocess group on timeout.
    scripts = [SEEDS / "test.sh", *sorted(SEEDS.glob("test-*.sh")),
               *sorted((ROOT / "bootstrap/dilocc0").glob("test-*.sh")),
               *sorted((ROOT / "compiler").glob("test-*.sh"))]
    failed = 0
    for script in scripts:
        print(script.relative_to(ROOT), flush=True)
        with subprocess.Popen(["sh", script], cwd=ROOT, start_new_session=True,
                              env={**os.environ, "RUNNER": ""}) as process:
            try:
                status = process.wait(timeout=120)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
                status = "timeout"
        if status:
            print(f"FAIL {script.name} ({status})", file=sys.stderr)
            failed += 1
    print(f"Existing scripts {len(scripts)-failed}/{len(scripts)} passed")
    return failed


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--seed", type=lambda s: int(s, 0), default=0xD110CC0)
    cli.add_argument("--iterations", type=int, default=32, help="rounds of generated cases")
    cli.add_argument("--timeout", type=float, help="seconds per native process (default 3)")
    cli.add_argument("--failures", type=Path, default=HERE / "failures")
    cli.add_argument("--existing", action="store_true", help="also run upstream shell suites")
    select = cli.add_mutually_exclusive_group()
    select.add_argument("--case", help="one exact case name")
    select.add_argument("--replay", type=Path, help="recompile a saved failure directory")
    args = cli.parse_args()
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        cli.error("requires native Linux x86-64")
    if args.replay:
        saved, original_timeout = replay(args.replay)
        if args.timeout is None:
            args.timeout = original_timeout
    if args.timeout is None:
        args.timeout = 3
    if not math.isfinite(args.timeout) or args.timeout <= 0 or args.iterations < 0:
        cli.error("timeout must be finite and positive, iterations nonnegative")
    print(f"Native {platform.platform()} Python {platform.python_version()}", flush=True)
    prior = existing() if args.existing else 0
    if args.replay:
        tests = [saved]
    else:
        print(f"seed={args.seed:#x} iterations={args.iterations}")
        tests = chain(cases(), limits(), generated(args.seed, args.iterations))
    seen = set()
    failed = total = 0
    with tempfile.TemporaryDirectory(prefix="dilocc0-") as directory:
        compiler = bootstrap(Path(directory), args.timeout)
        for case in tests:
            if case.name in seen:
                raise Failure(f"duplicate case {case.name}")
            seen.add(case.name)
            if args.case is not None and args.case != case.name:
                continue
            total += 1
            evidence = {}
            try:
                check(case, compiler, args.timeout, evidence)
            except (Failure, OSError, subprocess.SubprocessError) as exc:
                failed += 1
                folder = preserve(args.failures, case, exc, evidence, args.timeout)
                print(f"FAIL {case.name}  {exc}\n    replay with --replay {folder}", flush=True)
    if not total:
        cli.error(f"no test matched {args.case!r}")
    print(f"Conformance {total - failed}/{total} passed, {failed} failed")
    return int(bool(failed or prior))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (Failure, OSError, subprocess.SubprocessError, ValueError, KeyError) as exc:
        sys.exit(f"ERROR {exc}")
