# Hex seed experiment

A 338-byte Linux x86-64 executable that reads hexadecimal pairs from standard input and writes the resulting bytes to standard output. It is a first experiment in bootstrapping, not a Diloscript compiler. Linux x86-64 is the first bootstrap target.

- `hex0.hex`: the full ELF in hexadecimal.
- `hex0.elf`: the corresponding machine-code executable.
- `hex0.listing.txt`: instruction bytes and their explanations, indexed from the start of the ELF.
- `test.sh`: optional shell-based checks; no compiler or assembler is needed.

The ELF has a single read/execute load segment and a non-executable stack. There is no interpreter or dynamic library. The code uses Linux read, write and exit system calls. It handles uppercase and lowercase hex, ignores ASCII space, tab, CR and LF, and exits with 2 on invalid input or an incomplete pair. It exits with 1 on a failed read or write (an interrupted system call is not retried). Output is written as it is decoded; an error may leave partial output. This deliberately uses one-byte reads and writes, so it is not intended as a general-purpose fast decoder.

## Run

On Linux x86-64:

```sh
chmod +x hex0.elf
printf '48 65 6c 6c 6f 0a' | ./hex0.elf
sh test.sh
```

The first command sets the executable bit if necessary. The output is `Hello`; the test script should report 10/10 checks passed. The seed has been tested on Linux x86-64, not Android or ARM64.

The seed can recreate its own executable from its hex representation:

```sh
./hex0.elf < hex0.hex > rebuilt.elf
cmp hex0.elf rebuilt.elf
```

SHA-256 of the executable:

```text
ebbab098d0bbeee65c2af20b0d486f315b00c77e22458fdc488eb3742af24ae3
```

The experiment proves that we can start from a small native executable and recover bytes without a compiler toolchain. It does not prove that Diloscript can compile itself. The next step is to extend the seed with symbolic addresses.

## Annotated hex (second seed)

The original decoder accepts only hex and whitespace. `hex0c` adds line comments, allowing the instruction bytes and explanations to live in the same source file. A `#` starts a comment; CR, LF or EOF ends it. A comment does not discard a pending nibble. Other input rules and exit codes are unchanged. Read and write retry `EINTR`; other I/O errors still return 1. A failure can leave previously decoded bytes in the output.

- `hex0c.hex` is the plain representation used by the first seed.
- `hex0c.hexsrc` is the annotated representation of the same 477-byte executable.
- `hello.hexsrc` is a small stand-alone ELF program used to check that the second seed can produce a different runnable file.

On Linux x86-64, from this directory:

```sh
chmod +x hex0.elf
./hex0.elf < hex0c.hex > hex0c.elf
chmod +x hex0c.elf
./hex0c.elf < hex0c.hexsrc > rebuilt.elf
cmp hex0c.elf rebuilt.elf
./hex0c.elf < hello.hexsrc > hello.elf
chmod +x hello.elf
./hello.elf
sh test-hex0c.sh
```

Expected output from `hello.elf`: `Hello from Diloscript bootstrap!`

Expected SHA-256 sums:

```text
40028616e6a6ea6e249152aaab8024eb1d20d60ab61d293b4d6102de48dc50cb  hex0c.elf
90471e1980d1b24eabc3a51cf5c2bd65185c0485006e6a50ee24cb3ec4c0d2f5  hello.elf
```

The second test script covers 23 cases, including the byte range, comments, invalid input, I/O failures, self-reproduction and execution of the separate ELF. The committed source and executable seed are enough to reproduce these programs; no assembler or compiler is required. The output ELF files are build artifacts and are not committed. Neither seed understands the Diloscript grammar or resolves symbolic labels yet.

## Relative labels (third seed)

`hex1` resolves relative addresses in annotated hex files. The resolver is a
657-byte ELF executable built by `hex0c`. It accepts the same hexadecimal,
whitespace and comment syntax, plus two forms:

- `:A` defines label A at the current output offset.
- `@A` writes a signed 32-bit little-endian displacement from the end of
  that field to label A.

