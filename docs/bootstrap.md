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

[bootstrap/dilocc0](../bootstrap/dilocc0/README.md) builds on `hex4` to produce `dilocc0` (16,090 bytes), the first native compiler stage for a subset of Diloscript (`unit`, `access stdout.write;`, `access stdin.read;`, `access stderr.write;`, `routine ... returns <i32|i64|bool|text|bytes|void>`, `entry ... returns i32`, `stdout.write`/`stderr.write`, `stdin.read_all`, `text.len`/`text.byte_at`/`text.slice`, opaque bounded `bytes` buffers with irreversible `bytes.freeze`, call statements and expressions with forward/mutual/recursive calls and up to 8 typed parameters, block-scoped `bind`/`vary`, assignment, `+`/`-`/`*`/`/`/`%`/unary `-`, `==`/`!=` on matching `i32`/`i64`/`bool`/`text`, `<`/`<=`/`>`/`>=` on matching `i32`/`i64`, `true`/`false`, `not`, `when`/`then`/`otherwise`/`end`, `while`/`do`/`end`, and `give`/`give;`). It compiles unmodified `examples/hello.dilo` (336 bytes), `examples/square.dilo` (480 bytes), `bootstrap/dilocc0/lex_demo.dilo` (5,481 bytes), `bootstrap/dilocc0/elf_gen_demo.dilo` (9,652 bytes, which emits runnable Linux x86-64 ELF64 executables from stdin), and [compiler/lexer.dilo](../compiler/README.md) (25,023 bytes, the first compiler component written in Diloscript, emitting deterministic `DLT1` binary token streams). `dilocc0` itself is written in `hex4` assembly.

The [syntax parser](../compiler/README.md#syntax-parser) checks DLT1.
The [AST builder](../compiler/AST.md) reuses the same grammar and lexer
to produce and verify DLA1. Its combined source exceeds the original
4,094-token stage0 limit. Moving all four token-table accesses to the
upper half of a 1 MiB arena allows 16,383 source tokens plus EOF.
The 65,536-byte source limit, bootstrap seed and code generator are
unchanged. The compiler still needs a semantic checker and native
backend written in Diloscript to become self-hosting.

## Reproducible build

Use the [build commands](../compiler/AST.md#build-and-run) from the
repository root. The AST test rebuilds from the committed seed twice
and compares every generated stage, including the combined source.
To run the full suite on Linux x86-64, leave `RUNNER` unset. For QEMU
user mode, run `export RUNNER=qemu-x86_64` before the loop.

```sh
set -eu
d=bootstrap/experiments/x86_64-linux
for suite in "$d"/test.sh "$d"/test-hex*.sh bootstrap/dilocc0/test-dilocc0.sh compiler/test-*.sh; do
    sh "$suite"
done
```

The [conformance suite](../tests/conformance/README.md) also exercises
real Linux resource limits and compiler I/O faults. On native Linux
x86-64, the following command runs all ten shell suites before the
curated, resource and generated cases.

```sh
python3 tests/conformance/run.py --existing --iterations 256
```

Two builds from the committed seed on Linux x86-64 produced identical
files. A separate ARM64 Termux build using QEMU x86-64 user mode 11.1.4
matched these sizes and SHA-256 values.

| Binary | Bytes | SHA-256 |
| --- | ---: | --- |
| `hex0` | 338 | `ebbab098d0bbeee65c2af20b0d486f315b00c77e22458fdc488eb3742af24ae3` |
| `hex0c` | 477 | `40028616e6a6ea6e249152aaab8024eb1d20d60ab61d293b4d6102de48dc50cb` |
| `hex1` | 657 | `b66c7059a603d44a306428be95c652f58ba2820ebc38c7c369c7ff6b7404e801` |
| `hex2` | 1,299 | `948419d0e83516a9b20db09242720fab1faf792a3727a092ece53c823e6dfade` |
| `hex3` | 1,620 | `2e37666d5d49abd000c8f3c8c9be2fddb3108db7f22c71f0454f32752e073751` |
| `hex4` | 2,733 | `0fb868438501702654b92124a358d7a9d930248e22e2adce542be98f4517da99` |
| `dilocc0` | 16,090 | `594e3afb10a5ecec8f4d53d201d4ebfddd71f47f651d75d6fb64e9bb51a0d0b9` |
| `lexer` | 25,023 | `140635bb0cf7d7e9f2fb07351bc770f6f8a8df11a03910bc02b949cbf776937f` |
| `parser` | 32,970 | `f01de385f94eae89e52e57269d59589a765b773657d4f19a5304929120c0e9e2` |
| `ast` | 68,733 | `ed7700e2134102c00774672ea6b31d13dca0daf5cdd16304e5f7c83bb9995053` |

The combined AST source has 38,242 bytes and 8,331 tokens including EOF.
Building and verifying its own syntax tree produced 6,030 nodes in a
402,957-byte DLA1 file with SHA-256
`0da86361e4bb13a76b026533de3a37967b6d938ed2f4b4c190745610e1a39c22`.
This exercises the frontend through serialization and verification.
The executable itself was built by `dilocc0`.
