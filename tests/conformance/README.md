# Native dilocc0 conformance and stress tests

Run from the repository root on Linux x86-64 with Python 3.10+ and an
executable temporary directory. The runner uses only the Python standard
library. Python orchestrates tests and calculates expectations. Each bootstrap
stage and each generated program runs as a native executable.

```sh
python3 tests/conformance/run.py --existing
```

This runs the repository's bootstrap, compiler, lexer, parser and AST shell tests,
then the new suite. Omit `--existing` to run just the new suite, including its
own bootstrap. The shell scripts use their usual POSIX tools. The runner
exits nonzero on any failure. See the [review resolutions](DEFECTS.md).
Subsequent cases still run after a case fails.

## Reproduce a run

```sh
python3 tests/conformance/run.py --iterations 0
python3 tests/conformance/run.py --seed 0xd110cc0 --iterations 256
python3 tests/conformance/run.py --case precedence-rhs-positive
python3 tests/conformance/run.py --seed 0xd110cc0 --iterations 256 --case random-i64-0200
```

The default seed is `0xd110cc0`. There are 162 [curated cases](CASES.md),
five Linux resource and I/O cases, and five cases per generated round.
The default 32 rounds give 327 cases. The 256-round stress run includes
all default cases and gives 1,447. Each case counts once regardless of
the number of compilations, expressions or assertions. The existing shell
scripts report their own check counts separately.

Every failed case gets a new directory under `tests/conformance/failures/`
or the path supplied with `--failures`. It contains the unmodified source,
binary stdin, expected output streams, a manifest with exit status, limits,
timeout and exact compiler diagnostic in hex, the reason for failure and
available observed streams. Use the directory printed for a failure.

```sh
python3 tests/conformance/run.py --replay "$failure_directory"
```

Replay rebuilds the compiler and recompiles the saved source using the saved
expectations. It requires no generator or seed reconstruction. The saved
timeout can be overridden with `--timeout`. Keep regression inputs as named
cases with their original expectations when promoting them into the suite.
Temporary binaries, bytecode caches and failure directories stay out of Git.

## What the runner checks

- Reproduce the committed `hex0.elf` from its hex representation. Build
  `hex0c`, `hex1`, `hex2`, `hex3`, `hex4` and `dilocc0` twice per stage.
  Compare the results byte for byte and print the compiler SHA-256.
- Compile each input twice in fresh processes, stopping that case at the
  first violation. Require exit 0 and empty stderr for valid inputs. Compare
  the two entire ELF files. Check the Linux x86-64 ELF64 layout, entry point,
  file extent, RX code, zero-filled RW data and non-executable stack.
- Execute one verified image. Compare exact status, stdout and stderr,
  including NULs, trailing newlines and output produced before a trap.
  A terminating signal always fails, even if a shell would map it to a
  numeric exit code that matches the expectation.
- For invalid sources require exit 2, empty stdout and the complete expected
  diagnostic. For a closed compiler stdin or denied compiler mapping require
  exit 1, empty stdout and a single I/O error prefix.
- Fill both runtime arenas and compare every byte of the frozen buffer and
  original input. Lower the Linux data limit to deny each mapping in turn
  and check exit 1 and the exact output before the failed allocation.

## Independent generated expectations

[The generator](generate.py) seeds each case separately with the integer
seed and name. Increasing the round count preserves previous cases. Use the
same Python version for exact seeded sequences across hosts. Saved inputs
also work across generator revisions.

| Per round | Independent check |
| --- | --- |
| `random-i32`, `random-i64` | Evaluate 12 expression trees per width using Python integers. Wrap each operation to the target width. Divide magnitudes, apply the sign, then compute remainder as `a - q*b`. Print complete signed decimal results and all six comparison results from native code. |
| `random-loops` | Calculate a signed 64-bit recurrence in Python. Check the sign of every iteration on stderr, final decimal value on stdout and loop count modulo 256 on exit. |
| `random-buffers` | Apply 32 random operations to a Python bytearray and to two aliases of a native buffer. Compare the frozen bytes, an input slice and an indexed byte. |
| `random-malformed` | Insert one invalid byte at a known line and byte column with varying comments, tabs and line endings. Require the precise rejection and no partial ELF. |

Arithmetic generation keeps division and remainder defined. Separate fixed
cases exercise zero divisors and signed overflow traps. Expected arithmetic
results stay outside the generated source.

## Boundaries of the checks

The default wall timeout is three seconds per native process. Each existing
shell suite has a 120-second process-group timeout. Native children have a
32 MiB address-space cap, 8 MiB each for stack, data and individual output
files, and core dumps disabled. Some cases lower the data limit. They require
Linux enforcement of `RLIMIT_DATA` on anonymous mappings and 4 KiB pages.

These checks detect signals, hangs, excessive output, allocation failures and
observable corruption. They cannot detect every invalid memory access or
prove the absence of leaks. The limits provide no security isolation.
Run only trusted repositories and replay inputs. Other architectures,
emulation and compiler stages under development are outside this suite.
