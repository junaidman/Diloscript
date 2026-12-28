# Diloscript syntax trees (DLA1)

`ast` builds one untyped tree for a complete [program](../grammar/diloscript.ebnf).
The lexer, parser, builder and verifier run as Linux x86-64 executables
compiled by `dilocc0`. The standalone `parser` still takes DLT1 on stdin
and writes nothing on success.

## Build and run

From the repository root, leave `RUNNER` unset for native Linux x86-64.
On an ARM64 host with QEMU user mode, first run `export RUNNER=qemu-x86_64`.

```sh
set -eu
run_bin() {
    if [ -n "${RUNNER:-}" ]; then "$RUNNER" "$@"; else "$@"; fi
}
tmp=$(mktemp -d)
d=bootstrap/experiments/x86_64-linux
cp "$d/hex0.elf" "$tmp/hex0"
chmod +x "$tmp/hex0"
build() {
    run_bin "$tmp/$1" < "$2" > "$tmp/$3"
    chmod +x "$tmp/$3"
}
build hex0 "$d/hex0c.hex" hex0c
build hex0c "$d/hex1.hexsrc" hex1
build hex1 "$d/hex2.hexsrc" hex2
build hex2 "$d/hex3.hexsrc" hex3
build hex3 "$d/hex4.hexsrc" hex4
build hex4 bootstrap/dilocc0/dilocc0.hex4src dilocc0
build dilocc0 compiler/lexer.dilo lexer
build dilocc0 compiler/parser.dilo parser
sh compiler/ast-source.sh > "$tmp/ast.dilo"
build dilocc0 "$tmp/ast.dilo" ast

run_bin "$tmp/ast" < examples/square.dilo > "$tmp/square.dla"
run_bin "$tmp/lexer" < examples/square.dilo > "$tmp/square.dlt"
run_bin "$tmp/parser" < "$tmp/square.dlt"
cat "$tmp/square.dlt" examples/square.dilo | run_bin "$tmp/ast" > "$tmp/paired.dla"
cmp "$tmp/square.dla" "$tmp/paired.dla"
run_bin "$tmp/ast" < "$tmp/square.dla"
run_bin "$tmp/ast" < "$tmp/ast.dilo" > "$tmp/self.dla"
run_bin "$tmp/ast" < "$tmp/self.dla"
sh compiler/test-ast.sh
```

Stage0 accepts one unit and has no import mechanism. `ast-source.sh`
uses `sed` to insert the existing lexer and parser routines before the
entry in `ast.dilo`. Keep top-level `routine` and `entry` declarations
at column one. Only the combined unit goes to `dilocc0`. The script
does no parsing of user programs or AST construction.

## Input and validation

The first four bytes select the input mode. Neither binary magic can
start a valid source program.

- **Source** runs `lex_source` and the shared grammar, then writes DLA1.
- **DLT1 followed immediately by source** checks the DLT1 header, record
  extents, positions, widths, literal values and pool. The source length
  must equal the EOF byte offset. Re-lexing the source must reproduce
  every DLT1 byte. Success writes the same tree as source mode.
- **DLA1** verifies a saved tree. Success exits 0 with empty stdout.
  The verifier checks section lengths, validates the token/source pair,
  rebuilds the tree and checks both node tables for bounds, arity,
  subtree partitioning and ordered spans. It then requires identical
  records, catching even a legal-shaped tree with the wrong operator,
  name role or grouping.

The source is authoritative. DLT1 lacks identifier spelling and trivia.
Replacing an identifier with a different non-keyword of the same byte
length can leave DLT1 unchanged. The two sources still produce distinct
DLA1 files. Verification proves internal consistency, not provenance.

Lexical and grammatical errors give a line and byte column on stderr.
Malformed binary input and limit violations report the failing section.
These errors exit 2 before any output. The runtime exits 6 for input
over 1 MiB and 1 for I/O or allocation system call errors. A failed
write can leave partial output.

## Wire layout

All integers are unsigned 32-bit little-endian. No padding or trailing
bytes are allowed.