The names are single uppercase letters A through Z. Definitions and
references can occur only at byte boundaries. Both forward and backward
references work; duplicate definitions and missing labels are errors.

For example, `e9 @A 90 :A cc` produces `e9 01 00 00 00 90 cc`.
The opcode is still written in hex; only the address is resolved.

The resolver reads at most 65,536 bytes of input into an anonymous
read/write mapping, then scans twice: first to record labels and count
output bytes, then to resolve references. The 131,072-byte output buffer
bounds all possible expansions. It produces no output for invalid input
(exit 2); I/O or allocation failures return 1. Interrupted read/write
system calls are retried. There are no runtime library dependencies.
The code segment is read/execute and the stack is non-executable.

```sh
./hex0.elf < hex0c.hex > hex0c.elf
chmod +x hex0c.elf
./hex0c.elf < hex1.hexsrc > hex1.elf
chmod +x hex1.elf
./hex1.elf < hello.hex1src > hello.elf
chmod +x hello.elf
./hello.elf
sh test-hex1.sh
```

`hello.hex1src` uses symbolic references instead of manually calculated
displacements. Its output is byte-for-byte identical to the previous
`hello.hexsrc`.

SHA-256 of the third seed:

```text
b66c7059a603d44a306428be95c652f58ba2820ebc38c7c369c7ff6b7404e801
```

The annotated machine bytes are the bootstrap source. GNU binutils was used
during development to check instruction encodings; neither it nor any
compiler or linker is necessary to rebuild the seed from this source.
The 35 shell checks cover malformed input, forward/backward references,
buffer limits, exact reconstruction, and executable output. The resolver
still does not parse instruction mnemonics or Diloscript source.

## Minimal mnemonics (fourth seed)

`hex2` is a 1,299-byte Linux x86-64 executable built by `hex1` from
`hex2.hexsrc`. It preserves raw hexadecimal bytes, comments and `hex1`
label resolution, and adds a minimal ASCII case-insensitive mnemonic
translator for five instructions.

- `hex2.hexsrc`: annotated `hex1` source for the 1,299-byte executable
  (22 labels used: `A`-`R`, `W`-`Z`; zero external build dependencies).
- `hello.hex2src`: Hello World ELF source using `SYSCALL`, `XOR EDI,EDI`,
  `hex1` labels (`:E`, `:X`, `:M`, `@E`, `@X`, `@M`) and raw hex for the
  remaining instructions.
- `test-hex2.sh`: 100 shell checks covering raw hex compatibility,
  mnemonics, case insensitivity, label mixing, malformed input, buffer
  limits, self-reproduction, I/O errors and execution of generated ELFs.

### Exact input syntax

Input is read from standard input up to 65,536 bytes (`0x10000`). Input
longer than 65,536 bytes exits with status `2` and writes nothing.

- **Whitespace**: ASCII space (`0x20`), tab (`0x09`), LF (`0x0A`) and CR
  (`0x0D`) separate tokens.
- **Comments**: `#` starts a comment running through CR, LF or EOF.
  Comments may contain arbitrary bytes (including `0x00` and `0xFF`) and
  do not discard a pending hex nibble.
- **Labels**: `:A` through `:Z` defines a label at the current output
  offset; `@A` through `@Z` emits a signed 32-bit little-endian
  displacement from the end of that 4-byte field to the target label.
  Both require a byte boundary (no pending hex nibble). Forward and
  backward references work. Duplicate definitions, missing labels and
  label characters outside uppercase `A`-`Z` exit `2`.
- **Words**: a maximal contiguous run of ASCII `[0-9A-Za-z_]` is read as
  one word, stopping at whitespace, `#`, `:`, `@` or EOF (any other
  trailing byte fails on the next token with exit `2`).
  - **Raw hex word**: if every byte in the word is in `[0-9A-Fa-f]`, its
    digits feed the nibble accumulator in order (preserving `hex1`
    behavior, including split nibbles across comments such as
    `4# comment\r8`). An odd total nibble count at EOF, `:`, `@` or a
    mnemonic exits `2`.
  - **Mnemonic word**: if the word contains at least one non-hex word
    character (`[G-Zg-z_]`), it must start at a byte boundary and match
    one of the supported forms below (ASCII case-insensitive):

