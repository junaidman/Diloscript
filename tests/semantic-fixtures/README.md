# Semantic-analysis fixtures

The native AST parser accepts programs before type and name checking. These
fixtures deliberately separate syntax from semantics: every input is valid
grammar and can be encoded as DLA1, but some must be rejected by a semantic
checker.

Run on native Linux x86-64:

    python3 tests/semantic-fixtures/check.py
    python3 tests/semantic-fixtures/check.py --export /tmp/dilo-semantic-corpus

The export directory must not already exist. Each fixture has a .dilo source
and a .dla1 tree, and manifest.json records its expected accept/reject result
and SHA-256 hashes. Use the export only after the script completes successfully.
No generated files are committed. Python is a test driver, not a compiler
dependency.

The 138 labelled cases cover the documented executable subset:

- Five-by-five type matrices for immutable initialization, mutable assignment,
  routine arguments and routine return values. Named operands avoid uncertain
  integer-literal inference and isolate implicit conversion errors.
- Boolean conditions in branches and loops, including statically checked dead
  branches.
- Lexical scopes, sibling name reuse, self-initialization and mutability.
- Definite return paths, forward routine resolution and void value rejection.
- Declared versus undeclared stdin/stdout/stderr capabilities, checked in
  routines even when a call is unreachable.

The source labels are specified by the fixture generator, not discovered by
running stage0. The test rebuilds the compiler from the seed, builds the
Diloscript AST driver, parses every fixture, verifies its DLA1 and checks that
stage0's acceptance agrees with the label. Semantic failures must have empty
compiler stdout and a diagnostic. These checks are not a running semantic
analyzer, and successful stage0 compilations are not executed here; runtime
behavior has its own conformance tests.

When the Diloscript semantic analyzer lands, feed each exported DLA1 directly
to it and compare acceptance with the manifest. Do not require stage0 diagnostic
wording or an undocumented output format. Scope rules beyond the documented
subset, ownership, generic types, library-only units, and host capability
enforcement remain separate design or implementation work.

References: [stage0 subset](../../bootstrap/dilocc0/README.md),
[language notes](../../docs/language.md), [AST format](../../compiler/AST.md).
