# Compiler frontend

`compiler/lexer.dilo` is the first Diloscript compiler component written
in Diloscript itself. It is compiled by `dilocc0` through the existing
native bootstrap chain (`hex0.elf` -> `hex0c` -> `hex1` -> `hex2` ->
`hex3` -> `hex4` -> `dilocc0` -> `lexer`) with no external compiler,
assembler, linker, or interpreter dependencies.

The lexer, syntax parser and [AST builder](AST.md) share Diloscript
routines. The AST builder accepts source directly or DLT1 with its
source appended. It can also verify saved DLA1 trees. Semantic analysis
and native code generation in Diloscript are still to come.

## Token stream format (`DLT1`)

On success, `lexer` writes a deterministic little-endian binary stream
to stdout after lexing finishes completely (on any error, nothing is
written to stdout):

Header (16 bytes):

- `+0` `4B`: magic `"DLT1"` (`44 4c 54 31`)
- `+4` `u32`: version (`1`)
- `+8` `u32`: `token_count` (includes trailing `TOK_EOF`)
- `+12` `u32`: `str_pool_len` (decoded string bytes following tokens)

Token record (32 bytes each, `token_count` records):

- `+0` `u32`: `kind`
  - `0` `EOF`, `1` `IDENT`, `2` `KW`, `3` `INT`, `4` `STR`
  - `5` `;`, `6` `.`, `7` `,`, `8` `(`, `9` `)`
  - `10` `=`, `11` `==`, `12` `!=`, `13` `<`, `14` `<=`, `15` `>`, `16` `>=`
  - `17` `+`, `18` `-`, `19` `*`, `20` `/`, `21` `%`
- `+4` `u32`: `line` (1-based)
- `+8` `u32`: `col` (1-based byte column)
- `+12` `u32`: `src_off` (0-based byte offset in input)
- `+16` `u32`: `src_len` (raw byte length in input; `0` for `EOF`)
- `+20` `u32`: `aux` (keyword ID `0..17` for `TOK_KW`, else `0`)
- `+24` `u32`: `val_lo` (low 32 bits of `u64` magnitude for `TOK_INT`; decoded pool offset for `TOK_STR`; else `0`)
- `+28` `u32`: `val_hi` (high 32 bits of `u64` magnitude for `TOK_INT`; decoded byte length for `TOK_STR`; else `0`)

Keyword IDs (`TOK_KW` `aux`): `0 unit`, `1 access`, `2 routine`,
`3 entry`, `4 of`, `5 returns`, `6 bind`, `7 vary`, `8 give`, `9 when`,
`10 then`, `11 otherwise`, `12 while`, `13 do`, `14 end`, `15 not`,
`16 true`, `17 false`.

String pool: `str_pool_len` raw decoded bytes. Escape sequences `\\`,
`\"`, `\n`, `\r`, and `\t` are decoded; multi-byte UTF-8 bytes
(`0x80`..`0xff`) pass through verbatim without normalization or
validation.

## Limits and exit codes

- Input limit: `65,536` bytes (`stdin.read_all(65536)`; over limit exits `6` with empty stdout).
- Identifier max length: `48` bytes (`[A-Za-z_][A-Za-z0-9_]*`, case-sensitive).
- Integer magnitude: decimal unsigned magnitude up to `9223372036854775808` (`2^63`), preserving both `INT64_MAX` and `INT64_MIN` magnitude in `(val_lo, val_hi)` without overflow. Trailing identifier characters (`12abc`) fail with `malformed integer literal`.
- Max tokens: `16,383` non-EOF tokens plus `TOK_EOF` (`524,288`-byte `bytes` buffer).
- Decoded string pool: `65,536` bytes.
- Single-line double-quoted strings reject raw bytes `< 0x20` (including LF, CR, TAB, NUL) and unknown escapes.
- Line endings: LF, CR, and CRLF advance `line` by 1 and reset `col` to 1.
- Exit codes: `0` success, `1` I/O or `mmap` error, `2` lex error (`line:col: error: <msg>` on stderr, zero bytes on stdout), `6` input exceeds 65,536 bytes.

## Reuse

`lex_source(src, toks, strpool) returns bool` does not write to stdout.
The AST builder calls it directly to fill the `toks` and `strpool`
buffers. The standalone parser reads DLT1 from stdin.