| Syntax | Encoding (hex) | Size |
| --- | --- | --- |
| `NOP` | `90` | 1 byte |
| `RET` | `c3` | 1 byte |
| `SYSCALL` | `0f 05` | 2 bytes |
| `XOR EAX,EAX` | `31 c0` | 2 bytes |
| `XOR EDI,EDI` | `31 ff` | 2 bytes |

For `XOR`, at least one ASCII space or tab is required after `XOR`, and
zero or more spaces or tabs are allowed around `,`. Newlines and `#`
comments are not allowed inside a `XOR` instruction. Unrecognized words,
glued forms (such as `0NOP`, `NOPX`, `NOPNOP`, `0g`, `0x90`, `XOREAX,EAX`)
and unsupported operands (`XOR EAX,EDI`, `XOR EDI,EAX`, `XOR ECX,ECX`,
`XOR RAX,RAX`) exit `2`.

### Runtime, exit codes and limits

`hex2` uses a single 204,800-byte (`0x32000`) anonymous read/write `mmap`
region holding the 65,537-byte input read window, a 131,072-byte
(`0x20000`) output buffer (bounding the worst-case expansion of 2 bytes
of `@A` to 4 bytes of output) and 26 `uint32_t` label slots. It scans
twice: pass 0 validates syntax, records labels and computes output
offsets; pass 1 writes bytes and resolves displacements.

- Exit `0`: all output written to stdout.
- Exit `1`: `mmap`, `read` or `write` error (`EINTR` is retried on
  `read` and `write`).
- Exit `2`: malformed input, unknown/unsupported mnemonic, label error,
  pending nibble error or input over 65,536 bytes. No stdout bytes are
  emitted on exit `2`.

The ELF has one read/execute `PT_LOAD` segment, a non-executable
`PT_GNU_STACK` segment (`rw-`), and no dynamic library or interpreter
dependencies.

**Limitations:**

- Only `NOP`, `RET`, `SYSCALL`, `XOR EAX,EAX` and `XOR EDI,EDI` are
  translated. Instructions such as `MOV`, `ADD`, `JMP`, `CALL`, other
  registers, immediates and general `XOR r32,r32` pairs are not
  supported.
- Words made solely of hex letters (such as `DEAD` or `CAFE`) are still
  parsed as raw hex nibbles to preserve `hex1` compatibility. `ADD`
  alone or `ADD EAX,EAX` exits `2`, whereas `ADD 0` would decode as hex
  `ad d0`.
- Labels remain restricted to 26 single uppercase letters (`A`-`Z`).
- Input is capped at 65,536 bytes and output at 131,072 bytes.
- Only Linux x86-64 is targeted; `hex2` does not parse Diloscript syntax.

### Build and test

On Linux x86-64, from this directory:

```sh
chmod +x hex0.elf
./hex0.elf < hex0c.hex > hex0c.elf
chmod +x hex0c.elf
./hex0c.elf < hex1.hexsrc > hex1.elf
chmod +x hex1.elf
./hex1.elf < hex2.hexsrc > hex2.elf
chmod +x hex2.elf
./hex2.elf < hex2.hexsrc > rebuilt.elf
cmp hex2.elf rebuilt.elf
./hex2.elf < hello.hex2src > hello.elf
chmod +x hello.elf
./hello.elf
sh test-hex2.sh
```

`hello.hex2src` produces the exact same 262-byte `hello.elf` as
`hello.hexsrc` and `hello.hex1src` (`Hello from Diloscript bootstrap!`).
On non-x86-64 hosts with QEMU user-mode emulation installed, run
`RUNNER=qemu-x86_64 sh test-hex2.sh`.

Expected SHA-256 sums:

```text
948419d0e83516a9b20db09242720fab1faf792a3727a092ece53c823e6dfade  hex2.elf
90471e1980d1b24eabc3a51cf5c2bd65185c0485006e6a50ee24cb3ec4c0d2f5  hello.elf
```

