# Contributing to Diloscript

Diloscript is a [Dilobra](https://github.com/junaidman/dilobra) project. Anyone can participate. You can help now without installing a compiler.

## Pick a first contribution

- **Readers** — try to predict the outcome of [each sample](examples) before reading its [expected behaviour](docs/language.md). Tell us which line was confusing and why.
- **Language designers** — suggest a small change to the [grammar](grammar/diloscript.ebnf). Include the shortest example it accepts and one it rejects.
- **Browser developers** — describe the smallest interface a URL filter needs. Identify one permission the host could keep private.
- **Systems developers** — review the [benchmark plan](docs/roadmap.md). Explain how to separate allocator costs from JNI overhead on a low-memory phone.
- **Privacy reviewers** — propose a rule for how a derived value should inherit a privacy label. Use invented example data.

## Suggest a change

Use [Discussions](https://github.com/junaidman/Diloscript/discussions) for design choices and [Issues](https://github.com/junaidman/Diloscript/issues) for a specific inconsistency or missing case. Search existing threads first. Explain the problem, proposed behaviour, trade-offs and how someone could check it.

For a pull request, fork the repository, make a focused branch and link the relevant discussion. Include an example and update the matching documentation. If you change the grammar, check the existing samples and include at least one malformed input. State what you tested and what remains open. Never include real credentials or browsing history.

We review submissions for clarity, compatibility and the impact on privacy, memory and complexity. Accepted changes are merged into the main branch. A proposal can change before implementation.

Contributions are offered under the project's [MIT License](LICENSE). Please submit only material you have permission to share.
