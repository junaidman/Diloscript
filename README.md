<p align="center">
  <img src="assets/diloscript.png" width="510" alt="Diloscript">
</p>

<h1 align="center">Diloscript by NURATIX</h1>

Diloscript is an experimental, statically typed programming language. We're working on the language specification and an independent native compiler. The long-term goal is to build the compiler in Diloscript itself.

A native stage0 compiler now builds a subset of the language on Linux x86-64. There is no packaged release yet.

## Hello, world

```text
unit hello;
access stdout.write;

entry main returns i32
    stdout.write("Hello, world!\n");
    give 0;
end
```

A source file has a `.dilo` extension. A unit declares the external operations it needs. Bindings can be immutable (`bind`) or mutable (`vary`), and routines have explicit parameter and result types.

## The compiler

The bootstrap starts with a small x86-64 machine-code seed and builds successive assemblers, then `dilocc0`, which emits Linux ELF executables directly. The lexer, syntax parser and [AST builder](compiler/AST.md) are written in Diloscript and built by `dilocc0`. The builder preserves the source, tokens and untyped tree in a single DLA1 file. Semantic analysis and code generation in Diloscript remain before the compiler can build itself. See [the bootstrap notes](docs/bootstrap.md) for the build chain and [compiler frontend](compiler/README.md) for tests.

Memory management, the type system and access control are being designed alongside the compiler. We want to measure the cost of these choices rather than make performance claims before there are working binaries.

## Documentation

- [Language notes](docs/language.md)
- [Grammar](grammar/diloscript.ebnf)
- [Compiler and bootstrap](docs/bootstrap.md)
- [Feature notes](docs/features.md)
- [Roadmap](docs/roadmap.md)
- [Examples](examples)

## Contributing

If a rule looks inconsistent or a feature has a better design, open an [issue](https://github.com/junaidman/Diloscript/issues) or start a [discussion](https://github.com/junaidman/Diloscript/discussions). See [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

## License

Diloscript is free, open-source software distributed under the [Apache License, Version 2.0](LICENSE). You may use, modify and distribute it for personal, educational or commercial purposes without seeking prior permission or paying a licensing fee, subject to the license terms. The license includes an express patent grant. Preserve applicable copyright, license and [NOTICE](NOTICE) attribution when redistributing Diloscript, and identify modified files.

The license does not grant permission to use NURATIX trademarks or imply endorsement. Earlier versions released under the MIT License retain their original terms; the [previous MIT notice](licenses/MIT-previous.txt) is preserved.

---

<p align="center">
  <a href="https://www.nuratix.com/">
    <img src="assets/nuratix-logo.svg" width="140" alt="NURATIX">
  </a>
</p>
<p align="center"><strong>Diloscript by NURATIX</strong><br>A product of <a href="https://www.nuratix.com/">NURATIX</a>.</p>