`hex2.elf` and `hello.elf` are build artifacts and are not committed.
`llvm-objdump` was used only during development to inspect generated
instruction bytes; no external assembler, compiler, Python, C, Rust or
LLVM is required to build or run `hex2`.

`hex2` and `test-hex2.sh` (100/100 checks) were verified on
`aarch64 Android (Termux)` using `qemu-x86_64` 11.1.4 rather than
bare-metal Linux x86-64. `test-hex2.sh` tests I/O errors with
`0>/dev/null` and `1</dev/null` so `-EBADF` is triggered both natively
and under Android bionic (which reopens closed stdio descriptors `0`/`1`
to `/dev/null` before executing a binary). The earlier `test-hex0c.sh`
and `test-hex1.sh` scripts remain unchanged and pass all checks under
`qemu-x86_64` once those two redirections are replaced accordingly.

## Register and immediate encoding (fifth seed)

`hex3` is a 1,620-byte Linux x86-64 executable built by `hex2` from
`hex3.hexsrc`. It preserves raw hex, comments, `hex1` labels (`:A`-`:Z`,
`@A`-`@Z`), `NOP`, `RET` and `SYSCALL`, and replaces the fixed `XOR`
patterns from `hex2` with operand encoding across the eight 32-bit GPRs:

- `EAX` (0), `ECX` (1), `EDX` (2), `EBX` (3), `ESP` (4), `EBP` (5),
  `ESI` (6), `EDI` (7).

Files added:

- `hex3.hexsrc`: annotated `hex2` source (24 labels: `A`-`T`, `W`-`Z`).
- `hello.hex3src`: Hello World ELF source using `MOV r32, imm32`,
  `XOR EDI, EDI`, `SYSCALL`, `hex1` labels and raw hex for the remaining
  instructions.
- `test-hex3.sh`: 196 shell checks (supports optional `RUNNER=`).

Supported instruction forms (ASCII case-insensitive, byte boundary only):

- `NOP` -> `90`
- `RET` -> `c3`
- `SYSCALL` -> `0f 05`
- `XOR dst, src` -> `31` followed by `0xc0 | (src << 3) | dst` for all
  64 register pairs.
- `MOV dst, imm32` -> `(0xb8 + dst)` followed by a 4-byte little-endian
  unsigned 32-bit immediate (`0`..`4294967295` or `0x0`..`0xffffffff`,
  case-insensitive `0x`/`0X` and hex digits).

Operand and syntax rules:

- `MOV` and `XOR` require at least one ASCII space or tab after the
  mnemonic and allow zero or more spaces or tabs around `,`. Newlines
  and `#` comments inside an instruction are rejected.
- `MOV` immediates accept decimal digits (`[0-9]+`) or `0x`/`0X`
  followed by one or more hex digits (`[0-9A-Fa-f]+`). Leading zeros are
  allowed in both forms (no octal prefix). Overflow above `0xffffffff`
  is rejected on each digit before accumulation can wrap 64 bits.
- Missing commas, extra commas, signs (`-1`, `+1`), bare `0x`/`0X`,
  register names as `MOV` immediates, 64-bit/16-bit/8-bit/extended
  registers (`RAX`, `AX`, `AL`, `R8D`, etc.), unsupported instructions,
  standalone `0x...` tokens, pending nibbles, label errors and input over
  65,536 bytes exit `2` with no stdout output.
- Memory layout and exit codes match `hex1` and `hex2`: one 204,800-byte
  (`0x32000`) anonymous RW `mmap`, 65,536-byte input cap, 131,072-byte
  output cap, exit `0` on success, `1` on `mmap`/`read`/`write` error
  (`EINTR` retried), `2` on invalid input.

Build and test from this directory (on Linux x86-64; prefix test with
`RUNNER=qemu-x86_64` on non-x86-64 hosts):

