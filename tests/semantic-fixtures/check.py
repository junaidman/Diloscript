#!/usr/bin/env python3
"""Prepare syntax-valid, semantically labelled stage0 fixtures for the next compiler."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import platform
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/conformance"))
from run import bootstrap, execute, executable, Failure, same

VALUES = {
    "i32": "7",
    "i64": "4294967297",
    "bool": "true",
    "text": '"sample"',
    "bytes": "bytes.alloc(1)",
}


def program(body, routines="", access=""):
    return f"unit semantic;\n{access}{routines}entry main returns i32\n{body}\nend\n"


def fixtures():
    # Named operands have fixed types. No ambiguous contextual integer
    # literals, implicit conversions, or future ownership rules are assumed.
    for target, initial in VALUES.items():
        for actual, value in VALUES.items():
            accept = target == actual
            declarations = f"bind src of {actual} = {value};\n"
            prefix = f"{target}-{actual}"
            yield "initialize-" + prefix, accept, program(
                declarations + f"bind dst of {target} = src;\ngive 0;")
            yield "assign-" + prefix, accept, program(
                declarations + f"vary dst of {target} = {initial};\ndst = src;\ngive 0;")
            yield "argument-" + prefix, accept, program(
                declarations + "take(src);\ngive 0;",
                f"routine take(arg of {target}) returns void\ngive;\nend\n")
            yield "return-" + prefix, accept, program(
                "produce();\ngive 0;",
                f"routine produce() returns {target}\n{declarations}give src;\nend\n")

        # Both dead branches and live branches must be statically checked.
        for condition in ("true", "false"):
            yield f"branch-{target}-{condition}", target == "bool", program(
                f"bind flag of {target} = {initial};\n"
                f"when {condition} then when flag then give 0; end end\ngive 0;")
        yield f"loop-condition-{target}", target == "bool", program(
            f"bind flag of {target} = {initial};\nwhile flag do give 0; end\ngive 0;")

    for label, accepted, body in (
        ("local-name", True, "bind abc of i32 = 0; give abc;"),
        ("unknown-name", False, "bind abc of i32 = 0; give xyz;"),
        ("self-initializer", False, "bind abc of i32 = abc; give 0;"),
        ("immutable", False, "bind abc of i32 = 0; abc = 1; give 0;"),
        ("mutable", True, "vary abc of i32 = 0; abc = 1; give abc;"),
        ("branch-local", False, "when true then bind abc of i32 = 0; end give abc;"),
        ("sibling-local", False, "when false then bind abc of i32 = 0; otherwise give abc; end give 0;"),
        ("sibling-reuse", True, "when false then bind abc of i32 = 0; otherwise bind abc of text = \"x\"; end give 0;"),
        ("loop-local", False, "while false do bind abc of i32 = 0; end give abc;"),
        ("both-returns", True, "when true then give 0; otherwise give 1; end"),
        ("missing-return", False, "when true then give 0; end"),
        ("loop-return", False, "while true do give 0; end"),
        ("bare-return", False, "give;"),
    ):
        yield label, accepted, program(body)

    for access in ("stdout.write", "stderr.write", "stdin.read"):
        call = 'bind s of text = stdin.read_all(0);' if access == "stdin.read" else f'{access}("");'
        for declared in (False, True):
            yield f"capability-{access}-{declared}", declared, program(
                "when false then work(); end give 0;",
                f"routine work() returns void\n{call}\nend\n",
                f"access {access};\n" if declared else "")

    yield "forward-call", True, program("give first();",
        "routine first() returns i32 give later(); end\n"
        "routine later() returns i32 give 0; end\n")
    yield "unknown-routine", False, program("give first();",
        "routine first() returns i32 give other(); end\n"
        "routine later() returns i32 give 0; end\n")
    yield "void-value", False, program("bind x of i32 = noop(); give 0;",
        "routine noop() returns void give; end\n")
    yield "void-statement", True, program("noop(); give 0;",
        "routine noop() returns void give; end\n")


def check(directory, export, timeout):
    compiler = bootstrap(directory, timeout)
    source = subprocess.check_output(["sh", "compiler/ast-source.sh"], cwd=ROOT)
    rc, image, err = execute(compiler, source, timeout)
    if rc or err or not image.startswith(b"\x7fELF"):
        raise Failure(f"AST build failed: {rc}, {err!r}")
    ast = directory / "ast"
    executable(ast, image)
    manifest = []
    seen = set()
    for name, accepted, source in fixtures():
        if name in seen:
            raise Failure("duplicate fixture " + name)
        seen.add(name)
        data = source.encode()
        rc, tree, err = execute(ast, data, timeout)
        if rc or err or not tree.startswith(b"DLA1"):
            raise Failure(f"{name}: not syntax-valid: {rc}, {err!r}")
        same(name + " embedded source", tree[-len(data):], data)
        same(name + " DLA1 verification", execute(ast, tree, timeout), (0, b"", b""))
        rc, out, err = execute(compiler, data, timeout)
        if accepted:
            if rc or err or not out.startswith(b"\x7fELF"):
                raise Failure(f"{name}: stage0 rejected a positive fixture: {rc}, {err!r}")
        elif rc != 2 or out or not err:
            raise Failure(f"{name}: expected stage0 rejection, got {rc}, {err!r}")
        manifest.append({"name": name, "accept": accepted,
                         "source_sha256": hashlib.sha256(data).hexdigest(),
                         "dla1_sha256": hashlib.sha256(tree).hexdigest()})
        # Never treat the stage0 diagnostic as normative for the new checker.
        if export:
            (export / (name + ".dilo")).write_bytes(data)
            (export / (name + ".dla1")).write_bytes(tree)
    if export:
        (export / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    positives = sum(item["accept"] for item in manifest)
    print(f"{len(manifest)} fixture checks passed: {positives} valid, "
          f"{len(manifest)-positives} invalid. All syntax-valid and DLA1 verified.")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--export", type=Path, help="new directory for source, DLA1 and manifest")
    cli.add_argument("--timeout", type=float, default=3)
    args = cli.parse_args()
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        cli.error("native Linux x86-64 required")
    if not math.isfinite(args.timeout) or args.timeout <= 0:
        cli.error("timeout must be finite and positive")
    if args.export:
        args.export.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory(prefix="dilo-semantic-fixtures-") as directory:
        check(Path(directory), args.export, args.timeout)


if __name__ == "__main__":
    try:
        main()
    except (Failure, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f"ERROR {exc}")
