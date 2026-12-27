# dilocc0

`dilocc0` is the first Diloscript compiler stage: a 11,669-byte standalone
Linux x86-64 executable written in `hex4` symbolic assembly and built
through the committed bootstrap chain (`hex0.elf` -> `hex0c` -> `hex1` ->
`hex2` -> `hex3` -> `hex4` -> `dilocc0`). It reads `.dilo` source from
standard input and writes a standalone Linux x86-64 ELF64 executable to
standard output.

This is an initial seed compiler written in `hex4` assembly, not a
self-hosted Diloscript compiler.

## Files

- `dilocc0.hex4src`: compiler source in `hex4` syntax (184 named symbols,
  61,517 bytes; fits within `hex4`'s 256-symbol and 131,072-byte limits).
- `test-dilocc0.sh`: 201 end-to-end shell checks (supports optional
  `RUNNER=`; defaults to direct execution on Linux x86-64).

Built ELF binaries are not committed.

## Architecture and limits

`dilocc0` maps a single 524,288-byte (`0x80000`) anonymous read/write
region:

- `r12 + 0x00000`: source input buffer (max 65,536 bytes).
- `r12 + 0x11000`: token array (4,096 x 32-byte slots: `u32 kind`,
  `u32 line`, `u32 col`, `u32 off`, `u64 val_or_len`, `u32 aux`; max
  4,094 source tokens plus trailing `TOK_EOF`).
- `r12 + 0x31000`: decoded string literal pool (max 65,536 bytes).
- `r12 + 0x41000`: scoped local variable table (64 x 64-byte slots:
  `u32 slot_off`, `u32 name_len`, `u32 is_mut`, `u32 type`, 48-byte
  name).
- `r12 + 0x42000`: emitted machine-code buffer (max 131,072 bytes).
- `r12 + 0x62000`: emitted read-only string data buffer (max 65,536
  bytes).
- `r12 + 0x72000`: string relocation patch table (1,024 x 16-byte
  slots).
- `r12 + 0x76000`: compiler state (`r15`).
- `r12 + 0x77000`: 176-byte ELF64 header staging area.
- `r12 + 0x78000`: routine symbol table (64 x 128-byte slots: `u32
  code_off`, `u32 name_len`, `u32 param_count`, `u32 ret_type`, `u32
  def_line`, `u32 def_col`, `u32 sig_tok_pos`, `u32 param_types[8]`,
  48-byte name).
- `r12 + 0x7a000`: routine call relocation table (1,024 x 16-byte
  slots).

The compiler runs a signature discovery pass for all `routine`
declarations (before `entry`), compiles `entry` first at code offset `0`
(`0x4000b0`), compiles each `routine` in declaration order, patches
string and call relocations, and writes the final ELF64 to stdout.
Forward calls, mutual recursion and direct recursion resolve through the
call relocation table. No bytes are written to stdout until compilation
succeeds.

Generated executables have a single read/execute `PT_LOAD` segment
(`r-x`, entry `0x4000b0`), a non-executable `PT_GNU_STACK` segment
(`rw-`), and no interpreter or dynamic libraries. String bytes are placed
immediately after machine code in the same `r-x` segment and addressed
with RIP-relative `lea rsi, [rip + disp32]`.

Exit codes of `dilocc0`:

- `0`: compilation succeeded; ELF64 written to stdout.
- `1`: `mmap`, `read` or `write` error (`EINTR` retried).
- `2`: compile error; writes `line:col: error: <message>` to stderr and
  writes nothing to stdout.

## Supported language subset

The lexer recognizes all 16 reserved words from
[docs/language.md](../../docs/language.md), identifiers
(`[A-Za-z_][A-Za-z0-9_]*`, max 48 bytes, case-sensitive), decimal
integer literals (unsigned magnitude up to `9223372036854775808`, with
signed range enforced by the parser), single-line double-quoted string
literals (`\\`, `\"`, `\n`, `\r`, `\t`), `//` line comments, LF/CR/CRLF
line endings, punctuation, and the arithmetic/comparison operators
defined in [grammar/diloscript.ebnf](../../grammar/diloscript.ebnf).
Unexpected characters (including lone `!`, control bytes inside strings,
and NUL bytes outside comments), malformed integers (`12abc`), overflow
above the target signed range, invalid escapes and unterminated strings
fail at compile time. Leading zeros on decimal literals are accepted per
[docs/language.md](../../docs/language.md).

Supported program structure:

- `unit <path>;`
- Zero or more `access stdout.write;` declarations (duplicates and any
  other access path are rejected).
- Zero or more `routine <ident>([<params>]) returns <type> <body> end`
  declarations before `entry` (max 64 routines, max 8 parameters each;
  return types are `i32`, `i64`, `bool`, `text` and `void`; parameter and
  local types are `i32`, `i64`, `bool` and `text`). Parameter names must
  be unique within the routine and cannot be reassigned or redeclared as
  locals. Routine names cannot duplicate another routine or `entry`;
  calling `entry` as a routine is rejected.
- One `entry <ident> returns i32 <body> end` (required for executable
  output, followed immediately by EOF; `i64`, `bool`, `text` and `void`
  entry return types are rejected with `entry must return i32`).
- Statements:
  - `stdout.write(<text_expr>);` (requires unit-level `access
    stdout.write;`, enforced inside routines as well; accepts any `text`
    expression including literals, variables, parameters and calls).
    Non-empty writes loop on `EINTR` and partial writes and exit `1` on
    write failure; empty `text` emits no syscall.
  - `<routine>(<args>);` (statement call; allowed for `void` and
    non-void routines, return value discarded).
  - `bind <ident> of <type> = <expr>;` (immutable; `i32`, `i64`, `bool`
    or `text`).
  - `vary <ident> of <type> = <expr>;` (mutable; `i32`, `i64`, `bool` or
    `text`).
  - `<ident> = <expr>;` (requires declared `vary` binding of matching
    type; no implicit conversions).
  - `when <bool_expr> then <body> [otherwise <body>] end`.
  - `give <expr>;` in non-void routines and `entry` (must match return
    type and hold on every reachable path; bare `give;` is rejected).
  - `give;` in `void` routines (`give <expr>;` is rejected). Per
    [docs/language.md](../../docs/language.md), reaching the end of a
    `void` routine returns cleanly with no fabricated return value.
- Expressions (stack-based runtime evaluation, max nesting depth 64;
  scalar results in `eax`/`rax`, `bool` normalized to `0` or `1`, `text`
  as `(rax=ptr, rdx=len)`, types tracked strictly with no implicit
  conversions; `void` calls are rejected in expression position):
  - Literals: decimal signed integers (`i32`: `-2147483648`..`2147483647`;
    `i64`: `-9223372036854775808`..`9223372036854775807`), `true`,
    `false`, and double-quoted string literals (`text`).
  - Text representation and UTF-8: immutable `(ptr, len)` byte slice,
    not NUL-terminated. Non-empty literal bytes live in the read-only
    `PT_LOAD` (`r-x`) segment for the lifetime of the process, so
    returning a `text` value never produces a dangling stack pointer.
    Empty `text` is `(0, 0)` and is never dereferenced by `stdout.write`
    or `==`/`!=`. Escape sequences (`\\`, `\"`, `\n`, `\r`, `\t`) are
    decoded at lex time; multi-byte UTF-8 sequences (`0x80`..`0xff`) are
    preserved verbatim byte-for-byte without normalization or
    well-formedness validation.
  - Contextual literal typing: declarations, assignments, `give`,
    routine arguments, parenthesized subexpressions and the RHS of binary
    operators supply an expected integer type. Direct `- INT` handles
    exact `INT32_MIN` and `INT64_MIN`; parenthesized `-(2147483648)` in
    `i32` context and `-(9223372036854775808)` in any context are
    rejected as out of range. Without an outer integer context (for
    example, the LHS of `==` or `<` inside `when`), literals default to
    `i32` if in `i32` range and `i64` otherwise. Thus `counter == 100`
    works for `i64` `counter`, while `100 == counter` is rejected as a
    type mismatch.
  - Identifiers (declared `i32`, `i64`, `bool` or `text` variables or
    parameters; self-referential initializers are rejected because a
    variable is added after evaluating its RHS).
  - Routine calls `<routine>(<args>)` (argument count and per-argument
    types checked; supports forward calls, nested calls and recursion;
    `void` calls rejected in expression position).
  - Parentheses `(<expr>)`.
  - Unary `-` (`i32` or `i64`) and `not` (`bool`).
  - Binary `*`, `/`, `%`, `+`, `-` (`i32` or `i64`, standard precedence,
    left-associative; both operands must have the same integer type).
  - Signed comparisons `<`, `<=`, `>`, `>=` (two matching `i32` or `i64`
    operands, returning `bool`; rejected for `text` and `bool`).
  - Equality `==`, `!=` (two matching `i32`, `i64`, `bool` or `text`
    operands, returning `bool`; `text` equality compares length and raw
    bytes rather than pointer addresses; `1 == 2 == 3` and `"a" == "b"
    == "c"` are rejected, while `1 == 2 == false` compares two `bool`
    values).
  - Logical `and`/`or` operators are not in
    [grammar/diloscript.ebnf](../../grammar/diloscript.ebnf) and are not
    implemented.

Variable storage uses a fixed 512-byte stack frame (`push rbp; mov rbp,
rsp; sub rsp, 512`), tracked separately by `var_count` (max 64 entries)
and `slot_bytes` (max 512 bytes) in lexical-stack order. Scalar bindings
(`i32`, `i64`, `bool`) allocate 8 bytes at `[rbp - slot_off]`; `text`
bindings allocate 16 bytes (`ptr` at `[rbp - slot_off]`, `len` at
`[rbp - slot_off + 8]`). Thus up to 64 scalars, 32 `text` values, or any
non-overlapping mix fitting within 512 bytes may be live at once.
`parse_body` saves both `var_count` and `slot_bytes` on entry and
restores both on exit (including blocks with early `give`) for `entry`
and each `when`/`otherwise` branch:

- A binding is visible only in its declaring block and nested blocks;
  reads or assignments after `end` or across sibling branches fail with
  `undeclared variable`.
- Self-referential initializers fail because the binding is added after
  evaluating its RHS.
- Outer live bindings keep their original slots and mutability checks.
  Because `dilocc0` has no pointers, closures or escaping references,
  slots freed when leaving a branch are dead and may be reused by later
  sibling branches.
- Shadowing is not settled in [docs/language.md](../../docs/language.md),
  so `dilocc0` conservatively rejects redeclaring a name that is already
  visible in an enclosing scope (`duplicate variable declaration`).
  Disjoint sibling or sequential scopes may reuse the same name.

### Calling convention (internal ABI)

- `_start` (`entry` prologue): `push rbp; mov rbp, rsp; sub rsp, 520`
  (keeps `rsp` 16-byte aligned since the kernel enters `_start` with
  `rsp % 16 == 0`).
- Routine prologue: `push rbp; mov rbp, rsp; sub rsp, 512` (`call`
  pushes 8 bytes and `push rbp` restores `rsp % 16 == 0`).
- Expression temporaries and call arguments each reserve 16 bytes
  (`sub rsp, 16; mov [rsp], rax; mov [rsp + 8], rdx`), so `rsp` stays
  16-byte aligned at every call site regardless of expression nesting,
  `text` pairs or odd argument counts.
- Arguments are evaluated left-to-right and pushed onto the stack;
  parameter `i` (`0 <= i < n`) sits at `[rbp + 16 + (n - 1 - i) * 16]`.
  For `text`, `ptr` is at `disp` and `len` is at `disp + 8`. On routine
  entry each parameter is copied into an immutable local slot (8 bytes
  for scalars, 16 bytes for `text`).
- Caller cleans up `n * 16` bytes after `call` (`add rsp, imm32`).
- Return value is passed in `eax` (`i32`/`bool`, with `bool` normalized
  to `0` or `1`), `rax` (`i64`, full 64-bit value), or `(rax=ptr,
  rdx=len)` (`text`). `void` routines emit `mov rsp, rbp; pop rbp; ret`
  with no fabricated return value. Only `rbp` and `rsp` are callee-saved;
  all other registers are scratch (`stdout.write` does not modify `rbp`,
  `rsp` or the source buffer).
- Local `i64` operations use 64-bit (`REX.W`) loads, stores, arithmetic,
  comparisons and parameter copies; local `text` values always copy both
  8-byte words without overlapping adjacent slots.
- Routine `give` restores the frame (`mov rsp, rbp; pop rbp; ret`). Only
  `entry` invokes Linux `exit(60)`.

### Exit status, division and overflow notes

- `give` passes the `i32` result to Linux `exit(60)` in `edi`. Linux
  exposes only the low 8 bits (`status & 0xff`) as the process exit
  status (for example, `give 256;` exits `0`, `give 257;` exits `1`, and
  `give -1;` exits `255`).
- Signed overflow and division-by-zero behavior are still open in
  [docs/roadmap.md](../../docs/roadmap.md). Provisional `dilocc0`
  behavior (flagged for specification review):
  - Runtime `+`, `-`, `*` and unary `-` wrap using 32-bit (`i32`) or
    64-bit (`i64`) two's complement instructions (`add`, `sub`, `imul`,
    `neg`).
  - Runtime `/` and `%` use signed x86-64 `idiv` after explicit guards
    so invalid operations do not trigger `SIGFPE`: division or remainder
    by `0` exits the process with status `3`; `INT32_MIN / -1`,
    `INT32_MIN % -1`, `INT64_MIN / -1` and `INT64_MIN % -1` exit with
    status `4`.

