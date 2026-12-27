# compiler/lexer.dilo

`compiler/lexer.dilo` is the first Diloscript compiler component written
in Diloscript itself. It is compiled by `dilocc0` through the existing
native bootstrap chain (`hex0.elf` -> `hex0c` -> `hex1` -> `hex2` ->
`hex3` -> `hex4` -> `dilocc0` -> `lexer`) with no external compiler,
assembler, linker, or interpreter dependencies.

This is only the lexical frontend; the parser, semantic checker, and
native code generator are not yet written in Diloscript, so the compiler
is not self-hosted.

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
The future parser can call it directly and inspect the filled `toks` and
`strpool` buffers before discarding or freezing them.

## Build and test

From the repository root (prefix with `RUNNER=qemu-x86_64` on
non-x86-64 hosts):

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
`dilocc0`'s 4,094-token stage0 limit).

## Limitations

- Single-file source (no multi-file modules or imports yet).
- No UTF-8 well-formedness validation inside strings.
- Stage0 `dilocc0` remains limited to `65,536`-byte input and `4,094`
  non-EOF tokens when compiling Diloscript programs; a larger
  Diloscript-written parser/codegen will either split carefully or
  extend `dilocc0` limits.