```sh
chmod +x hex0.elf
./hex0.elf < hex0c.hex > hex0c.elf
chmod +x hex0c.elf
./hex0c.elf < hex1.hexsrc > hex1.elf
chmod +x hex1.elf
./hex1.elf < hex2.hexsrc > hex2.elf
chmod +x hex2.elf
./hex2.elf < hex3.hexsrc > hex3.elf
chmod +x hex3.elf
./hex3.elf < hex3.hexsrc > rebuilt.elf
cmp hex3.elf rebuilt.elf
./hex3.elf < hello.hex3src > hello.elf
chmod +x hello.elf
./hello.elf
sh test-hex3.sh
```

Expected SHA-256 sums:

```text
2e37666d5d49abd000c8f3c8c9be2fddb3108db7f22c71f0454f32752e073751  hex3.elf
90471e1980d1b24eabc3a51cf5c2bd65185c0485006e6a50ee24cb3ec4c0d2f5  hello.elf
```

`hex3.elf` and `hello.elf` are not committed. `llvm-objdump` was used
only during development to verify encodings and ELF headers; no external
compiler, assembler, linker or runtime is required to build or run
`hex3`.

Limitations:

- Only `NOP`, `RET`, `SYSCALL`, `XOR r32, r32` and `MOV r32, imm32` are
  implemented. There is no 64-bit register support, memory addressing,
  branches/calls by mnemonic, `ADD`/`SUB`/`CMP`, or label expressions as
  `MOV` immediates.
- Pure hex-letter words outside `MOV`/`XOR` operands (such as `DEAD` or
  `CAFE`) remain raw hex bytes for `hex1` compatibility (`ADD` alone or
  `ADD EAX,1` fails with exit `2`, while `ADD 0` decodes as `ad d0`).
- Labels remain limited to 26 single uppercase letters (`A`-`Z`). Input
  is capped at 65,536 bytes and output at 131,072 bytes.
- Only Linux x86-64 is targeted; `hex3` does not parse Diloscript.

## Symbolic assembler (sixth seed)

`hex4` is a 2,733-byte Linux x86-64 executable built by `hex3` from
`hex4.hexsrc`. It keeps all `hex3` behavior (raw hex, `#` comments,
`:A`-`:Z` / `@A`-`@Z` labels, `NOP`, `RET`, `SYSCALL`, `XOR r32, r32`
and `MOV r32, imm32`) and adds named symbols plus `!`-prefixed branch,
32-bit ALU/MOV and basic 64-bit instructions.

Files added:

- `hex4.hexsrc`: annotated `hex3` source (26 labels: `A`-`Z`;
  18-entry `bang_table` at 8 bytes per entry).
- `hello.hex4src`: Hello World ELF source using `!LEA`, `!CMP`, `!JNZ`,
  `!JMP`, `MOV r32, imm32`, `XOR EDI, EDI`, `SYSCALL` and named labels
  (`48 83 f8 21` remains raw hex for `cmp rax, 33`).
- `sum55.hex4src`: 296-byte ELF that calls a subroutine, loops from 1 to
  10, checks that the sum is 55, prints `sum = 55` via `!LEA` and the
  Linux `write` syscall, and exits `0` only on match.
- `test-hex4.sh`: 149 shell checks (optional `RUNNER=`; binary fixtures
  use shell `printf` rather than `awk` for NUL-byte portability).

### Memory layout and symbol table

`hex4` maps a single 417,792-byte (`0x66000`) anonymous read/write
region:

- `r12 + 0x00000`: input buffer (`0x20001` read window; max 131,072
  bytes of input).
- `r12 + 0x21000` (`r14`): output buffer (262,144 bytes, bounding the
  worst-case 2x expansion of 65,536 `@A` references).
- `r12 + 0x61000` (`r15`): legacy 26-slot table for `:A`-`:Z` (`uint32_t`
  offsets initialized to `0xffffffff`).
- `r12 + 0x61100` (`r15 + 0x100`): named symbol count (`uint32_t`).
- `r12 + 0x62000` (`r15 + 0x1000`): named symbol table, 256 fixed
  64-byte slots (`uint32_t offset`, `uint32_t name_len`, 56-byte ASCII
  name).

