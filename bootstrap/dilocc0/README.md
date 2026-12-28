# dilocc0

`dilocc0` is the first Diloscript compiler stage: a 16,090-byte standalone
Linux x86-64 executable written in `hex4` symbolic assembly and built
through the committed bootstrap chain (`hex0.elf` -> `hex0c` -> `hex1` ->
`hex2` -> `hex3` -> `hex4` -> `dilocc0`). It reads `.dilo` source from
standard input and writes a standalone Linux x86-64 ELF64 executable to
standard output.

This is an initial seed compiler written in `hex4` assembly, not a
self-hosted Diloscript compiler.

## Files

- `dilocc0.hex4src`: compiler source in `hex4` syntax (236 named symbols,
  82,292 bytes; fits within `hex4`'s 256-symbol and 131,072-byte limits).
- `lex_demo.dilo`: small Diloscript lexer demonstrator (reads stdin,
  tokenizes whitespace, integer runs, identifiers and punctuation using
  `while`, `text.byte_at` and `text.slice`).
- `elf_gen_demo.dilo`: Diloscript ELF64 generator demonstrator (reads a
  message from stdin, emits a minimal ELF64 header template and x86-64
  write/exit code into a bounded `bytes` buffer, patches `p_filesz`,
  `p_memsz`, RIP-relative `lea rsi` and message length, freezes the
  buffer and writes the runnable binary to stdout).
- `test-dilocc0.sh`: 308 end-to-end shell checks (supports optional
  `RUNNER=`; defaults to direct execution on Linux x86-64).

Built ELF binaries are not committed.

## Architecture and limits

`dilocc0` maps a single 1,048,576-byte (`0x100000`) anonymous read/write
region:

- `r12 + 0x00000`: source input buffer (max 65,536 bytes).
- `r12 + 0x11000` to `0x30fff`: unused since moving the token table.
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
- `r12 + 0x80000`: token array (16,384 x 32-byte slots: `u32 kind`,
  `u32 line`, `u32 col`, `u32 off`, `u64 val_or_len`, `u32 aux`; max
  16,383 source tokens plus trailing `TOK_EOF`).

The compiler runs a signature discovery pass for all `routine`
declarations (before `entry`), compiles `entry` first at code offset `0`
(`0x4000b0`), compiles each `routine` in declaration order, patches
string and call relocations, and writes the final ELF64 to stdout.
Forward calls, mutual recursion and direct recursion resolve through the
call relocation table. No bytes are written to stdout until compilation
succeeds.

Generated executables have a 232-byte ELF64 header with:

- `PT_LOAD` (`r-x`, vaddr `0x400000`, entry `0x4000e8`): machine code
  followed immediately by read-only string literal bytes addressed with
  RIP-relative `lea rax, [rip + disp32]`.
- `PT_LOAD` (`rw-`, vaddr `0x600000`, `p_filesz=0`, `p_memsz=0x1000`):
  zero-initialized BSS holding the `stdin.read_all` arena base pointer
  and bump offset (`[0x600000]`, `[0x600008]`) and the `bytes` arena
  base pointer and bump offset (`[0x600010]`, `[0x600018]`).
- `PT_GNU_STACK` (`rw-`): non-executable stack.
- No interpreter or dynamic libraries.

Exit codes of `dilocc0`:

- `0`: compilation succeeded; ELF64 written to stdout.
- `1`: `mmap`, `read` or `write` error (`EINTR` retried). A failed compiler
  mapping or read writes one newline-terminated diagnostic to stderr
  (`io error: mmap failed` or `io error: read failed`) and no ELF bytes.
- `2`: compile error; writes `line:col: error: <message>` to stderr and
  writes nothing to stdout.

## Supported language subset

The lexer recognizes all 18 reserved words from
[docs/language.md](../../docs/language.md), identifiers
(`[A-Za-z_][A-Za-z0-9_]*`, max 48 bytes, case-sensitive), decimal
integer literals (unsigned magnitude up to `9223372036854775808`, with
signed range enforced by the parser), single-line double-quoted string
literals (`\\`, `\"`, `\n`, `\r`, `\t`), `//` line comments, LF/CR/CRLF
line endings, punctuation, and the arithmetic/comparison operators
defined in [grammar/diloscript.ebnf](../../grammar/diloscript.ebnf).
Outside strings and line comments, a byte above `0x7f` fails at its
one-based byte column with `unexpected character`. The digit check uses
unsigned bounds in both the dispatch and integer loops.
Unexpected characters (including lone `!`, control bytes inside strings,
and NUL bytes outside comments), malformed integers (`12abc`), overflow
above the target signed range, invalid escapes and unterminated strings
fail at compile time. Leading zeros on decimal literals are accepted per
[docs/language.md](../../docs/language.md).

Supported program structure:

- `unit <path>;`
- Zero or more access declarations (duplicates and any other access path
  are rejected): `access stdout.write;`, `access stdin.read;`,
  `access stderr.write;`.
- Zero or more `routine <ident>([<params>]) returns <type> <body> end`
  declarations before `entry` (max 64 routines, max 8 parameters each;
  return types are `i32`, `i64`, `bool`, `text`, `bytes` and `void`;
  parameter and local types are `i32`, `i64`, `bool`, `text` and
  `bytes`). Parameter names must
  be unique within the routine and cannot be reassigned or redeclared as
  locals. Routine names cannot duplicate another routine or `entry`;
  calling `entry` as a routine is rejected.
- One `entry <ident> returns i32 <body> end` (required for executable
  output, followed immediately by EOF; `i64`, `bool`, `text` and `void`
  entry return types are rejected with `entry must return i32`).
- Statements:
  - `stdout.write(<text_expr>);` / `stderr.write(<text_expr>);`
    (require unit-level `access stdout.write;` / `access stderr.write;`,
    enforced inside routines as well; accept any `text` expression
    including literals, variables, parameters and calls). Non-empty
    writes loop on `EINTR` and partial writes and exit `1` on write
    failure; empty `text` emits no syscall.
  - `<routine>(<args>);` (statement call; allowed for `void` and
    non-void routines, return value discarded).
  - `bytes` mutating statement calls:
    - `bytes.push_u8(buf, value_i32);` (rejects frozen, `value` outside
      `0`..`255`, or full buffer with exit `7`).
    - `bytes.push_u32_le(buf, value_i64);` (rejects frozen, `value`
      outside `0`..`4294967295`, or `< 4` bytes free with exit `7`).
    - `bytes.push_slice(buf, src_text);` (checks frozen even when
      `src_text` is empty; rejects frozen or insufficient capacity with
      exit `7`).
    - `bytes.patch_u32_le(buf, offset_i64, value_i64);` (checks frozen
      and `value` outside `0`..`4294967295` with exit `7`; checks
      `offset < 0`, `len < 4`, or `offset > len - 4` with exit `5`).
    - All checks run before any byte write or length update; these calls
      are rejected in expression position.
  - `bind <ident> of <type> = <expr>;` (immutable; `i32`, `i64`, `bool`,
    `text` or `bytes`).
  - `vary <ident> of <type> = <expr>;` (mutable; `i32`, `i64`, `bool`,
    `text` or `bytes`).
  - `<ident> = <expr>;` (requires declared `vary` binding of matching
    type; no implicit conversions).
  - `when <bool_expr> then <body> [otherwise <body>] end`.
  - `while <bool_expr> do <body> end` (condition reevaluated on every
    iteration; body has its own lexical scope saved/restored like
    `when`; no `break`/`continue`; does not satisfy non-void return
    analysis because the loop may run zero times).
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
  - Module-qualified expression calls:
    - `text.len(s)` -> `i64` byte length (`0` or positive).
    - `text.byte_at(s, index)` -> `i32` in `0`..`255` (requires `s` of
      `text` and `index` of `i64`; unsigned byte load, no Unicode
      normalization or character indexing; exits `5` if `index < 0` or
      `index >= len`).
    - `text.slice(s, start, end)` -> immutable `text` view (end
      exclusive; requires `s` of `text`, `start`/`end` of `i64`; exits
      `5` if `start < 0`, `end < 0`, `end < start`, or `end > len`;
      empty slices return `(0, 0)` without dereferencing backing memory;
      no heap copy).
    - `stdin.read_all(max_bytes)` -> immutable `text` (requires
      `access stdin.read;`, `max_bytes` of `i64`). Lazily maps a single
      fixed 1,048,576-byte (1 MiB) anonymous `mmap` arena tracked in BSS
      at `0x600000`, reads through EOF retrying `EINTR`, performs a
      1-byte overflow probe on the stack when the cap is reached,
      advances the bump offset by bytes actually read, and returns
      `(0, 0)` when empty. Backing memory is never freed or overwritten,
      so all `text` views and slices remain valid for the process
      lifetime and repeated reads cannot allocate beyond 1 MiB total.
    - `bytes.alloc(cap_i64)` -> opaque `bytes` handle. Lazily maps a
      single fixed 4,194,304-byte (4 MiB) zero-initialized anonymous
      `mmap` arena tracked in BSS at `0x600010` (`[0x600010]=base`,
      `[0x600018]=used`). Each allocation reserves a 32-byte header
      (`+0 data_ptr`, `+8 len`, `+16 cap`, `+24 frozen`) plus
      `align8(cap)` bytes (so max single `cap` is `4,194,272`, and
      `alloc(0)` still charges 32 bytes against the 4 MiB budget). Exits
      `7` on `cap < 0` or budget exhaustion, `1` on `mmap` failure.
      Copying a `bytes` handle (binding, assignment, parameter, return)
      copies the handle so all copies alias the same shared header and
      backing storage.
    - `bytes.len(buf)` / `bytes.cap(buf)` -> `i64`.
    - `bytes.byte_at(buf, index_i64)` -> `i32` in `0`..`255` (exits `5`
      if `index < 0` or `index >= len`).
    - `bytes.freeze(buf)` -> immutable `text`. Irreversibly sets
      `header.frozen = 1`, so every alias rejects subsequent mutations
      with exit `7`. Returns `(0, 0)` when `len == 0` or
      `(data_ptr, len)` otherwise. Idempotent on already-frozen buffers.
      Backing storage lives for the process lifetime and is never reused
      or freed.
    - `bytes` rejects `==`, `!=`, `<`, `<=`, `>`, `>=`, arithmetic,
      unary `-`, `not`, `when`, direct `stdout.write`/`stderr.write`
      (freeze first), and implicit conversions.
  - Parentheses `(<expr>)`.
  - Unary `-` (`i32` or `i64`) and `not` (`bool`).
  - Binary `*`, `/`, `%`, `+`, `-` (`i32` or `i64`, standard precedence,
    left-associative; both operands must have the same integer type).
  - Signed comparisons `<`, `<=`, `>`, `>=` (two matching `i32` or `i64`
    operands, returning `bool`; rejected for `text` and `bool`).
  - Ordering comparisons bind more tightly than equality. Both sides
    of `==` and `!=` are complete comparisons. A Boolean result context
    permits integer operands inside either comparison. For example,
    `false != -2 < -1` means `false != (-2 < -1)`. A contextual integer
    width still applies to literals, and `1 < 2 == 3` is a type error.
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
  - Runtime `text.byte_at` and `text.slice` bounds failures exit `5`
    (checks reject negative indices before unsigned comparisons to avoid
    overflow).
  - Runtime `stdin.read_all` capacity/limit failures exit `6` (negative
    `max_bytes`, `max_bytes > 1048576`, or input exceeding `max_bytes`
    or remaining 1 MiB arena budget). I/O errors exit `1`.
  - Runtime `bytes` allocation, capacity, frozen-mutation and value-range
    failures exit `7`; `bytes.byte_at` and `bytes.patch_u32_le` offset
    bounds failures exit `5`.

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
594e3afb10a5ecec8f4d53d201d4ebfddd71f47f651d75d6fb64e9bb51a0d0b9  dilocc0
c1730f198707b95ccd4fc9292ed37ead4ec51f76684d9d2caefffd949cadf9d9  hello (from examples/hello.dilo)
9de2827967a882ebd54cc02c2a9718b34169dc71c610db0aa0b5458a0ded6f92  square (from examples/square.dilo)
b6d45de6c6d78a9b379ba74fb24350524c38ca5b0b8c7206af0ed52b120cd0b5  lex_demo (from bootstrap/dilocc0/lex_demo.dilo)
f742d08ffa60ebadac689d45586e05ff5f9a71009652a5086a59706872c557ce  elf_gen_demo (from bootstrap/dilocc0/elf_gen_demo.dilo)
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
  `stdin.read_all`, `text.len`/`text.byte_at`/`text.slice`, bindings,
  reassignment, parameters, returns, `==`/`!=`, `stdout.write` and
  `stderr.write`), opaque handle `bytes` (`alloc`, `len`, `cap`,
  `byte_at`, `push_u8`, `push_u32_le`, `push_slice`, `patch_u32_le`,
  `freeze`), and `void` (routine return only). Unsigned integers, other
  widths, generics, collections, UTF-8 validation, string concatenation,
  filesystem/network access, general ownership/borrowing checks,
  `Secret<T>` tracking, libraries, `break`, `continue`, and logical
  `and`/`or` are not implemented.