## Build and test

From the repository root on Linux x86-64 (prefix test commands with
`RUNNER=qemu-x86_64` on non-x86-64 hosts):

```sh
d=bootstrap/experiments/x86_64-linux
tmp=$(mktemp -d)
cp "$d/hex0.elf" "$tmp/hex0" && chmod +x "$tmp/hex0"
"$tmp/hex0" < "$d/hex0c.hex" > "$tmp/hex0c" && chmod +x "$tmp/hex0c"
"$tmp/hex0c" < "$d/hex1.hexsrc" > "$tmp/hex1" && chmod +x "$tmp/hex1"
"$tmp/hex1" < "$d/hex2.hexsrc" > "$tmp/hex2" && chmod +x "$tmp/hex2"
"$tmp/hex2" < "$d/hex3.hexsrc" > "$tmp/hex3" && chmod +x "$tmp/hex3"
"$tmp/hex3" < "$d/hex4.hexsrc" > "$tmp/hex4" && chmod +x "$tmp/hex4"
"$tmp/hex4" < bootstrap/dilocc0/dilocc0.hex4src > "$tmp/dilocc0" && chmod +x "$tmp/dilocc0"
"$tmp/dilocc0" < examples/hello.dilo > "$tmp/hello" && chmod +x "$tmp/hello"
"$tmp/hello"
sh bootstrap/dilocc0/test-dilocc0.sh
```

