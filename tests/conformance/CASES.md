# Native stage0 test cases

[The curated cases](cases.py) use the [stage0 contract](../../bootstrap/dilocc0/README.md),
[draft grammar](../../grammar/diloscript.ebnf) and [language notes](../../docs/language.md).
Wrapping, arithmetic traps and the ban on shadowing are provisional stage0 choices.
The tests make no claims about future language versions. Access checks concern
declarations in the unit. They do not exercise an operating system sandbox.

Run a single case from the repository root with, for example,

```sh
python3 tests/conformance/run.py --case limit-code-exact
```

## Coverage

The 162 curated cases include 97 programs expected to compile and 65 expected
rejections. The totals exclude generated programs and Linux fault injection.
Each diagnostic includes the exact location, message and newline. The stage0
notes define error categories and exit codes. Where wording and positions are
unspecified, the tests pin existing diagnostics for regression review.

| Cases | Count | What a failure can reveal |
| --- | ---: | --- |
| `wrap-*`, `signed-*`, `compare-*`, `trap-*`, `literal-*`, `exit-*`, `precedence-*` | 48 | Width loss, wrong signed comparisons, incorrect truncation or remainder, rejected minima, wrong precedence, missing traps or output after a trap |
| `recursive-*`, `mutual-*`, `arguments-*`, `loop-*`, `call-*`, `parameter-*`, `scope-*` | 19 | Frame corruption, reordered arguments, stack growth across calls, improper name reuse, branch leakage or missing returns |
| `text-*`, `stdin-*` | 15 | Incorrect byte lengths, escape or line handling, pointer equality instead of byte equality, broken views, overflow reads or mixed output streams |
| `bytes-*` | 24 | Lost aliases, writes through frozen aliases, incorrect little-endian patches, reading unwritten capacity, incorrect alignment or budget exhaustion |
| `access-*` | 7 | Using a missing or unsupported capability, accepting a duplicate grant, or writing a buffer before freezing it |
| `syntax-*` | 26 | Invalid raw bytes, malformed tokens, delimiters, expressions, program structure and type errors |
| `limit-*` | 23 | Source, token, identifier, symbol, stack-frame, nesting, relocation and code limits |

The signed division oracle computes quotient and remainder on positive
magnitudes, then applies the product of the signs to the quotient and the
dividend's sign to the remainder. This avoids floor division of negative
numbers. Checks that need all 32 or 64 bits compare values inside the program.
Only the final status passes through Linux's eight-bit exit code.

`recursive-live-frames` keeps a local live across each of 512 recursive calls.
The sum on return must be `512 × 2^32 + 512 × 513 / 2`.
`arguments-effect-order` records nested calls in a shared buffer and checks
both the emitted order and the resulting arithmetic. `arguments-stack-reuse`
makes 200,000 eight-argument calls at constant call depth. It exercises caller
cleanup without relying on unbounded recursion or a deliberate stack fault.

## Limits and controls

Each `limit-*-over` input crosses a documented bound. Its companion
`limit-*-exact` must execute successfully. For the ninth parameter, the
eight-argument programs in the `arguments-*` group supply the positive control.

- The 65,536-byte source packs the unused space into a literal and checks every
  output byte. Source syntax consumes some space, so it cannot independently
  fill the entire 65,536-byte decoded-string pool or read-only data buffer.
- The token fixture joins 2,729 copies of `((1))` with 2,728 plus signs.
  Including the ten surrounding tokens gives 16,383 non-EOF tokens,
  leaving one slot for EOF. It executes with status `2729 % 256`.
  One unary minus takes the count to 16,384 and must fail at EOF.
  Grouping keeps the emitted code below the independent 131,072-byte cap.
- Grouping contributes two depth levels per pair of parentheses, while a
  nested block contributes one. Both use the shared 64-level budget.
- The frame case accounts for the two scalar parameters alongside 31 text
  locals. The next scalar exceeds 512 bytes well before reaching 64 names.
- A chain of 1,024 calls checks the exact final counter. The string relocation
  case writes 1,024 distinct numbered literals and compares the output in order.
- The code-buffer pair emits exactly 131,072 bytes or requests one more byte
  with the current x86-64 instruction templates. Recheck the byte accounting
  in `emission_limits()` if code generation changes.
- The bytes budget includes a 32-byte header even for an empty allocation.
  The first one-byte buffer reserves 40 bytes, leaving room for one more
  header, 4,194,200 data bytes and a final empty allocation. Requesting one
  more data byte rounds the middle allocation up by eight and must fail.
- A full 1 MiB stdin read followed by another read at EOF must preserve the
  first read's contents. With one extra input byte the first read must exit 6.

See [the separate compiler findings](DEFECTS.md) for the original failures, controls and verified fixes.
