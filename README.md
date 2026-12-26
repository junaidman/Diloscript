<p align="center">
  <img src="assets/diloscript.png" width="510" alt="Diloscript">
</p>

<h1 align="center">Diloscript by Dilobra</h1>

Diloscript is an experimental, statically typed programming language. We're working on the language specification and an independent native compiler. The long-term goal is to build the compiler in Diloscript itself.

There is no compiler to download yet. The examples below are part of the draft specification.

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

We plan to start with a small bootstrap seed, then use it to compile successive versions of a compiler written in Diloscript. The native backend will emit machine code directly. The intent is to avoid permanent reliance on another language's compiler or LLVM. The bootstrapping process, target ABI and executable format still need to be specified.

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

Diloscript is maintained under [Dilobra](https://github.com/junaidman/dilobra) and distributed under the [MIT License](LICENSE).
