<p align="center">
  <img src="assets/diloscript.png" width="510" alt="Diloscript armadillo and wordmark">
</p>

<h1 align="center">Diloscript by Dilobra</h1>

<p align="center">
  A proposed systems language for software that handles private data on a tight memory budget.
</p>

<p align="center">
  <a href="docs/features.md">Feature plan</a> ·
  <a href="grammar/diloscript.ebnf">Grammar</a> ·
  <a href="examples">Examples</a> ·
  <a href="docs/roadmap.md">Roadmap</a> ·
  <a href="CONTRIBUTING.md">Contribute</a> ·
  <a href="LICENSE">MIT License</a>
</p>

**Status — language design.** This repository contains the proposal, a small grammar and sample programs. There is no compiler or runtime to install yet. The syntax is open for discussion. Performance and safety are goals we plan to test.

## Why build another language?

Imagine installing a browser extension that removes tracking parameters from links. It needs to read a URL and return a cleaned version. Why should it be able to send your browsing history to a server? How much memory should it be allowed to use on a phone?

Diloscript starts with three questions a reviewer should be able to answer from the code.

- **What can this component access?** Each package declares the permissions it needs. The host decides which ones to grant.
- **Where can the data go?** Types distinguish ordinary values from secrets and data meant to stay on the device.
- **What can it cost?** A host can set a memory budget and define what happens when a task runs out.

Our first target is a small component in [Dilobra Browser](https://github.com/junaidman/dilobra). We want the same ideas to work for command-line tools, servers, embedded devices and other applications.

## A first look

This proposed browser callback accepts a borrowed request. The host supplies the filter decision. The module asks for no device or network access.

```text
module filter;

permit {}

fn on_request(request: &Request) -> Action {
    if request.is_tracker {
        return Action.Block;
    }
    return Action.Allow;
}
```

[Read the example](examples/filter.dilo) · [See the language rules](docs/language.md)

The callback shows how to apply a decision. A separate filter engine would identify trackers. A host running untrusted code would need to enforce the boundary, even if a module declared no permissions.

## What we want to build

| Area | Proposed features |
| --- | --- |
| Language | Static types, local inference, pattern matching, generics, traits and explicit errors |
| Memory | Ownership, checked borrows, deterministic cleanup, arenas and no mandatory garbage collector |
| Privacy | `Secret<T>`, local-only data, redacted diagnostics and checks on data leaving a module |
| Permissions | Per-package access declarations, a dependency permission report and host-enforced grants |
| Execution | Native builds, WebAssembly, resource limits, async tasks and cancellation |
| Browser | Request filtering, cookies, storage, DOM access and sandboxed extensions |
| Toolchain | A compiler written in Rust, an LLVM backend, `dilo` CLI, formatter, tests and editor support |
| Integration | Android through JNI, a C ABI, bindings for other languages and cross-compilation |

See the [complete feature plan](docs/features.md) for types, libraries, tools, platform targets and open questions.

## How we'll know it works

The first experiment will compare a small request filter with equivalent Rust and Kotlin implementations. We'll publish peak memory, allocations and latency on the same Android device, using the same input. A failed permission check or a missed memory limit matters as much as speed. The [roadmap](docs/roadmap.md) defines what each milestone must demonstrate.

## Why we need help

A good privacy rule should catch mistakes without making ordinary code painful. We need people who can find counterexamples, explain confusing syntax and help measure the cost on real devices. You can start by reading one of the [examples](examples) and telling us what you expect it to do.

[Join a design discussion](https://github.com/junaidman/Diloscript/discussions) · [Report a problem in the proposal](https://github.com/junaidman/Diloscript/issues) · [Contribution guide](CONTRIBUTING.md)

## Free to use

Diloscript is a [Dilobra](https://dilobra.mohammadjunaid.site/) project released under the [MIT License](LICENSE). Anyone can use, modify and distribute the project, including commercially, without buying a license. Keep the copyright and permission notice with copies or substantial portions.
