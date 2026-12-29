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
