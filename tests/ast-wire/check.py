#!/usr/bin/env python3
"""Exercise the native DLA1 verifier and DLT1/source input boundary."""

import argparse
from pathlib import Path
import platform
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/conformance"))
from run import bootstrap, execute, executable, Failure, same  # noqa: E402

SOURCE = b"""// note\r\nunit check;
access stdout.write;
routine inc(n of i32) returns i32
    give n+1;
end
entry main returns i32
    bind v of i32 = inc(2);
    when v == 3 then stdout.write("a\\n"); otherwise give 4; end
    give v;
end
"""


def build_ast(directory, timeout):
    compiler = bootstrap(directory, timeout)
    source = subprocess.check_output(["sh", "compiler/ast-source.sh"], cwd=ROOT)
    rc, image, err = execute(compiler, source, timeout)
    if rc or err or not image.startswith(b"\x7fELF"):
        raise Failure(f"AST build failed: exit {rc}, {err[:200]!r}")
    ast = directory / "ast"
    executable(ast, image)
    return ast


def sections(tree, source):
    magic, version, nodes, size = struct.unpack_from("<4sIII", tree)
    if magic != b"DLA1" or version != 1 or nodes < 1 or size != len(source):
        raise Failure("unexpected AST header")
    pos = 16 + 16 * nodes
    magic, version, tokens, pool = struct.unpack_from("<4sIII", tree, pos)
    if magic != b"DLT1" or version != 1 or tokens < 1:
        raise Failure("unexpected token header")
    end = pos + 16 + 32 * tokens + pool
    same("embedded source", tree[end:], source)
    return pos, end


def check(ast, timeout, failures):
    passed = 0

    def invoke(label, data, expected, output=None):
        nonlocal passed
        try:
            status, out, err = execute(ast, data, timeout)
            if status != expected:
                raise Failure(f"expected exit {expected}, got {status}, stderr {err[:200]!r}")
            if output is not None:
                same("stdout", out, output)
            if expected == 0:
                same("stderr", err, b"")
            elif not err:
                raise Failure("rejection without diagnostic")
        except Failure as e:
            failures.mkdir(parents=True, exist_ok=True)
            folder = Path(tempfile.mkdtemp(prefix=label + "-", dir=failures))
            (folder / "input.bin").write_bytes(data)
            (folder / "reason.txt").write_text(str(e) + "\n")
            raise Failure(f"{label}: {e}; input saved to {folder}") from None
        passed += 1
        return out

    tree = invoke("source", SOURCE, 0)
    tok_start, source_start = sections(tree, SOURCE)
    pair = tree[tok_start:]
    invoke("paired", pair, 0, tree)
    invoke("verify", tree, 0, b"")

    # Every proper prefix of both binary containers must fail. Starting
    # at byte 4 retains the complete binary magic; no source ambiguity.
    for name, data in (("dla", tree), ("dlt-source", pair)):
        for length in range(4, len(data)):
            invoke(f"{name}-prefix-{length}", data[:length], 2, b"")
        for suffix in (b"\0", b" ", b"\n", b"extra"):
            invoke(f"{name}-trailing", data + suffix, 2, b"")

    # Test one flipped bit in every byte of metadata, including the
    # embedded tokens and decoded string pool. Source is unchanged, so
    # the only legal reconstructed tree is the original.
    for offset in range(4, source_start):
        corrupt = bytearray(tree)
        corrupt[offset] ^= 1 << (offset % 8)
        invoke(f"dla-bit-{offset}", bytes(corrupt), 2, b"")

    # Mutate every individual header bit (both versions/counts/extents).
    for offset in (*range(4, 16), *range(tok_start + 4, tok_start + 16)):
        for bit in range(8):
            corrupt = bytearray(tree)
            corrupt[offset] ^= 1 << bit
            invoke(f"header-{offset}-{bit}", bytes(corrupt), 2, b"")

    # Relex must reject tokens that are structurally plausible but no
    # longer describe their source.
    for old, new in ((b"inc(2)", b"inc(9)"), (b"v == 3", b"v != 3"),
                     (b'"a\\n"', b'"b\\n"'), (b"stdout.write", b"stdout+write")):
        changed = SOURCE.replace(old, new)
        if changed == SOURCE or len(changed) != len(SOURCE):
            raise Failure("bad source mutation fixture")
        invoke("source-token-mismatch", tree[:source_start] + changed, 2, b"")
        invoke("pair-token-mismatch", tree[tok_start:source_start] + changed, 2, b"")

    # DLT1 does not preserve identifier spelling or comment text.
    # Same-width changes are valid when re-lexing produces equal tokens.
    # They must retain the different original bytes, not be rejected as
    # if the wire format authenticated provenance.
    for old, new in ((b"inc", b"add"), (b"// note", b"// test")):
        changed = SOURCE.replace(old, new)
        expected = tree[:source_start] + changed
        invoke("source-equivalent", changed, 0, expected)
        invoke("pair-equivalent", tree[tok_start:source_start] + changed, 0, expected)
        invoke("tree-equivalent", expected, 0, b"")

    print(f"{passed} AST wire checks passed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--timeout", type=float, default=3)
    parser.add_argument("--failures", type=Path,
                        default=Path(__file__).resolve().parent / "failures")
    args = parser.parse_args()
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        parser.error("native Linux x86-64 required")
    if args.timeout <= 0:
        parser.error("timeout must be positive")
    try:
        with tempfile.TemporaryDirectory(prefix="dilo-ast-wire-") as directory:
            ast = build_ast(Path(directory), args.timeout)
            check(ast, args.timeout, args.failures)
    except Failure as e:
        print(e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
