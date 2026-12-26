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

The first host and target are not yet selected. ARM64 and x86-64 are priorities. OS-specific executable formats, system calls, ABI and debugging support will be handled separately. Supporting a target or linking to existing platform libraries does not make those libraries a required compiler dependency.