Named symbol syntax:

- Definition: `:{name}` at a byte boundary (no pending hex nibble).
- Reference: `@{name}` at a byte boundary (or as the target operand of
  `!` branch instructions and `!LEA`).
- Names are case-sensitive ASCII `[A-Za-z_][A-Za-z0-9_]*`, length 1 to
  56 bytes. No whitespace or comments are allowed inside `{...}`.
- Pass 0 validates syntax, records definitions (rejecting duplicates and
  table overflow beyond 256 symbols) and advances the output offset.
  Pass 1 resolves all references (rejecting undefined symbols).
- Legacy `:A`-`:Z` / `@A`-`@Z` remain in the separate 26-slot table, so
  `:A` and `:{A}` do not alias or share capacity.

Relocation calculation:

- Every `@A` or `@{name}` field writes a signed 32-bit little-endian
  displacement `target_offset - (field_offset + 4)`, measured from the
  end of the 4-byte field (which equals the end of `!JMP`, `!CALL`,
  `!Jcc` and `!LEA`).
- Displacement is computed in signed 64-bit arithmetic and rejected if
  sign-extending the low 32 bits does not match the 64-bit result
  (overflow check). With the current 262,144-byte output cap, valid
  displacements cannot exceed `[-262144, +262140]`.

### Supported instructions

Legacy forms (no `!` prefix, preserved from `hex3`):

- `NOP` (`90`), `RET` (`c3`), `SYSCALL` (`0f 05`).
- `XOR dst32, src32` (`31`, ModR/M `0xc0 | (src << 3) | dst`).
- `MOV dst32, imm32` (`0xb8 + dst`, 4-byte LE unsigned 32-bit imm).

New `!`-prefixed forms (explicit prefix keeps raw hex unambiguous; ASCII
case-insensitive mnemonics and register names):

| Form | Encoding (hex) | Size |
| --- | --- | --- |
| `!JMP @lbl` | `e9 disp32` | 5 |
| `!CALL @lbl` | `e8 disp32` | 5 |
| `!JZ @lbl` | `0f 84 disp32` | 6 |
| `!JNZ @lbl` | `0f 85 disp32` | 6 |
| `!JL @lbl` | `0f 8c disp32` | 6 |
| `!JLE @lbl` | `0f 8e disp32` | 6 |
| `!JG @lbl` | `0f 8f disp32` | 6 |
| `!JGE @lbl` | `0f 8d disp32` | 6 |
| `!MOV dst32, src32` | `89 (0xc0 \| src<<3 \| dst)` | 2 |
| `!ADD dst32, src32` | `01 (0xc0 \| src<<3 \| dst)` | 2 |
| `!SUB dst32, src32` | `29 (0xc0 \| src<<3 \| dst)` | 2 |
| `!CMP dst32, src32` | `39 (0xc0 \| src<<3 \| dst)` | 2 |
| `!AND dst32, src32` | `21 (0xc0 \| src<<3 \| dst)` | 2 |
| `!OR dst32, src32` | `09 (0xc0 \| src<<3 \| dst)` | 2 |
| `!TEST dst32, src32` | `85 (0xc0 \| src<<3 \| dst)` | 2 |
| `!ADD dst32, imm32` | `81 (0xc0 \| 0<<3 \| dst) imm32` | 6 |
| `!SUB dst32, imm32` | `81 (0xc0 \| 5<<3 \| dst) imm32` | 6 |
| `!CMP dst32, imm32` | `81 (0xc0 \| 7<<3 \| dst) imm32` | 6 |
| `!MOV dst64, src64` | `48 89 (0xc0 \| src<<3 \| dst)` | 3 |
| `!LEA dst64, @lbl` | `48 8d ((dst<<3) \| 5) disp32` | 7 |
| `!PUSH reg64` | `(0x50 + reg)` | 1 |
| `!POP reg64` | `(0x58 + reg)` | 1 |

Register sets:

- 32-bit: `EAX` (0), `ECX` (1), `EDX` (2), `EBX` (3), `ESP` (4),
  `EBP` (5), `ESI` (6), `EDI` (7).