- Lifetime note: this is not a general ownership system or borrow
  checker. `bytes` uses a single process-lifetime bump-allocated 4 MiB
  `mmap` arena with shared handle aliasing and irreversible runtime
  freezing (`frozen = 1`), and `stdin.read_all` uses a separate 1 MiB
  process-lifetime arena. Freed/reusable buffers and static borrow
  analysis remain future work.
- Unresolved language-design decisions remain conservative/provisional:
  shadowing of an enclosing variable or parameter name is rejected;
  runtime `+`/`-`/`*`/unary `-` wrap; runtime `/` and `%` exit `3` on
  zero divisor and `4` on `MIN / -1` or `MIN % -1`; `text.byte_at`,
  `text.slice`, `bytes.byte_at` and `bytes.patch_u32_le` offset errors
  exit `5`; `stdin.read_all` limit/budget errors exit `6`; `bytes`
  allocation/capacity/freeze/value-range errors exit `7`; untyped
  literals on the LHS of comparisons default to `i32` if in range, so
  `100 == counter_i64` fails while `counter_i64 == 100` succeeds.
- Caps: 64 routines, 8 parameters per routine, 1,024 call relocations,
  64 simultaneously live variable entries and 512 bytes of local frame
  storage per invocation, 48-byte identifiers, 16,383 source tokens,
  65,536-byte input/string pool/data buffer, 131,072-byte code buffer,
  1,048,576-byte total `stdin.read_all` arena, 4,194,304-byte total
  `bytes` arena (32-byte header + `align8(cap)` per buffer), 64 shared
  nesting levels for blocks, loops, calls and expressions, and 1,024
  text-literal relocations.
- Each routine invocation allocates a fixed 512-byte local frame even if
  fewer locals are declared (so very deep recursion consumes ~528 bytes
  plus argument slots per frame).
- The expanded token table lets this stage compile the combined
  [AST builder](../../compiler/AST.md) with the existing lexer and parser.
  The next frontend stage is name resolution and type checking.