Expected SHA-256 sums:

```text
0a991a0a85ac4a0eef5daec09246265e547dcc010b8ab70d2dc3ea464381f95b  dilocc0
b510a5d855a734867ea1574d3c74267d51a326b7e40f87a8f0dcd947696860ee  hello (from examples/hello.dilo)
cdad63e5fac2085d14c67d1e80a5be5cc19d024a2fa46c221b5858695b648f44  square (from examples/square.dilo)
```

No Rust, C, Python, LLVM, external assembler, linker or interpreter is
needed to build or run `dilocc0` or the executables it emits.
`llvm-objdump` was used only during development to inspect ELF headers
and disassembled machine code.

## Limitations and next work

- `examples/hello.dilo` and `examples/square.dilo` compile and run
  unchanged. `examples/filter.dilo` and `examples/reject-network.dilo`
  are library units with no `entry` point, so compiling them directly
  exits `2` (`missing entry point`; pass 1 checks for `entry` before
  pass 2 compiles routine bodies). `test-dilocc0.sh` tests `filter.dilo`
  with an executable harness and tests `reject-network.dilo` with an
  entry harness (which accepts `returns void` and rejects `network.send`
  with `unsupported call`). `examples/reject-secret.dilo` remains
  rejected with `unsupported type` (`Secret<text>`).