## Build and test

Run the following from the repository root on Linux x86-64. For a
complete build with an optional QEMU runner, see [Build and run](AST.md#build-and-run).

```sh
d=bootstrap/experiments/x86_64-linux
tmp=$(mktemp -d)
cp "$d/hex0.elf" "$tmp/hex0" && chmod +x "$tmp/hex0"
"$tmp/hex0" < "$d/hex0c.hex" > "$tmp/hex0c" && chmod +x "$tmp/hex0c"
"$tmp/hex0c" < "$d/hex1.hexsrc" > "$tmp/hex1" && chmod +x "$tmp/hex1"
"$tmp/hex1" < "$d/hex2.hexsrc" > "$tmp/hex2" && chmod +x "$tmp/hex2"
"$tmp/hex2" < "$d/hex3.hexsrc" > "$tmp/hex3" && chmod +x "$tmp/hex3"
"$tmp/hex3" < "$d/hex4.hexsrc" > "$tmp/hex4" && chmod +x "$tmp/hex4"
"$tmp/hex4" < bootstrap/dilocc0/dilocc0.hex4src > "$tmp/dilocc0" && chmod +x "$tmp/dilocc0"
"$tmp/dilocc0" < compiler/lexer.dilo > "$tmp/lexer" && chmod +x "$tmp/lexer"
"$tmp/lexer" < examples/hello.dilo > "$tmp/hello.dlt"
sh compiler/test-lexer.sh
```

Expected binary: `25,023` bytes, SHA-256
`140635bb0cf7d7e9f2fb07351bc770f6f8a8df11a03910bc02b949cbf776937f`.
`compiler/lexer.dilo` itself lexes to `3,165` tokens (well within
the stage0 limit of 16,383 non-EOF tokens).

## Limitations

- Single-file source (no multi-file modules or imports yet).
- No UTF-8 well-formedness validation inside strings.
- Stage0 accepts 65,536 source bytes and 16,383 non-EOF tokens.
  Code, relocation and routine tables have separate [limits](../bootstrap/dilocc0/README.md).

## Syntax parser

`parser.dilo` validates the DLT1 container before reading its records,
then checks the source against `grammar/diloscript.ebnf`. It handles
unit and access paths, routine signatures, optional entry declarations,
nested types, bindings, assignments, calls, branches, loops, returns,
and expressions with the grammar's operator precedence. It needs no
external compiler or parser generator.

Build the lexer and dilocc0 as above, then:

```sh
"$tmp/dilocc0" < compiler/parser.dilo > "$tmp/parser"
chmod +x "$tmp/parser"
"$tmp/lexer" < examples/hello.dilo > "$tmp/hello.dlt" &&
    "$tmp/parser" < "$tmp/hello.dlt"
sh compiler/test-parser.sh
```

Successful parsing exits 0 with no output. A syntax error exits 2 and
reports the token's line and byte column on stderr; malformed DLT1 input
exits 2 with an invalid-stream diagnostic. Inputs over 589,840 bytes
exit 6 through the stage0 input limit. Expression, type, and block
nesting have separate bounded recursion checks (48 depth increments).
The parser accepts up to 16,384 token records including the final EOF,
and a pool of up to 65,536 bytes. It checks record extents, ordering,
positions, unsigned bounds, EOF placement, keyword IDs, and string-pool
ranges before interpreting the tokens. Fixed-width tokens must have
the correct source width. Gaps between records must permit the reported
line and byte-column changes. Integer magnitudes must fit the reported
digit count (leading zeros are allowed). Decoded strings may contain
only supported control bytes, and their exact quoted width must match
the escape encoding. These checks reject structurally impossible
streams; they do not authenticate tokens against the original source.

The parser checks syntax only, including draft forms such as generic
types. Its driver passes a zero-capacity node buffer to disable output.
The [AST driver](AST.md) supplies a bounded buffer to the same grammar
routines and preserves identifier spelling via the original source.

Linux x86-64 parser binary, 32,970 bytes, SHA-256
`f01de385f94eae89e52e57269d59589a765b773657d4f19a5304929120c0e9e2`.
See [bootstrap results](../docs/bootstrap.md#reproducible-build) for the
complete chain.
