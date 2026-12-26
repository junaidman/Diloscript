# Feature notes

[Language notes](language.md) · [Bootstrap](bootstrap.md) · [Roadmap](roadmap.md)

These are design notes. Syntax beyond the core grammar is not settled.

## Types and errors

Static typing, explicit conversions, immutable bindings by default and a defined order of evaluation. We intend to add records, variants, generics, interfaces, pattern matching, constants and modules after the small compiler works.

Integers and Boolean values come first. Floating point, text and collections need specified representations and calling conventions. Absence and recoverable failure should be represented in types; the exact syntax is open. An ignored error or failed allocation should have a defined outcome.

## Memory

The aim is deterministic resource cleanup and no mandatory tracing garbage collector. Ownership, borrowing, lifetimes, explicit allocation and bounds checking are part of the design work. We need rules for sharing, value moves, reference counting, arenas, custom allocators, zero-copy buffers and foreign calls. A safe subset should reject use-after-free and invalid references.

We will measure actual allocations, stack use and peak process memory. Ownership by itself is not a guarantee against leaks.

## Access and private data

A unit declares access to external operations. Dependencies should not silently gain permissions that the caller did not grant. A future package tool should show changes in requested access during an update.

Candidate capabilities include file and storage access, network destinations, stdout, device identifiers, camera, microphone, environment, process creation, notifications and clipboard.

Secret values must not acquire an ordinary printing or serialization path merely by being passed to another routine. Local-only data and derived values need a well-defined policy. Diagnostics should avoid exposing sensitive values. Work remains on declassification, implicit flows, native code and side channels.

Static checks are one layer. Untrusted native code requires a real OS or host boundary; the compiler cannot enforce arbitrary system-call restrictions by itself.

## Resource accounting

Memory, CPU time, elapsed time, network traffic and persistent storage budgets are proposed. Child tasks should inherit their parent's limits. A charged allocation and whole-process memory are distinct measurements. A host should have a defined way to cancel or reject work on budget exhaustion.

## Compiler

The compiler will be built in stages toward self-hosting, with native machine-code generation. See the [bootstrap plan](bootstrap.md). Optimisation work follows correctness: constant folding, dead-code elimination, inlining, efficient calling conventions, SIMD, and eventually link-time and profile-guided optimisation. Incremental builds and size-focused builds are worth testing against real workloads.

## Concurrency and execution

Threads, structured tasks, asynchronous work, message passing, channels and atomics are planned rather than specified. We need clear cancellation and lifetime rules, and tests for shared-state correctness. Sandboxed execution and WebAssembly are later targets. Unsafe or foreign operations require an explicit boundary.

## Platforms and libraries

Initial native targets will be decided during bootstrapping; ARM64 and x86-64 are priorities. Android, Linux, Windows, macOS, iOS, embedded devices and the web need separate ABI and runtime work. A C-compatible interface and JNI bridge are possible integration points, not language implementation dependencies.

The standard library should remain small. Later modules may cover I/O, files, networking, time, math, collections, crypto bindings and concurrency. Browser libraries (URL parsing, filtering, cookies, storage and DOM access) can be built independently of the core language.

## Tooling

The proposed commands are `diloc` for the compiler and `dilo` for project tools. A formatter, test runner, benchmark tool, language server, debugger and package manager can grow alongside the compiler.

Package versions should be pinned in a lockfile. Offline builds, dependency integrity, permission reports, signed packages and reproducible builds need their own tests. We do not plan to include default usage telemetry.

There are no supported tools or packages to install yet.
