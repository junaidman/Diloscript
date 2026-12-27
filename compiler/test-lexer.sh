#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

run_bin() {
    if [ -n "${RUNNER:-}" ]; then
        "$RUNNER" "$@"
    else
        "$@"
    fi
}

# Build full native chain from committed hex0.elf through dilocc0 to lexer.
d=bootstrap/experiments/x86_64-linux
cp "$d/hex0.elf" "$tmp/hex0" && chmod +x "$tmp/hex0"
run_bin "$tmp/hex0" < "$d/hex0c.hex" > "$tmp/hex0c" && chmod +x "$tmp/hex0c"
run_bin "$tmp/hex0c" < "$d/hex1.hexsrc" > "$tmp/hex1" && chmod +x "$tmp/hex1"
run_bin "$tmp/hex1" < "$d/hex2.hexsrc" > "$tmp/hex2" && chmod +x "$tmp/hex2"
run_bin "$tmp/hex2" < "$d/hex3.hexsrc" > "$tmp/hex3" && chmod +x "$tmp/hex3"
run_bin "$tmp/hex3" < "$d/hex4.hexsrc" > "$tmp/hex4" && chmod +x "$tmp/hex4"
run_bin "$tmp/hex4" < bootstrap/dilocc0/dilocc0.hex4src > "$tmp/dilocc0" && chmod +x "$tmp/dilocc0"
run_bin "$tmp/dilocc0" < compiler/lexer.dilo > "$tmp/lexer" && chmod +x "$tmp/lexer"

lex="$tmp/lexer"
count=0

u32_le() {
    v=$1
    b0=$((v % 256)); v=$((v / 256))
    b1=$((v % 256)); v=$((v / 256))
    b2=$((v % 256)); v=$((v / 256))
    b3=$((v % 256))
    printf "\\%03o\\%03o\\%03o\\%03o" "$b0" "$b1" "$b2" "$b3"
}

expect_ok() {
    run_bin "$lex" < "$tmp/in" > "$tmp/out" 2> "$tmp/err"
    [ ! -s "$tmp/err" ]
    cmp "$tmp/exp" "$tmp/out"
    count=$((count+1))
}

expect_err() {
    exp_rc=$1
    needle=$2
    rc=0
    run_bin "$lex" < "$tmp/in" > "$tmp/out" 2> "$tmp/err" || rc=$?
    [ "$rc" -eq "$exp_rc" ]
    [ ! -s "$tmp/out" ]
    grep -qF "$needle" "$tmp/err"
    count=$((count+1))
}

# 1. Determinism: compiler output and lexer output on its own source are byte-identical.
run_bin "$tmp/dilocc0" < compiler/lexer.dilo > "$tmp/lexer2"
cmp "$tmp/lexer" "$tmp/lexer2"
count=$((count+1))

run_bin "$lex" < compiler/lexer.dilo > "$tmp/self1"
run_bin "$lex" < compiler/lexer.dilo > "$tmp/self2"
cmp "$tmp/self1" "$tmp/self2"
# Magic DLT1, version 1, 3165 tokens (3164 source + EOF).
printf 'DLT1' > "$tmp/m"
head -c 4 "$tmp/self1" | cmp "$tmp/m" -
printf "$(u32_le 1)$(u32_le 3165)" > "$tmp/h"
dd if="$tmp/self1" bs=1 skip=4 count=8 2>/dev/null | cmp "$tmp/h" -
count=$((count+1))

