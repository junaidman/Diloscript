# Contributing

Diloscript is still being designed. You don't need a compiler to review the [grammar](grammar/diloscript.ebnf) or the [bootstrap plan](docs/bootstrap.md).

Use [Discussions](https://github.com/junaidman/Diloscript/discussions) for language design, and [Issues](https://github.com/junaidman/Diloscript/issues) for concrete problems. Search existing threads first. Show a short example of the problem and the behaviour you would prefer.

For a pull request, work on a focused branch. If you change the grammar, update the corresponding example and include an input that should be rejected. For compiler changes, include a regression test and state the target and build command you tested. Keep measured results separate from proposed features.

Before submitting compiler changes, run the [native regression suite](tests/README.md) on Linux x86-64:

```sh
sh tests/check-all.sh
```

Do not include credentials, real browsing history or code you do not have permission to share. Contributions submitted for inclusion in Diloscript are licensed under the [Apache License, Version 2.0](LICENSE), unless explicitly stated otherwise. Preserve applicable copyright and attribution notices.
