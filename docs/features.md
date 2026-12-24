# Diloscript feature plan

[Overview](../README.md) · [Starter grammar](language.md) · [Milestones](roadmap.md)

All features on this page are proposals. The first priority is a small, testable systems language suitable for Android devices with limited RAM. The longer-term goal is a general-purpose language for native applications, services and WebAssembly components.

## 1. Core language

Use static, strong typing with explicit function signatures, local type inference and immutable bindings by default. Require explicit conversions when information could be lost. Keep control flow visible through braces, semicolons and explicit returns.

The design includes functions, closures, constants evaluated at compile time, structs, enums, generics, traits, pattern matching, loops, modules, namespaces and visibility controls. Visibility and data sensitivity are distinct. A field hidden inside a module can still contain sensitive information.

## 2. Values and errors

| Family | Proposed types |
| --- | --- |
| Numbers | `i8`, `i16`, `i32`, `i64`, `i128`, their unsigned counterparts, `usize`, `f32` and `f64` |
| Text and scalars | `bool`, `char`, owned `String`, borrowed `&str` and `void` for functions with no result |
| Collections | Fixed-size `Array<T, N>`, growable `List<T>`, `Map<K, V>` and borrowed slices |
| Absence and failure | `Option<T>` for missing values and `Result<T, E>` for recoverable errors |
| Sensitive values | `Secret<T>` for values that require explicit handling |

Support custom errors, pattern matching, propagation with `?`, and diagnostics for ignored results. Design allocation failure as a recoverable condition in budgeted components. Stack traces and diagnostic messages should identify the failing operation without dumping private values.

## 3. Memory and ownership

An owned value has a responsible owner. Moving ownership invalidates the earlier binding. Multiple read-only borrows or one exclusive mutable borrow may exist at a time. Check lifetimes before execution and release resources deterministically when their owners leave scope.

Plan for stack storage where appropriate, explicit heap choices, zero-copy slices, memory pools, arenas, custom allocators and opt-in reference counting. The core should require no tracing garbage collector. Make expensive copies visible in source. Measure leaks and peak memory separately, since ownership alone cannot prevent every leak.

## 4. Data privacy

A browser history entry may stay on a phone while an extension uses the current page. We want that distinction to survive a function call or a handoff to a dependency.

- Give `Secret<T>` no ordinary printing, formatting or serialisation path. Provide explicit redacted representations.
- Track data marked `@local_only` into derived values. Reject direct export to known network sinks. Specify how approved transformations can release data.
- Redact secrets in logs, debug displays, crash reports and stack traces. Explore clearing owned sensitive buffers on release, including the limits of temporary copies.
- Restrict device identifiers and flag potentially sensitive data paths in privacy reports.

The first analysis would cover explicit flows through typed operations. Branches, timing, native code, foreign calls and arbitrary sinks require a separate threat model. A type label by itself cannot guarantee confidentiality.

## 5. Permissions and package review

A component asks for a set of capabilities. Its usable access is limited by the package declaration, the caller's delegated rights and the host's policy. Dependencies should receive only what a caller passes to them. Installing a package should never silently expand access.

| Resource | Proposed permissions |
| --- | --- |
| Network | `network("api.example.com")` with host policy for destinations, redirects, ports and protocols |
| Files | `storage.read` and `storage.write` scoped to approved locations |
| Device | `camera`, `microphone`, `location`, `bluetooth`, `device.info` |
| Interaction | `clipboard`, `notifications`, `console.write` |
| System | `process` and `environment` |

The CLI should show direct and transitive permission requests and flag new access during an update. A date-formatting dependency requesting network access is worth reviewing. This is a request for review, not evidence of malicious behaviour.

## 6. Resource budgets

A host should be able to give a browser extension a smaller budget than the browser itself. Proposed limits cover live allocation bytes, CPU time, elapsed time, network transfer, persistent storage, concurrent tasks and background work.

| Limit | Candidate measurement | Proposed response |
| --- | --- | --- |
| Memory | Bytes charged to a component allocator | Reject the next over-budget allocation with an error |
| CPU and elapsed time | Execution fuel or measured time plus host deadlines | Cancel work and return control to the host |
| Network and storage | Bytes crossing a host API | Reject operations that exceed the remaining quota |
| Parallelism | Live tasks charged to a parent scope | Delay or refuse additional work |