# 2. All repository .dilo files lex cleanly with valid DLT1 magic and version 1.
for f in examples/*.dilo bootstrap/dilocc0/*.dilo compiler/lexer.dilo; do
    run_bin "$lex" < "$f" > "$tmp/out" 2> "$tmp/err"
    [ ! -s "$tmp/err" ]
    head -c 4 "$tmp/out" | cmp "$tmp/m" -
    count=$((count+1))
done

# 3. Empty input: header + single TOK_EOF at 1:1 offset 0.
: > "$tmp/in"
printf "DLT1$(u32_le 1)$(u32_le 1)$(u32_le 0)$(u32_le 0)$(u32_le 1)$(u32_le 1)$(u32_le 0)$(u32_le 0)$(u32_le 0)$(u32_le 0)$(u32_le 0)" > "$tmp/exp"
expect_ok

# 4. All 18 keywords in order + case-sensitive identifier distinction.
printf 'unit access routine entry of returns bind vary give when then otherwise while do end not true false UNIT' > "$tmp/in"
run_bin "$lex" < "$tmp/in" > "$tmp/out" 2> "$tmp/err"
[ ! -s "$tmp/err" ]
printf "$(u32_le 20)" > "$tmp/tc"
dd if="$tmp/out" bs=1 skip=8 count=4 2>/dev/null | cmp "$tmp/tc" -
# Keyword 0 (unit) and keyword 17 (false) aux fields; UNIT is TOK_IDENT (kind 1).
printf "$(u32_le 2)" > "$tmp/k2"
printf "$(u32_le 17)" > "$tmp/a17"
printf "$(u32_le 1)" > "$tmp/k1"
dd if="$tmp/out" bs=1 skip=16 count=4 2>/dev/null | cmp "$tmp/k2" -
dd if="$tmp/out" bs=1 skip=$((16 + 17*32 + 20)) count=4 2>/dev/null | cmp "$tmp/a17" -
dd if="$tmp/out" bs=1 skip=$((16 + 18*32)) count=4 2>/dev/null | cmp "$tmp/k1" -
count=$((count+1))

# 5. All operators, compound comparisons, comments ending at LF/CR/CRLF/EOF.
printf '; . , ( ) = == != < <= > >= + - * / %% // c1\n// c2\r// c3\r\n/ // eof' > "$tmp/in"
run_bin "$lex" < "$tmp/in" > "$tmp/out" 2> "$tmp/err"
[ ! -s "$tmp/err" ]
# 18 operator tokens + 1 EOF = 19 tokens; final '/' is at line 4 col 1 kind 20.
printf "$(u32_le 19)" > "$tmp/tc"
dd if="$tmp/out" bs=1 skip=8 count=4 2>/dev/null | cmp "$tmp/tc" -
printf "$(u32_le 20)$(u32_le 4)$(u32_le 1)" > "$tmp/last_op"
dd if="$tmp/out" bs=1 skip=$((16 + 17*32)) count=12 2>/dev/null | cmp "$tmp/last_op" -
count=$((count+1))

# 6. Numeric boundaries: 0, 4294967296, INT64_MAX, INT64_MIN magnitude (2^63).
printf '0 4294967296 9223372036854775807 9223372036854775808' > "$tmp/in"
run_bin "$lex" < "$tmp/in" > "$tmp/out" 2> "$tmp/err"
[ ! -s "$tmp/err" ]
printf "$(u32_le 0)$(u32_le 1)" > "$tmp/v4g"
dd if="$tmp/out" bs=1 skip=$((16 + 1*32 + 24)) count=8 2>/dev/null | cmp "$tmp/v4g" -
printf "$(u32_le 4294967295)$(u32_le 2147483647)" > "$tmp/vmax"
dd if="$tmp/out" bs=1 skip=$((16 + 2*32 + 24)) count=8 2>/dev/null | cmp "$tmp/vmax" -
printf "$(u32_le 0)$(u32_le 2147483648)" > "$tmp/vmin"
dd if="$tmp/out" bs=1 skip=$((16 + 3*32 + 24)) count=8 2>/dev/null | cmp "$tmp/vmin" -
count=$((count+1))

# 7. Escaped strings, empty string, and verbatim UTF-8 bytes in string pool.
printf '"a\\nb\\rc\\td\\\\e\\"f" "" "caf\303\251\316\273"' > "$tmp/in"
run_bin "$lex" < "$tmp/in" > "$tmp/out" 2> "$tmp/err"
[ ! -s "$tmp/err" ]
# Decoded pool: "a\nb\rc\td\\e\"f" (11B) + "" (0B) + "caf\xc3\xa9\xce\xbb" (7B) = 18B.
printf "$(u32_le 18)" > "$tmp/plen"
dd if="$tmp/out" bs=1 skip=12 count=4 2>/dev/null | cmp "$tmp/plen" -
printf 'a\nb\rc\td\\e"fcaf\303\251\316\273' > "$tmp/pexp"
tail -c 18 "$tmp/out" | cmp "$tmp/pexp" -
count=$((count+1))

# 8. Long string literal (65,534 bytes inside quotes = exact 65,536-byte input).
{ printf '"'; head -c 65534 /dev/zero | tr '\000' 'a'; printf '"'; } > "$tmp/in"
run_bin "$lex" < "$tmp/in" > "$tmp/out" 2> "$tmp/err"
[ ! -s "$tmp/err" ]
printf "$(u32_le 65534)" > "$tmp/plen"
dd if="$tmp/out" bs=1 skip=12 count=4 2>/dev/null | cmp "$tmp/plen" -
count=$((count+1))

# 9. Identifier length boundary (48 ok, 49 rejected).
printf 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' > "$tmp/in"
run_bin "$lex" < "$tmp/in" > "$tmp/out" 2> "$tmp/err"
[ ! -s "$tmp/err" ]
count=$((count+1))
printf 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' > "$tmp/in"
expect_err 2 '1:1: error: identifier exceeds 48 bytes'

# 10. Token limit boundary (16,383 source tokens ok; 16,384 rejected at 1:32767).
awk 'BEGIN { for (i = 0; i < 16383; i++) printf "1 " }' > "$tmp/in"
run_bin "$lex" < "$tmp/in" > "$tmp/out" 2> "$tmp/err"
[ ! -s "$tmp/err" ]
printf "$(u32_le 16384)" > "$tmp/tc"
dd if="$tmp/out" bs=1 skip=8 count=4 2>/dev/null | cmp "$tmp/tc" -
count=$((count+1))
awk 'BEGIN { for (i = 0; i < 16384; i++) printf "1 " }' > "$tmp/in"
expect_err 2 '1:32767: error: too many tokens (max 16383)'

# 11. Malformed numbers, strings, escapes, invalid bytes, and CRLF error positions (exit 2, 0 stdout).
printf '9223372036854775809' > "$tmp/in"; expect_err 2 '1:1: error: integer literal out of range'
printf '92233720368547758080' > "$tmp/in"; expect_err 2 '1:1: error: integer literal out of range'
printf '12abc' > "$tmp/in"; expect_err 2 '1:1: error: malformed integer literal'
printf '"abc' > "$tmp/in"; expect_err 2 '1:1: error: unterminated or invalid string literal'
printf '"abc\ndef"' > "$tmp/in"; expect_err 2 '1:1: error: unterminated or invalid string literal'
printf '"abc\tdef"' > "$tmp/in"; expect_err 2 '1:1: error: unterminated or invalid string literal'
printf '"abc\000def"' > "$tmp/in"; expect_err 2 '1:1: error: unterminated or invalid string literal'
printf '"\\x"' > "$tmp/in"; expect_err 2 '1:3: error: invalid escape sequence'
printf '"\\' > "$tmp/in"; expect_err 2 '1:1: error: unterminated or invalid string literal'
printf '!' > "$tmp/in"; expect_err 2 '1:1: error: unexpected character'
printf 'ok\r\n  @' > "$tmp/in"; expect_err 2 '2:3: error: unexpected character'
printf '\000' > "$tmp/in"; expect_err 2 '1:1: error: unexpected character'
printf '\377' > "$tmp/in"; expect_err 2 '1:1: error: unexpected character'

# 12. Input over 65,536 bytes exits 6 (stdin.read_all cap) with 0 stdout bytes.
head -c 65537 /dev/zero | tr '\000' ' ' > "$tmp/in"
rc=0
run_bin "$lex" < "$tmp/in" > "$tmp/out" 2> "$tmp/err" || rc=$?
[ "$rc" -eq 6 ]
[ ! -s "$tmp/out" ]
count=$((count+1))

# 13. Output write error exits 1.
rc=0
run_bin "$lex" < examples/hello.dilo 1</dev/null 2> "$tmp/err" || rc=$?
[ "$rc" -eq 1 ]
count=$((count+1))

[ "$count" -eq 35 ]
printf '%s/35 checks passed\n' "$count"
