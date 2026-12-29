# AST wire regression tests

Run on Linux x86-64 from the repository root with Python 3.10+:

```sh
python3 tests/ast-wire/check.py
```

The runner builds `dilocc0` from the existing bootstrap seed and compiles
the Diloscript AST builder. It uses the conformance runner's bounded
native process execution and checks the serialized DLA1 output, not a
Python implementation of the compiler.

The fixture includes routine calls, branching, a decoded string, and
CRLF trivia. The checks cover:

- Both input paths and native tree verification.
- Every proper prefix of the DLA1 and DLT1/source containers after magic.
- Trailing bytes, one flipped bit per metadata byte, and every bit in
  both headers outside their magic fields.
- Source edits that invalidate the accompanying token records.
- Same-width identifier and comment changes that preserve DLT1: the
  tree must retain the changed source. DLA1 provides internal consistency,
  not proof of authorship or authenticity.

Malformed cases must exit 2, write no stdout and produce a diagnostic.
Valid verification must exit 0 with empty stdout and stderr. The first
failure stops the run and preserves its exact input and a reason under
`failures/` (or `--failures DIRECTORY`). Temporary executables and failure
data are not tracked. This tests observable behavior under process limits;
it does not prove memory safety.

This test is independent of the semantic analyzer and does not change
DLA1, DLT1, stage0 or the language grammar.

## Generated tree and source-position regression tests

```sh
python3 tests/ast-wire/shapes.py
python3 tests/ast-wire/shapes.py --seed 20261229 --iterations 256
```

Unlike a round trip through the same parser, each generated grammar
fixture constructs the expected postorder nodes, token records, decoded
string pool and source bytes while writing the source. The resulting
expected DLA1 bytes are compared with the actual native output for both
source and DLT1/source input. The native verifier also consumes the
independent expected tree. This exercises operator precedence and
associativity, qualified names, generic type syntax, declaration and
statement order, empty blocks, scope boundaries and byte positions
across tabs, CR, LF, CRLF and UTF-8 comments and strings.

These are syntax-level fixtures; valid syntax may still be rejected by
semantic analysis. Python is a testing dependency only. Each seed is
reproducible independently: use `--seed SEED --iterations 1` for a
reported failing seed. The exact source and expected tree are saved
alongside the failure reason.
