# Stage0 review resolutions

## Verification against `bc700e5`

Rebuilding the merged baseline from `hex0.elf` reproduced six failures
with `python3 tests/conformance/run.py --iterations 0` (144/150 passed).
Five were the compiler defects in the [original review](#original-review).
The sixth was a stale test after the AST milestone raised the token limit.

| Cases | Resolution and verification |
| --- | --- |
| `precedence-rhs-positive`, `precedence-rhs-negative` | `parse_cmp` clears a Boolean result hint before parsing its first sum on either side of equality. Integer width hints remain intact. `parse_eq` compares the completed types. Both saved programs now exit 42 with empty streams, as do their grouped controls. |
| `syntax-non-ascii` | `lex_loop` uses unsigned `jbe` for the upper digit bound, matching `lex_int`. The saved UTF-8 input exits 2 with `3:6: error: unexpected character` and empty stdout. |
| `compiler-read-failure`, `compiler-mmap-failure` | `die_io` supplies the only prefix. Its two callers pass 11-byte message bodies. Closed stdin and a 256 KiB data limit each give exit 1, empty stdout and exactly one newline-terminated message. Stage0 now maps 1 MiB. |
| `limit-tokens-over` | The original 4,095-token input compiled successfully at the merged baseline. The [updated pair](CASES.md#limits-and-controls) fills the current table and adds one token. The 16,383-token program exits 169. The 16,384-token input exits 2 with `5:1: error: too many tokens, max 16383` and empty stdout. |

All five saved compiler failures passed unchanged via `--replay`.
The old over-limit expectation applies only to the earlier compiler.
Both current boundary cases passed individually. No tests are marked
as expected failures.

### Full verification

```sh
python3 tests/conformance/run.py --existing --iterations 256
```

Tested on native Linux 6.1.158+ x86-64 with 4 KiB pages, CPython 3.13.18
and seed `0xd110cc0`. The rebuilt `dilocc0` is 16,090 bytes with SHA-256
`594e3afb10a5ecec8f4d53d201d4ebfddd71f47f651d75d6fb64e9bb51a0d0b9`.

| Suite | Passed | Failed |
| --- | ---: | ---: |
| Seed and assemblers | 513 | 0 |
| dilocc0 | 308 | 0 |
| Lexer, parser and AST | 35 + 104 + 118 | 0 |
| Curated programs | 162 | 0 |
| Linux resource and I/O | 5 | 0 |
| Generated cases, 256 rounds | 1,280 | 0 |

The ten shell suites passed 1,078 checks. The conformance suite passed
1,447 cases. Two native builds agreed byte for byte. The frontend
binaries and the 6,030-node tree of the combined AST source matched
the [documented checksums](../../docs/bootstrap.md#reproducible-build).

## Original review

The following observations and diagnostics describe the pre-AST revision.
The commands now run the corresponding regression tests.

Tested on `db53c7db17f6b9b71bd1d4bb8fa1ebf18f4ff2ca`, Debian 13,
Linux 6.18.64 x86-64, CPython 3.12.16, direct native execution.
The reproduced `dilocc0` SHA-256 matched the documented value
`7b0577c3706a0af90bb9c5bdf0663e41d2b85cefde3d0dcc91b8c5f712b166c4`.

| Run | Passed | Failed |
| --- | ---: | ---: |
| Existing seed and assembler checks | 513 | 0 |
| Existing dilocc0 checks | 304 | 0 |
| Existing lexer and parser checks | 35 + 103 | 0 |
| New curated programs | 142 | 3 |
| New Linux resource and I/O cases | 3 | 2 |
| New generated cases, 256 rounds, seed `0xd110cc0` | 1,280 | 0 |

The default run passed 305 of 310. The extended run passed 1,425 of 1,430,
including all 1,024 generated valid programs and 256 generated invalid inputs.
It includes the default run's cases. Both runs exited 1. All five failures
reproduced from the saved inputs. There were no unexpected signals, timeouts
or differing ELF files. The runner recorded all five as ordinary failures.

The original review ran the commands below from the repository root.

### 1. Valid comparisons after equality and inequality are rejected

```sh
python3 tests/conformance/run.py --case precedence-rhs-positive
python3 tests/conformance/run.py --case precedence-rhs-negative
```

```text
unit c;
entry main returns i32
when 2 < 3 == 4 < 5 then give 42; end give 99;
end
```

The second case replaces the condition with `false != -2 < -1`.
The [grammar](../../grammar/diloscript.ebnf) gives comparison higher
precedence than equality. Both conditions evaluate to true. Both programs
should exit 42 with empty streams. Instead, compilation exits 2 without
emitting an ELF.

| Condition | Observed stderr |
| --- | --- |
| `2 < 3 == 4 < 5` | `3:15: error: type mismatch: expected bool` |
| `false != -2 < -1` | `3:16: error: type mismatch: expected integer` |

The native lexer and syntax parser accept both sources. The paired
`-grouped` controls put parentheses around the right comparison and
execute successfully. In the stage0 assembly, `parse_eq` clears a Boolean
context before the first comparison but passes the left operand's type
to the next `parse_cmp`. This is a potential cause to review.

### 2. A non-ASCII source byte produces a spurious token-limit error

```sh
python3 tests/conformance/run.py --case syntax-non-ascii
```

```text
unit c;
entry main returns i32
give é;
end
```

The source contains UTF-8 bytes `c3 a9` after `give `. Rejection with status 2
and empty stdout is correct. The standalone lexer reports
`3:6: error: unexpected character`. Stage0 instead reports
`3:6: error: too many tokens (max 4094)` for this four-line program.

In `lex_loop` the upper digit comparison uses a signed branch after the
unsigned lower bound check. A high-bit byte can enter `lex_int`, whose digit
loop uses an unsigned upper bound and can return without consuming that byte.
This would explain repeated token insertion at the same location.

### 3. Duplicate I/O error prefixes

```sh
python3 tests/conformance/run.py --case compiler-read-failure
python3 tests/conformance/run.py --case compiler-mmap-failure
```

The first test closes the compiler's stdin before execution. The second
sets the compiler's data limit to 256 KiB, below its required 512 KiB
mapping. Both correctly exit 1 with no output on stdout.

| Fault | Expected stderr | Observed stderr |
| --- | --- | --- |
| Read | `io error: read failed` | `io error: io error: read failed` |
| Allocation | `io error: mmap failed` | `io error: io error: mmap failed` |

Each message ends in one newline. Requiring one prefix is a diagnostic
quality check. The stage0 contract specifies the status without requiring
exact I/O wording. Review the prefix emitted by `die_io` alongside the
strings supplied by the two callers.