- 64-bit: `RAX` (0), `RCX` (1), `RDX` (2), `RBX` (3), `RSP` (4),
  `RBP` (5), `RSI` (6), `RDI` (7).

`@lbl` accepts either `@{name}` or legacy `@A`-`@Z`. `imm32` accepts
unsigned decimal (`[0-9]+`) or `0x`/`0X` hex (`[0-9A-Fa-f]+`), range
`0`..`4294967295` (`0xffffffff`), with leading zeros allowed (no octal
prefix). `!`-prefixed instructions require at least one ASCII space or
tab after the mnemonic and allow zero or more spaces or tabs around `,`.
Newlines and `#` comments inside an instruction are rejected. Mixed
32-bit/64-bit operands, extended registers (`R8`-`R15`), memory operands
other than RIP-relative `!LEA`, `!`-prefixed legacy mnemonics (`!NOP`,
`!RET`, `!SYSCALL`, `!XOR`), and `!MOV r32, imm32` are rejected.

Exit codes:

- `0`: success, all output written.
- `1`: `mmap`, `read` or `write` error (`EINTR` retried).
- `2`: invalid syntax, operand, label, overflow, table exhaustion or
  input over 131,072 bytes; no stdout bytes are written.

### Build and test

On Linux x86-64, from this directory (prefix test scripts with
`RUNNER=qemu-x86_64` on non-x86-64 hosts):

```sh
chmod +x hex0.elf
./hex0.elf < hex0c.hex > hex0c.elf
chmod +x hex0c.elf
./hex0c.elf < hex1.hexsrc > hex1.elf
chmod +x hex1.elf
./hex1.elf < hex2.hexsrc > hex2.elf
chmod +x hex2.elf
./hex2.elf < hex3.hexsrc > hex3.elf
chmod +x hex3.elf
./hex3.elf < hex4.hexsrc > hex4.elf
chmod +x hex4.elf
./hex4.elf < hex4.hexsrc > rebuilt.elf
cmp hex4.elf rebuilt.elf
./hex4.elf < hello.hex4src > hello.elf
chmod +x hello.elf
./hello.elf
./hex4.elf < sum55.hex4src > sum55.elf
chmod +x sum55.elf
./sum55.elf
sh test-hex4.sh
```

Expected SHA-256 sums:

```text
0fb868438501702654b92124a358d7a9d930248e22e2adce542be98f4517da99  hex4.elf
90471e1980d1b24eabc3a51cf5c2bd65185c0485006e6a50ee24cb3ec4c0d2f5  hello.elf
850857bb2272f0679ad86356373831302dfb72dd88321a1ab7d7bb9ea52b59e9  sum55.elf
```

`hex4.elf`, `hello.elf` and `sum55.elf` are not committed. `llvm-objdump`
was used only during development to check encodings (651/651
instructions matched) and ELF program headers; no external compiler,
assembler, linker, Python, C, Rust or LLVM is required to build or run
`hex4`.

### Limitations

- Named symbol table is capped at 256 symbols and 56-byte names; legacy
  `:A`-`:Z` remains a separate 26-slot table.
- Input is capped at 131,072 bytes and output at 262,144 bytes.
- Only legacy registers `EAX`-`EDI` and `RAX`-`RDI` are supported (no
  `R8`-`R15`, `XMM`, 16-bit or 8-bit operands).
- No general memory addressing (`[reg+disp]`), stack-frame indexing,
  64-bit immediate operands, `MUL`/`DIV`/shifts, `SETcc`, or `AND`/`OR`/
  `TEST` with immediate operands.
- Only one encoding is emitted per instruction form (for example,
  `!ADD EAX, 1` emits the 6-byte `81 c0 01 00 00 00` form rather than
  `83 c0 01`).
- Pure hex-letter words outside `!` mnemonics and operands remain raw
  hex bytes for compatibility with earlier stages.
- Only Linux x86-64 is targeted; `hex4` does not parse Diloscript and
  is not a self-hosted Diloscript compiler.