- Supported types are `i32`, `i64`, `bool`, immutable `text` (literals,
  bindings, reassignment, parameters, returns, `==`/`!=`, and
  `stdout.write`), and `void` (routine return only). Unsigned integers,
  other widths, generics, collections, UTF-8 validation, string
  concatenation/indexing/slicing, mutable byte buffers, `stdin.read`,
  `stderr.write`, loops, ownership/borrowing checks, `Secret<T>`
  tracking, networking, libraries and logical `and`/`or` are not
  implemented.
- Note that `emit_text_lit` emits each non-empty literal occurrence into
  the 65,536-byte data buffer separately (no literal deduplication), and
  source input is capped at 65,536 bytes.
- Unresolved language-design decisions remain conservative/provisional:
  shadowing of an enclosing variable or parameter name is rejected;
  runtime `+`/`-`/`*`/unary `-` wrap; runtime `/` and `%` exit `3` on
  zero divisor and `4` on `MIN / -1` or `MIN % -1`; untyped literals on
  the LHS of comparisons default to `i32` if in range, so `100 ==
  counter_i64` fails while `counter_i64 == 100` succeeds.
- Caps: 64 routines, 8 parameters per routine, 1,024 call relocations,
  64 simultaneously live variable entries and 512 bytes of local frame
  storage per invocation, 48-byte identifiers, 4,094 source tokens,
  65,536-byte input/string pool/data buffer, 131,072-byte code buffer,
  64 shared nesting levels for blocks, calls and expressions, and 1,024
  `stdout.write`/text-literal relocations.
- Each routine invocation allocates a fixed 512-byte local frame even if
  fewer locals are declared (so very deep recursion consumes ~528 bytes
  plus argument slots per frame).
- Next required work: review and approve
  [docs/source-processing.md](../../docs/source-processing.md) (`while`
  loop, `stdin.read`, `stderr.write`, byte indexing/slicing and bounded
  mutable byte buffers) before implementing a Diloscript-written lexer.