| Offset | Contents |
| --- | --- |
| 0 | Four ASCII bytes `DLA1` |
| 4 | Version 1 |
| 8 | Node count N, including the root |
| 12 | Original source size S in bytes |
| 16 | N records, 16 bytes each, in postorder |
| 16 + 16N | Exact [DLT1](README.md#token-stream-format-dlt1) stream, including its own header, EOF and decoded string pool |
| 16 + 16N + D | S verbatim source bytes, including comments and line endings |

D is `16 + 32 * token_count + str_pool_len`. Check lengths in widened
arithmetic before slicing. The root is record N−1. Each record contains
the following four words.

| Offset | Field | Meaning |
| --- | --- | --- |
| 0 | kind | Node kind from the table below |
| 4 | first | First DLT1 token index, zero based |
| 8 | past | Exclusive end token index, at most the EOF index |
| 12 | base | First node index of this subtree, including descendants |

For a nonempty span, use token `first` for the byte offset, line and
column. The exclusive end byte is `src_off + src_len` of token `past-1`.
Subtract the start offset for the length. This includes internal trivia
and delimiters. Only empty blocks have `first == past`. Their zero-byte
span starts at the following `otherwise` or `end`. A block excludes its
delimiters. The enclosing declaration, loop or branch includes them.
The program spans `unit` through the final `end`. Leading and trailing
trivia remain in the source section.

A subtree rooted at index i occupies exactly `[base, i]`. A leaf has
`base == i`. The following traversal finds the immediate children
without scanning grandchildren or following untrusted forward pointers.
Validate records in increasing index order so every child has already
been checked.

```text
require base[i] <= i
cursor = i
while cursor > base[i]
    child = cursor - 1
    visit child                 // right to left
    cursor = base[child]
require cursor == base[i]
```

Reverse the resulting child list for source order. Siblings never
overlap. All child spans lie inside the parent span. The only program
record is the last one and its base is zero.

## Node kinds

Children below are listed in source order. A star indicates repetition
and a question mark indicates an optional child.

| Kind | Name | Children or payload |
| --- | --- | --- |
| 1 | Program | Unit, Access*, Routine*, Entry? with at least one Routine or Entry |
| 2 | Unit | Path |
| 3 | Access | Path, Text? |
| 4 | Routine | Name, Parameter*, result Type, Block |
| 5 | Entry | Name, result Type, Block |
| 6 | Parameter | Name, Type |
| 7 | Type | Path, type argument Type* |
| 8 | Path | Identifier tokens at first, first+2, … separated by dots |
| 9 | Name | Single identifier token |
| 10 | Block | Statement* in a distinct lexical scope |
| 11, 12 | Bind, Vary | Name, Type, initializer expression |
| 13 | Assign | Name, value expression |
| 14 | Give | Expression? |
| 15 | When | Condition, then Block, otherwise Block? |
| 16 | While | Condition, Block |
| 17 | Call statement | Call, with the semicolon in the statement span |
| 18 | Call | Path, argument expression* |
| 19 | Group | Parenthesized expression |
| 20 | Integer | DLT1 unsigned magnitude, including 2^63 |
| 21 | Text | DLT1 decoded pool offset and byte count |
| 22, 23 | True, False | Boolean literal |
| 24, 25 | Negate, Not | Operand |
| 43–53 | Binary | Left and right operands. Kind is 32 plus DLT1 operator kind |

Binary kinds in order are `== != < <= > >= + - * / %`. The operator
token is at the left child's `past`. A unary operator is at `first`.
Built-ins such as `stdin.read_all`, `stdout.write`, `text.slice` and
`bytes.patch_u32_le` use ordinary qualified calls. Read each identifier
from its own source slice, so comments between path segments are harmless.

For `unit u; entry m returns T give 1+2*3; end`, the expression records
are as follows. Addition at node 9 has children 5 and 8. Node 8 covers
both factors before its result becomes the right operand.

| Index | Kind | First | Past | Base |
| --- | --- | --- | --- | --- |
| 5 | 20 | 8 | 9 | 5 |
| 6 | 20 | 10 | 11 | 6 |
| 7 | 20 | 12 | 13 | 7 |
| 8 | 51 | 10 | 13 | 6 |
| 9 | 49 | 8 | 13 | 5 |

## Bounds and next stage

- Source and decoded pool each have a 65,536-byte limit. DLT1 has at
  most 16,384 records including EOF. DLA1 fits in at most 917,536 bytes.
- A 16-byte node slot per token is sufficient. Leaves use their first
  token. Type nodes use the preceding `of`, `returns`, `<` or comma.
  Parameters use the opening parenthesis or a separating comma. Blocks
  use their closing keyword. Calls and groups use `(`, call statements
  use `;`, and assignment uses `=`. Other operators and declarations
  use their own operator or keyword. The program uses EOF. The builder
  checks remaining capacity before each append.
- Expression, type and block recursion each retain the parser's limit
  of 48 depth increments. Entering a call expression and descending
  into an argument use one increment each. A flat left-associative
  chain uses iterative reductions. Consumers should use a stack or
  postorder traversal for long trees.
- Routines are top level. Blocks and calls can nest. The existing
  single-file and string encoding limits still apply.

The next stage should collect routine signatures, build scopes from
blocks, resolve names from source slices and check types, mutability,
return paths and declared capabilities. Keep those results in tables
keyed by node index. The current tree contains no symbol IDs, inferred
types or machine code.
