# Compiler and bootstrap

The plan is for `diloc` to become a self-hosting compiler: its source will be written in Diloscript, and it will compile newer versions of itself. A native backend will generate instruction bytes and executable files. We do not plan to require Rust, LLVM or another external compiler as part of the finished toolchain.

The first compiler is a special case. Diloscript source cannot be executed until something translates it. We propose a small, auditable seed written at the machine-code level. Its exact format and architecture are open for review.

## Proposed stages

1. Fix the small source subset, the first instruction set, calling convention and executable format.
2. Create a minimal seed that reads that subset and emits a runnable binary. Document every build input and publish the seed's checksum.
3. Write the first compiler in that subset of Diloscript. Use the seed to build it.
4. Use the resulting compiler to compile its own source and compare the results. Where output is deterministic, require matching bytes across clean builds.
5. Expand the compiler and standard library in small steps. Add independent backends as the first target matures.

A seed is not proof of self-hosting. We will call the compiler self-hosting only after it builds a working compiler from its own source. Bootstrapping also does not make code trustworthy by itself; provenance and reproducible builds matter.

The initial host and target are Linux x86-64. ARM64 is a later target. OS-specific executable formats, system calls, ABI and debugging support will be handled separately. Supporting a target or linking to existing platform libraries does not make those libraries a required compiler dependency.

## Current bootstrap experiment

[bootstrap/experiments/x86_64-linux](../bootstrap/experiments/x86_64-linux/README.md) contains a six-stage Linux x86-64 seed chain (`hex0` -> `hex0c` -> `hex1` -> `hex2` -> `hex3` -> `hex4`):

- `hex0` (338 bytes): raw hexadecimal decoder committed as both source and binary.
- `hex0c` (477 bytes): adds `#` line comments and `EINTR` retries.
- `hex1` (657 bytes): resolves `:A`-`:Z` definitions and `@A`-`@Z` signed 32-bit relative references in two passes.
- `hex2` (1,299 bytes): preserves raw hex, comments and `hex1` labels, and translates `NOP`, `RET`, `SYSCALL`, `XOR EAX,EAX` and `XOR EDI,EDI`.
- `hex3` (1,620 bytes): preserves `hex2` support and encodes `MOV r32, imm32` (decimal or `0x` hex) and all 64 `XOR r32, r32` forms across `EAX`, `ECX`, `EDX`, `EBX`, `ESP`, `EBP`, `ESI` and `EDI`.
- `hex4` (2,733 bytes): adds a 256-slot named symbol table (`:{name}` / `@{name}`, max 56-byte case-sensitive ASCII names, separate from legacy `:A`-`:Z`), 128 KiB input / 256 KiB output buffers, and `!`-prefixed near rel32 branches, 32-bit register/immediate ALU and `!MOV`, and basic 64-bit `!MOV`, RIP-relative `!LEA`, `!PUSH` and `!POP`.

Only `hex0.elf` is committed; later stage binaries are rebuilt directly by the preceding stage with no external compiler, assembler, linker or runtime dependencies.

[bootstrap/dilocc0](../bootstrap/dilocc0/README.md) builds on `hex4` to produce `dilocc0` (16,110 bytes), the first native compiler stage for a subset of Diloscript (`unit`, `access stdout.write;`, `access stdin.read;`, `access stderr.write;`, `routine ... returns <i32|i64|bool|text|bytes|void>`, `entry ... returns i32`, `stdout.write`/`stderr.write`, `stdin.read_all`, `text.len`/`text.byte_at`/`text.slice`, opaque bounded `bytes` buffers with irreversible `bytes.freeze`, call statements and expressions with forward/mutual/recursive calls and up to 8 typed parameters, block-scoped `bind`/`vary`, assignment, `+`/`-`/`*`/`/`/`%`/unary `-`, `==`/`!=` on matching `i32`/`i64`/`bool`/`text`, `<`/`<=`/`>`/`>=` on matching `i32`/`i64`, `true`/`false`, `not`, `when`/`then`/`otherwise`/`end`, `while`/`do`/`end`, and `give`/`give;`). It compiles unmodified `examples/hello.dilo` (336 bytes), `examples/square.dilo` (480 bytes), `bootstrap/dilocc0/lex_demo.dilo` (5,481 bytes), `bootstrap/dilocc0/elf_gen_demo.dilo` (9,652 bytes, which emits runnable Linux x86-64 ELF64 executables from stdin), and [compiler/lexer.dilo](../compiler/README.md) (25,023 bytes, the first compiler component written in Diloscript, emitting deterministic `DLT1` binary token streams). `dilocc0` itself is written in `hex4` assembly. The native [syntax parser](../compiler/README.md#syntax-parser) (22,959 bytes) is also written in Diloscript and reads the lexer's DLT1 stream. It validates the container and checks grammar, but does not yet build a typed AST or emit machine code. The compiler is not self-hosting yet. See [source-processing.md](source-processing.md) for remaining ownership/borrowing work.
