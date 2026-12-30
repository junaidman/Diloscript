# Running the native regression suite

On native Linux x86-64 with Python 3.10 or newer, the standard shell
utilities and an executable temporary directory, run:

```sh
sh tests/check-all.sh
```

You can also invoke the script by its absolute path from another directory.
It rebuilds the compiler from the committed machine-code seed through the
existing test drivers; Python is used only to run tests and calculate
expectations. No external compiler, package download or service is needed.

The wrapper runs these existing suites:

- [Compiler conformance](conformance/README.md), including the bootstrap,
  assembler and frontend shell tests and 256 generated rounds.
- [AST wire and generated shapes](ast-wire/README.md), including both
  fixed shape seeds (62026 and 20261229).
- [Semantic fixture baseline](semantic-fixtures/README.md). This checks
  syntax, native AST verification and stage0's acceptance against labeled
  expectations, not a Diloscript-written semantic analyzer.

Each driver reports its own test counts and failures. The wrapper
continues through independent suites after a failure and returns a
nonzero exit status if any fail. For smaller runs, failure replay or
changing the generated seed, use the individual commands in those
documents. Keep generated failure files and binaries out of commits.

These are native regression checks, not a proof of compiler or generated
program memory safety. Run trusted inputs on a development machine.
