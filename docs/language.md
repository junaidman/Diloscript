# Reading the draft language

[Project overview](../README.md) · [Grammar](../grammar/diloscript.ebnf) · [Feature plan](features.md)

The [starter grammar](../grammar/diloscript.ebnf) covers four examples. It describes which tokens can appear together. Type checking, permissions and runtime behaviour are separate design work. The extension is `.dilo`.

## Reading a file

1. Name the module. Dots separate path components.
2. Import libraries. Importing a name gives the module no extra privileges.
3. Declare a single `permit` block. An empty block asks for no host services.
4. Define functions with `fn`, typed parameters, an explicit return type and braces. End simple statements with a semicolon.

## Tokens

Source files use UTF-8. The starter grammar recognises the following lexical tokens.

| Token | Rule |
| --- | --- |
| `Identifier` | ASCII letter or underscore followed by zero or more ASCII letters, digits or underscores. Case matters. Reserved words are excluded. |
| `Integer` | One or more decimal digits, without a sign or separators. |
| `StringLiteral` | Text between double quotes on one line. No escapes or embedded double quotes in this first subset. |

The reserved words are `module`, `import`, `permit`, `fn`, `let`, `mut`, `if`, `else`, `return`, `true` and `false`. Whitespace outside strings separates tokens. A double slash outside a string starts a comment through the end of the line. Read `->` as one token. A nested generic closes one `>` at a time.

In the grammar, commas join elements, square brackets enclose an optional part, braces repeat zero or more times and a vertical bar separates alternatives. Quoted punctuation is literal.

## Proposed meaning

- `let` binds a value once. `mut` marks a mutable binding. Assignment syntax is future work.
- `&T` borrows an existing value for reading. `&mut T` requests an exclusive borrow. A borrow must end before its owner is destroyed.
- Parameter and return types are explicit. A local binding may omit a type when it can be inferred.
- `if` takes a Boolean condition. A function with a non-`void` return type must return a value on every reachable path.
- For these examples, the host provides a `Request` with a Boolean field named `is_tracker` and an `Action` enum with `Allow` and `Block` variants.
- An imported function can require a grant. The compiler would check declared needs, and the host would check actual access. The proposed `net.send` demonstration uses a fixed URL so a missing grant is apparent before execution.
- `Secret<T>` is a type with no ordinary display operation. Borrowing a secret does not remove that restriction.

## Example expectations

All four files are syntactically valid. The last two illustrate errors that a future checker should report.

| File | Intended result |
| --- | --- |
| [hello.dilo](../examples/hello.dilo) | Print `Diloscript` and return zero when the host grants console output. |
| [filter.dilo](../examples/filter.dilo) | Return `Block` for a marked request and `Allow` otherwise. No network or storage calls. |
| [reject-secret.dilo](../examples/reject-secret.dilo) | Reject the attempt to print a borrowed secret even though console output is permitted. |
| [reject-network.dilo](../examples/reject-network.dilo) | Reject the send operation because the module requested no network access. |

## Where the grammar ends

The broader design includes ownership transfer, assignment, integer operations, loops, structs, enums, traits, generics on functions, pattern matching, attributes, async functions and error propagation. These need separate grammar changes and examples. The subset already allows generic type references such as `Secret<String>`. It does not declare those types.
