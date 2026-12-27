# dilocc0

`dilocc0` is the first Diloscript compiler stage: a 7,357-byte standalone
Linux x86-64 executable written in `hex4` symbolic assembly and built
through the committed bootstrap chain (`hex0.elf` -> `hex0c` -> `hex1` ->
`hex2` -> `hex3` -> `hex4` -> `dilocc0`). It reads `.dilo` source from
standard input and writes a standalone Linux x86-64 ELF64 executable to
standard output.

This is an initial seed compiler written in `hex4` assembly, not a
self-hosted Diloscript compiler.

## Files

- `dilocc0.hex4src`: compiler source in `hex4` syntax (130 named symbols,
  45,029 bytes; fits within `hex4`'s 256-symbol and 131,072-byte limits).
- `test-dilocc0.sh`: 77 end-to-end shell checks (supports optional
  `RUNNER=`; defaults to direct execution on Linux x86-64).

Built ELF binaries are not committed.

## Architecture and limits

`dilocc0` maps a single 524,288-byte (`0x80000`) anonymous read/write
region:

- `r12 + 0x00000`: source input buffer (max 65,536 bytes).
- `r12 + 0x11000`: token array (4,096 x 32-byte slots; max 4,094 source
  tokens plus trailing `TOK_EOF`).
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

The compiler runs four stages in sequence: lexer (`lex`), recursive
descent parser and type checker (`parse_program`), code emission into
the code/data buffers, and relocation patching plus output emission
(`emit_elf`). No bytes are written to stdout until compilation succeeds.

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
integer literals (`0`..`2147483647`), single-line double-quoted string
literals (`\\`, `\"`, `\n`, `\r`, `\t`), `//` line comments, LF/CR/CRLF
line endings, punctuation, and the arithmetic/comparison operators
defined in [grammar/diloscript.ebnf](../../grammar/diloscript.ebnf).
Unexpected characters (including lone `!`, control bytes inside strings,
and NUL bytes outside comments), malformed integers (`12abc`), overflow
above `2147483647`, invalid escapes and unterminated strings fail at
compile time.

Supported program structure:

- `unit <path>;`
- Zero or more `access stdout.write;` declarations (duplicates and any
  other access path are rejected).
- One `entry <ident> returns i32 <body> end` (followed immediately by
  EOF).
- Statements:
  - `stdout.write("<string>");` (requires `access stdout.write;`).
    Non-empty writes loop on `EINTR` and partial writes and exit `1` on
    write failure; empty strings emit no syscall.
  - `bind <ident> of i32 = <expr>;` (immutable).
  - `vary <ident> of i32 = <expr>;` (mutable).
  - `<ident> = <expr>;` (requires declared `vary` binding of type `i32`).
  - `when <bool_expr> then <body> [otherwise <body>] end`.
  - `give <i32_expr>;` (must hold on every reachable path to the end of
    `entry`).
- Expressions (stack-based runtime evaluation, max nesting depth 64;
  result in `eax`, type tracked as `i32` or `bool`):
  - Literals: decimal `i32` (`0`..`2147483647`), `true`, `false`.
  - Identifiers (declared `i32` variables; self-referential initializers
    are rejected because a variable is added after evaluating its RHS).
  - Parentheses `(<expr>)`.
  - Unary `-` (`i32`) and `not` (`bool`).
  - Binary `*`, `+`, `-` (`i32`, standard precedence, left-associative).
  - Signed comparisons `==`, `!=`, `<`, `<=`, `>`, `>=` (take two `i32`
    operands and return `bool`; chained comparisons such as `1 == 2 == 3`
    are rejected).

Variable storage uses a fixed 512-byte stack frame (`push rbp; mov rbp,
rsp; sub rsp, 512`), assigning slots `[rbp - 8]` through `[rbp - 512]`
in lexical-stack order. `parse_body` saves `var_count` on entry and
restores it on exit (including blocks with early `give`) for `entry` and
each `when`/`otherwise` branch:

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

### Exit status and overflow notes

- `give` passes the `i32` result to Linux `exit(60)` in `edi`. Linux
  exposes only the low 8 bits (`status & 0xff`) as the process exit
  status (for example, `give 256;` exits `0`, `give 257;` exits `1`, and
  `give -1;` exits `255`).
- The draft specification does not yet settle signed integer overflow
  behavior ([docs/roadmap.md](../../docs/roadmap.md)). `dilocc0` rejects
  integer literals above `2147483647` at compile time and executes
  runtime `+`, `-`, `*` and unary `-` directly with 32-bit two's
  complement x86-64 instructions (`add`, `sub`, `imul`, `neg`).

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
c689e2142790184d68ee4d456d237f36f4ef89bdaaa7d6badbb492894ba6c19b  dilocc0
494f8038b46ea1a048d78df5738a8089801a27ec3c52e8e76df56cfa03d331a8  hello (from examples/hello.dilo)
```

No Rust, C, Python, LLVM, external assembler, linker or interpreter is
needed to build or run `dilocc0` or the executables it emits.
`llvm-objdump` was used only during development to inspect ELF headers
and disassembled machine code.

## Limitations and next work

- `routine` declarations and calls are rejected (`routines are not
  supported yet`), so `examples/square.dilo`, `examples/filter.dilo`,
  `examples/reject-network.dilo` and `examples/reject-secret.dilo` do
  not compile yet.
- Only `i32` variables/returns and `bool` expressions in `when`/`not`
  are implemented. `i64`, `bool` variables, `text`, `void`, generics,
  collections, `/` and `%`, boolean `==`/`!=`, and dynamic strings in
  `stdout.write` are not supported.
- Shadowing of an enclosing variable name is rejected until the language
  spec defines shadowing rules. Max 64 simultaneously live variables,
  48-byte identifiers, 4,094 source tokens, 65,536-byte input and string
  pool, 131,072-byte code buffer, 64 shared nesting levels for blocks
  and expressions (for example, 62 nested `when true` blocks succeed and
  63 fail because `parse_expr` and `parse_unary` each take a level), and
  1,024 `stdout.write` relocations.
- Loops, borrowing/ownership checks, `Secret<T>` tracking, networking,
  libraries and other targets (ARM64, WebAssembly, Android) are not
  implemented.
- Next required work: `routine` declarations/calls and parameters,
  `i64` and `bool` bindings, `/` and `%`, lexical block scoping, then
  enough of the language to begin rewriting `diloc` in Diloscript.
