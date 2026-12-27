# Language notes

[Grammar](../grammar/diloscript.ebnf) · [Compiler notes](bootstrap.md)

This document describes draft 0.1. The grammar is not a compiler. It defines the shape of source code; the rules for accepting and executing programs still need implementation.

## Units and access

A file begins with `unit` followed by its name. It may declare external operations with `access`. A file with no access declarations requests none.

```text
unit hello;
access stdout.write;

entry main returns i32
    stdout.write("Hello, world!\n");
    give 0;
end
```

There is at most one entry point in a unit. Library units contain routines instead. The entry point in the first executable subset takes no arguments and returns an `i32` status code.

An access declaration is a request, not a grant from the operating system or host. A future checker will reject undeclared operations; the host must enforce the actual boundary.

## Values and routines

```text
routine square(n of i64) returns i64
    bind result of i64 = n * n;
    give result;
end

entry main returns i32
    vary counter of i64 = 10;
    counter = square(counter);
    give 0;
end
```

`bind` introduces an immutable binding and `vary` introduces a mutable one. Both declare a type with `of`. Assignment changes an existing mutable binding. Routine signatures specify a result after `returns`; `give` returns from the routine. A void routine may use `give;` or reach the end of its body.

A conditional uses `when ... then`, optionally followed by `otherwise`, and ends with `end`. A loop uses `while ... do ... end` without `break` or `continue`. Conditions must be Boolean. Non-void routines must return a value on every reachable path; a `while` loop alone does not guarantee that a non-void routine returns.

The initial types are signed and unsigned fixed-width integers, `bool`, `text` and `void`. Decimal integer literals take their type from context; a checker must reject out-of-range values. Arithmetic has the precedence shown in the grammar. Overflow, division by zero and narrowing conversions need explicit rules before native code generation. General-purpose inference, borrowing syntax, collections and generic declarations are not part of the initial subset.

## Lexical rules

Files use UTF-8. Identifiers start with an ASCII letter or underscore and continue with ASCII letters, digits or underscores. Names are case-sensitive. Reserved words cannot be identifiers.

Integer tokens contain one or more decimal digits. A minus sign is a separate unary operator. Strings use double quotes, cannot span a physical line, and support `\\`, `\"`, `\n`, `\r` and `\t` escapes. A double slash outside a string starts a comment through the end of a line. Whitespace outside strings separates tokens but indentation has no grammatical meaning. Read two-character operators before their single-character prefixes.

Reserved words: `unit`, `access`, `routine`, `entry`, `of`, `returns`, `bind`, `vary`, `give`, `when`, `then`, `otherwise`, `while`, `do`, `end`, `not`, `true`, `false`.

## Examples

| File | Expected behaviour once implemented |
| --- | --- |
| [hello.dilo](../examples/hello.dilo) | Print Hello, world! and exit with status zero. |
| [square.dilo](../examples/square.dilo) | Compute 100 using a routine and mutable binding; exit with zero. |
| [filter.dilo](../examples/filter.dilo) | Return true when a supplied flag says to block a request. |
| [reject-network.dilo](../examples/reject-network.dilo) | Reject an undeclared network operation. |
| [reject-secret.dilo](../examples/reject-secret.dilo) | Reject an attempt to print a secret value. |

The last two are future semantic tests, not programs that can be run today. External network operations and secret types remain library and checker design work, even though their calls and type references have grammar.
