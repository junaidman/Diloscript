# Roadmap

[Language](language.md) · [Bootstrap](bootstrap.md) · [Features](features.md)

These milestones describe work, not release dates.

| Milestone | Work | Check before moving on |
| --- | --- | --- |
| Design | Core grammar, type rules, bootstrap architecture | Examples and rejected cases documented; first target selected. |
| 0.1 | Minimal seed and native compilation subset | Produce a binary that prints text and exits correctly; reject malformed input. |
| 0.2 | First compiler in Diloscript | Compile routines, bindings, arithmetic and conditionals; test both conditional paths. |
| 0.3 | Self-hosting | Compile the compiler's own source with the previous stage and run its test suite; verify reproducibility where applicable. |
| 0.4 | Memory model | Check valid and invalid ownership, sharing and lifetime cases; measure memory use. |
| 0.5 | Types, library and build tooling | Add data types, errors, collections and offline project builds. |
| 0.6 | Access and private data | Reject undeclared operations and secret exposure; demonstrate host enforcement. |
| 0.7 | Concurrency and resource limits | Test cancellation, cleanup and shared budgets. |
| 0.8 | Additional targets | Validate native backends, ABI, WebAssembly and Android integration. |
| 0.9 | Integration and benchmarks | Publish reproducible performance and safety results. |
| 1.0 | Stable specification | Publish conformance tests, supported targets, compatibility and security notes. |

## Measurements

Compare equivalent programs only after their outputs agree. Record the target, build options, input, warm-up, iteration count, cold start, latency, throughput, allocations, peak memory and binary size. For Android integration, measure foreign interface overhead separately. Use synthetic data; do not use personal browsing history.

If memory or speed targets are missed, publish the result and investigate it instead of changing the benchmark.

## Open decisions

- First host, target instruction set, ABI and bootstrap seed format.
- Integer overflow and conversion behaviour.
- Ownership, borrowing and lifetime notation.
- How access requests are passed to dependencies and enforced by a host.
- When a protected value may be declassified.

We will settle these as the corresponding implementation approaches.
