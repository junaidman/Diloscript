# Roadmap and acceptance tests

[Feature plan](features.md) · [How to contribute](../CONTRIBUTING.md)

The project is in design. The version numbers below describe proposed milestones. They are not release dates or available downloads.

| Target | Work | Evidence needed |
| --- | --- | --- |
| 0.1 | Lexer, parser, functions, variables and basic types | Parse the examples, reject malformed inputs and report line and column numbers. |
| 0.2 | Native compilation and control flow | Compile a small program and exercise both branches of a conditional on a documented target. |
| 0.3 | Ownership, borrows and resource cleanup | Accept valid borrows, reject stale ones and measure allocations through a counting allocator. |
| 0.4 | Structs, enums, traits and generics | Express the request and action types in Diloscript and reject a missing match case. |
| 0.5 | Core library, package manager and testing | Resolve a locked project and rebuild it offline from a clean checkout and cached dependencies. |
| 0.6 | Secrets, local data and permissions | Reject both negative examples and demonstrate that an ungranted host operation is denied at runtime. |
| 0.7 | Async tasks and resource accounting | Show cancellation, cleanup and a shared budget that holds when work is split between tasks. |
| 0.8 | WebAssembly and Android integration | Exercise a test callback across a host boundary and document failure behaviour. |
| 0.9 | Dilobra integration trial | Publish the benchmark below and the results of an independent design review. |
| 1.0 | Stable language specification and supported toolchain | Publish a conformance suite, supported targets, compatibility policy, security model and upgrade guide. |

## First benchmark

Use a fixed set of synthetic requests with no personal browsing history. Implement the same decision in Diloscript, Rust and Kotlin. Start with a precomputed tracker flag to isolate call overhead. Run a second experiment with identical filtering rules in each version to measure actual work.

1. Check every output against the same expected allow and block decisions before timing anything.
2. Record device, OS, compiler versions, build flags, input size, warm-up and iteration counts.
3. Report cold start, median and 95th-percentile latency, throughput, allocation counts, peak process memory and binary size.
4. Measure the host bridge separately. Repeat with an exhausted memory budget and record whether the browser remains responsive.
5. Publish raw measurements, test code and regressions. Treat any difference in correctness as a failed comparison.

## Decisions still open

- Should a denied grant prevent loading a module or fail only the affected operation?
- Which transformations, if any, can remove a local-only classification?
- How should a host account for buffers borrowed across a native call?
- Which implementation belongs in the first milestone after the parser, a small interpreter for conformance tests or direct code generation?
