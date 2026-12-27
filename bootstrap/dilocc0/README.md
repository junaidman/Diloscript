# dilocc0

`dilocc0` is the first Diloscript compiler stage: a 9,457-byte standalone
Linux x86-64 executable written in `hex4` symbolic assembly and built
through the committed bootstrap chain (`hex0.elf` -> `hex0c` -> `hex1` ->
`hex2` -> `hex3` -> `hex4` -> `dilocc0`). It reads `.dilo` source from
standard input and writes a standalone Linux x86-64 ELF64 executable to
standard output.

This is an initial seed compiler written in `hex4` assembly, not a
self-hosted Diloscript compiler.

## Files

- `dilocc0.hex4src`: compiler source in `hex4` syntax (160 named symbols,
  58,714 bytes; fits within `hex4`'s 256-symbol and 131,072-byte limits).
- `test-dilocc0.sh`: 105 end-to-end shell checks (supports optional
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
- Zero or more `routine <ident>([<params>]) returns i32 <body> end`
  declarations before `entry` (max 64 routines, max 8 `i32` parameters
  each). Parameter names must be unique within the routine and cannot be
  reassigned or redeclared as locals. Routine names cannot duplicate
  another routine or `entry`; calling `entry` as a routine is rejected.
- One `entry <ident> returns i32 <body> end` (required for executable
  output, followed immediately by EOF).
- Statements:
  - `stdout.write("<string>");` (requires unit-level `access
    stdout.write;`, enforced inside routines as well). Non-empty writes
    loop on `EINTR` and partial writes and exit `1` on write failure;
    empty strings emit no syscall.
  - `<routine>(<args>);` (statement call; return value discarded).
  - `bind <ident> of i32 = <expr>;` (immutable).
  - `vary <ident> of i32 = <expr>;` (mutable).
  - `<ident> = <expr>;` (requires declared `vary` binding of type `i32`).
  - `when <bool_expr> then <body> [otherwise <body>] end`.
  - `give <i32_expr>;` (must hold on every reachable path in `entry` and
    every routine; terminates process in `entry`, returns from frame in
    routines).
- Expressions (stack-based runtime evaluation, max nesting depth 64;
  result in `eax`, type tracked as `i32` or `bool`):
  - Literals: decimal `i32` (`0`..`2147483647`), `true`, `false`.
  - Identifiers (declared `i32` variables or parameters; self-referential
    initializers are rejected because a variable is added after
    evaluating its RHS).
  - Routine calls `<routine>(<args>)` (argument count and `i32` types
    checked; supports forward calls, nested calls and recursion).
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

### Calling convention (internal ABI)

- `_start` (`entry` prologue): `push rbp; mov rbp, rsp; sub rsp, 520`
  (keeps `rsp` 16-byte aligned since the kernel enters `_start` with
  `rsp % 16 == 0`).
- Routine prologue: `push rbp; mov rbp, rsp; sub rsp, 512` (`call`
  pushes 8 bytes and `push rbp` restores `rsp % 16 == 0`).
- Expression temporaries and call arguments each reserve 16 bytes
  (`sub rsp, 16; mov [rsp], rax`), so `rsp` stays 16-byte aligned at
  every call site regardless of expression nesting or odd argument
  counts.
- Arguments are evaluated left-to-right and pushed onto the stack;
  parameter `i` (`0 <= i < n`) sits at `[rbp + 16 + (n - 1 - i) * 16]`.
  On routine entry each parameter is copied into immutable local slot
  `[rbp - (i + 1) * 8]`.
- Caller cleans up `n * 16` bytes after `call` (`add rsp, imm32`).
- Return value is passed in `eax` (`i32`). Only `rbp` and `rsp` are
  callee-saved; all other registers are scratch (`stdout.write` does not
  modify `rbp` or `rsp`).
- Routine `give` restores the frame (`mov rsp, rbp; pop rbp; ret`). Only
  `entry` invokes Linux `exit(60)`.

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
103aa940e68ce8ffb004d549a6f059f81e6dfc557c8900a8ff588c9d016a7b04  dilocc0
4e5d901b52543ede40dbeab1f262b21a9c6d0cd439a1f98e8f728f60dcd7482b  hello (from examples/hello.dilo)
```

No Rust, C, Python, LLVM, external assembler, linker or interpreter is
needed to build or run `dilocc0` or the executables it emits.
`llvm-objdump` was used only during development to inspect ELF headers
and disassembled machine code.

## Limitations and next work

- `examples/square.dilo`, `examples/filter.dilo`,
  `examples/reject-network.dilo` and `examples/reject-secret.dilo`
  remain unsupported because `dilocc0` supports only `i32` parameters,
  variables and return types (`square.dilo` uses `i64`; `filter.dilo`
  uses `bool`; `reject-network.dilo` uses `void` and `network.send`;
  `reject-secret.dilo` uses `Secret<text>` and `void`).
- Only `i32` parameters/variables/returns and `bool` expressions in
  `when`/`not` are implemented. `i64`, `bool` variables, `text`, `void`,
  generics, collections, `/` and `%`, boolean `==`/`!=`, and dynamic
  strings in `stdout.write` are not supported.
- Shadowing of an enclosing variable or parameter name is rejected until
  the language spec defines shadowing rules. Caps: 64 routines, 8
  parameters per routine, 1,024 call relocations, 64 simultaneously live
  variables/parameters per invocation, 48-byte identifiers, 4,094 source
  tokens, 65,536-byte input and string pool, 131,072-byte code buffer,
  64 shared nesting levels for blocks, calls and expressions (for
  example, 62 nested `when true` blocks succeed and 63 fail because
  `parse_expr` and `parse_unary` each take a level), and 1,024
  `stdout.write` relocations.
- Each routine invocation allocates a fixed 512-byte local frame even if
  fewer locals are declared (so very deep recursion consumes ~528 bytes
  plus argument slots per frame).
- Loops, borrowing/ownership checks, `Secret<T>` tracking, networking,
  libraries and other targets (ARM64, WebAssembly, Android) are not
  implemented.
- Next required work: `i64` and `bool` bindings/parameters/returns (to
  compile `examples/square.dilo` and `examples/filter.dilo`), `/` and
  `%`, `void` routines, then rewriting `diloc` in Diloscript.
