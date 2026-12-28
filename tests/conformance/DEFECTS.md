# Compiler findings for review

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
or differing ELF files. Each failing case remains an ordinary failure.

Run the following commands individually from the repository root. Each
reproduces one failure and records its inputs and outputs.

## 1. Valid comparisons after equality and inequality are rejected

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

## 2. A non-ASCII source byte produces a spurious token-limit error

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

## 3. Duplicate I/O error prefixes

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