Explore `@memory_limit` and `@budget` annotations. The host sets the upper bound. A child task cannot reset its parent's budget. Allocator accounting excludes some memory, including native stacks and shared mappings. Record whole-process memory separately.

## 7. Safe execution

Plan for checked bounds, checked integer arithmetic, explicit conversions, null safety and compiler warnings for unsafe operations. Require explicit `unsafe` blocks for reviewed low-level operations and support a project policy that forbids them.

For untrusted extensions, start with a WebAssembly host with a narrow import surface. Native modules that can perform unrestricted system calls need OS isolation or a trusted boundary. Foreign libraries must document what they can access. The core design should support established cryptographic libraries, secure random APIs, dependency integrity checks, signed packages, reproducible builds and advisory reports.

## 8. Concurrency

Support native threads, lightweight tasks, async functions, `await`, channels, atomics, thread pools and parallel iterators. Use ownership and thread-safety constraints to prevent data races in safe code. Define cancellation, task cleanup and error propagation through structured concurrency. Child tasks inherit the parent's limits. Deadlock prevention remains a separate problem.

## 9. Compiler and build profiles

The proposed compiler, `diloc`, would be written in Rust with LLVM as the initial native backend. Start with ahead-of-time compilation. Explore function inlining, dead-code elimination, link-time optimisation, constant folding, compile-time evaluation, SIMD, CPU-specific tuning and profile-guided optimisation.

Plan for parallel and incremental builds, static and dynamic linking, size-focused binaries and a minimal runtime-free subset. Evaluate abstractions against equivalent hand-written implementations. Low RAM use and competitive native speed need measurements.

Potential profiles are `--debug`, `--release`, `--size`, `--speed` and `--low-memory`. Publish the trade-offs for each before making any the default.

## 10. Browser integration

Start with a request decision callback in [Dilobra](https://github.com/junaidman/dilobra). Use a narrow JNI interface to pass only the fields required for a decision. Measure the overhead of crossing that interface.

Later libraries may cover URL processing, cookie policies, ad and tracker filtering, HTTP, WebSockets, local storage, HTML and CSS parsing, DOM access, JavaScript integration, image processing, tab resource limits and sandboxed extension APIs. Each sensitive host operation needs a permission model. The browser can adopt one component at a time.

## 11. Platforms and interoperability

| Destination | Proposed route |
| --- | --- |
| Android | ARM64 first, native libraries and Kotlin or Java integration through JNI |
| Linux, Windows, macOS and servers | Native executables and shared libraries on x86-64 and ARM64 |
| iOS | Native libraries with Swift bindings through a C interface |
| Web | WebAssembly modules and JavaScript bindings |
| Embedded and single-board devices | Minimal runtime, with ARM32, ARM64 and RISC-V targets as ports mature |

A stable C ABI is the proposed bridge for C, C++ wrappers, Rust, Swift and Python extension bindings. Every boundary needs clear lifetime, allocation and error conventions. Cross-compilation and platform libraries must be validated independently.

## 12. Libraries and package management

Keep the core small. Proposed standard modules include `std.io`, `std.fs`, `std.net`, `std.http`, `std.json`, `std.time`, `std.math`, `std.crypto`, `std.memory`, `std.thread`, `std.async`, `std.collections`, `std.security` and `std.privacy`. Higher-level modules should be optional.

The package manager would use `Dilo.toml` for project settings, `Dilo.lock` for pinned dependency versions and integrity metadata, and `src/main.dilo` as a conventional entry point. Support workspaces, offline builds with cached dependencies, private registries, package signing, dependency resolution, version management and permission diffs. No built-in usage telemetry by default.

## 13. Developer tools

These command names are design sketches. No CLI package is published by this project.

| Workflow | Proposed `dilo` commands |
| --- | --- |
| Start and manage projects | `new`, `init`, `add`, `remove`, `update`, `clean` |
| Compile and inspect | `check`, `build`, `run`, `format`, `docs` |
| Verify and release | `test`, `benchmark`, `audit`, `publish` |

Plan a language server, a VS Code extension, highlighting, completion, debugging, CPU and heap profiling, a test runner, benchmarks, documentation generation, an interactive playground and a REPL. A dependency graph, permission inspector and privacy report should explain which package introduced a capability and why. Diagnostics should point to the relevant line and suggest a concrete correction.
