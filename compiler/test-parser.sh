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

run_bin "$tmp/dilocc0" < compiler/parser.dilo > "$tmp/parser" && chmod +x "$tmp/parser"
count=0

parse() {
    run_bin "$tmp/parser" < "$tmp/tokens" > "$tmp/out" 2> "$tmp/err"
}
lex() {
    run_bin "$tmp/lexer" < "$tmp/source" > "$tmp/tokens"
}
ok() {
    lex
    parse
    [ ! -s "$tmp/out" ]
    [ ! -s "$tmp/err" ]
    count=$((count+1))
}
reject() {
    want=$1
    rc=0
    parse || rc=$?
    [ "$rc" -eq 2 ]
    [ ! -s "$tmp/out" ]
    grep -qF "$want" "$tmp/err"
    count=$((count+1))
}
source_ok() {
    printf '%s' "$1" > "$tmp/source"
    ok
}
source_bad() {
    printf '%s' "$1" > "$tmp/source"
    lex
    reject "$2"
}
u32() {
    v=$1
    b0=$((v % 256)); v=$((v / 256))
    b1=$((v % 256)); v=$((v / 256))
    b2=$((v % 256)); v=$((v / 256))
    b3=$((v % 256))
    printf "\\%03o\\%03o\\%03o\\%03o" "$b0" "$b1" "$b2" "$b3"
}
mutate() {
    cp "$tmp/good" "$tmp/tokens"
    printf "$(u32 "$2")" | dd of="$tmp/tokens" bs=1 seek="$1" conv=notrunc 2>/dev/null
    reject "invalid DLT1 stream"
}
record() {
    mutate "$((16+32*$1+$2))" "$3"
}

# Reproducible native parser, including its own source.
run_bin "$tmp/dilocc0" < compiler/parser.dilo > "$tmp/parser2"
cmp "$tmp/parser" "$tmp/parser2"
count=$((count+1))
for f in examples/*.dilo bootstrap/dilocc0/*.dilo compiler/*.dilo; do
    cp "$f" "$tmp/source"
    ok
done

source_ok 'unit a.b; access filesystem.read("data"); routine f(x of core.Map<key,List<value>>, y of i64) returns i64 give x + y * -3; end'
source_ok 'unit x; entry main returns i32 vary n of i32 = 2; while n > 0 do when not false then n = n-1; otherwise f(); end end give 0; end'
source_ok 'unit x; routine a() returns void give; end routine b() returns void end entry main returns i32 a(); b(); give (2+3)*4/2%3; end'
source_ok 'unit x; entry main returns i32 end'
source_ok 'unit x; routine f() returns void end'
source_ok 'unit x; entry main returns i32 call.name(g(1,2), "a", false); give 0; end'

source_bad '' "1:1: error: expected 'unit'"
source_bad 'unit ;' 'expected identifier'
source_bad 'unit x. ;' "expected identifier after '.'"
source_bad 'unit x' "expected ';'"
source_bad 'unit x;' 'expected routine or entry'
source_bad 'unit x; access io(1); entry m returns i32 end' 'expected access string'
source_bad 'unit x; access io("a"; entry m returns i32 end' "expected ')'"
source_bad 'unit x; entry returns i32 end' 'expected routine or entry name'
source_bad 'unit x; routine f(x i32) returns i32 end' "expected 'of'"
source_bad 'unit x; routine f(x of i32,) returns i32 end' 'expected parameter name'
source_bad 'unit x; routine f() i32 end' "expected 'returns'"
source_bad 'unit x; routine f() returns Map<A,> end' 'expected identifier'
source_bad 'unit x; routine f() returns Map<A end' "expected '>'"
source_bad 'unit x; entry m returns i32 bind x of i32 3; end' "expected '='"
source_bad 'unit x; entry m returns i32 give 2 + ; end' 'expected expression'
source_bad 'unit x; entry m returns i32 give (2; end' "expected ')'"
source_bad 'unit x; entry m returns i32 f(1,); end' 'expected expression'
source_bad 'unit x; entry m returns i32 f; end' "expected '('"
source_bad 'unit x; entry m returns i32 a.b = 2; end' "expected '('"
source_bad 'unit x; entry m returns i32 when true give 0; end end' "expected 'then'"
source_bad 'unit x; entry m returns i32 while true then end end' "expected 'do'"
source_bad 'unit x; entry m returns i32 otherwise end' "expected 'end'"
source_bad 'unit x; entry m returns i32 give 0; end entry n returns i32 end' 'expected end of input'
source_bad 'unit x; entry m returns i32 give 0;' 'expected statement'
source_bad 'unit x; entry m returns i32 give 0 end' "expected ';'"
printf 'unit x;\r\nentry m returns i32\r\n give 3 + ;\r\nend' > "$tmp/source"
lex
reject '3:11: error: expected expression'

# Truncation, trailing bytes and individual malformed unsigned fields.
printf 'unit x; entry m returns i32 f("ok"); give 0; end' > "$tmp/source"
lex
cp "$tmp/tokens" "$tmp/good"
: > "$tmp/tokens"
reject "invalid DLT1 stream"
head -c 15 "$tmp/good" > "$tmp/tokens"
reject "invalid DLT1 stream"
head -c $(($(wc -c < "$tmp/good")-1)) "$tmp/good" > "$tmp/tokens"
reject "invalid DLT1 stream"
cp "$tmp/good" "$tmp/tokens"; printf x >> "$tmp/tokens"
reject "invalid DLT1 stream"
mutate 0 0
mutate 4 2
mutate 8 0
mutate 8 16385
mutate 8 4294967295
mutate 12 65537
record 0 0 22
record 0 0 0
record 0 4 0
record 0 8 0
record 0 12 65537
record 0 16 0
record 0 20 18
record 0 24 1
record 1 20 1
record 1 16 49
record 1 12 0
# String at token 9, integer at token 13, EOF at token 16.
record 9 24 1
record 9 28 65536
record 13 28 2147483649
record 16 0 1

# A canonical DLT1 stream must describe possible source positions and widths.
record 0 16 1
record 1 8 5
record 1 12 4
record 15 16 2
record 16 4 2
record 16 8 50
record 16 12 49

printf 'unit x; entry m returns i32 give 1   ==   2; end' > "$tmp/source"
lex
cp "$tmp/tokens" "$tmp/good"
record 9 16 1
record 9 16 3
printf 'unit x; entry m returns i32 f("x"    ); end' > "$tmp/source"
lex
cp "$tmp/tokens" "$tmp/good"
record 9 16 5

# Tabs are byte columns; comments and CR/LF/CRLF can separate tokens.
printf ' // head\r\nunit\t x; // comment\rentry m returns i32\n give 0; end\r\n' > "$tmp/source"
ok
printf 'unit x; entry m returns i32 f("\\n\\t\\\\"); end' > "$tmp/source"
ok

# Check literal values against the raw source width, not just pool bounds.
source_ok 'unit x; entry m returns i32 give 00009223372036854775808; end'
source_ok 'unit x; entry m returns i32 give 9223372036854775807; end'
source_ok 'unit x; entry m returns i32 give 00000000; end'
source_ok 'unit x; entry m returns i32 f("", "ok", "\n", "\r", "\t", "\\", "\""); end'
printf 'unit x; entry m returns i32 f("\177\377"); end' > "$tmp/source"
ok

printf 'unit x; entry m returns i32 give 1; end' > "$tmp/source"
lex
cp "$tmp/tokens" "$tmp/good"
record 8 24 10
record 8 28 1
record 8 28 2147483648

# Mutate a single decoded byte without altering any record or position.
printf 'unit x; entry m returns i32 f("a"); end' > "$tmp/source"
lex
cp "$tmp/tokens" "$tmp/good"
pool_off=$(($(wc -c < "$tmp/good")-1))
for octal in 000 001 010 011 012 013 014 015 037 042 134; do
    cp "$tmp/good" "$tmp/tokens"
    printf "\\$octal" | dd of="$tmp/tokens" bs=1 seek="$pool_off" conv=notrunc 2>/dev/null
    reject "invalid DLT1 stream"
done

# Escaped bytes must consume two bytes in the source.
printf '%s' 'unit x; entry m returns i32 f("\n"); end' > "$tmp/source"
lex
cp "$tmp/tokens" "$tmp/good"
cp "$tmp/good" "$tmp/tokens"
printf a | dd of="$tmp/tokens" bs=1 seek="$(($(wc -c < "$tmp/good")-1))" conv=notrunc 2>/dev/null
reject "invalid DLT1 stream"

# Bounded recursion, even with well-formed hostile input.
printf 'unit x; entry m returns i32 give ' > "$tmp/source"
i=0
while [ "$i" -lt 100 ]; do printf '(' >> "$tmp/source"; i=$((i+1)); done
printf 0 >> "$tmp/source"
i=0
while [ "$i" -lt 100 ]; do printf ')' >> "$tmp/source"; i=$((i+1)); done
printf '; end' >> "$tmp/source"
lex
reject "expression nesting too deep"
printf 'unit x; entry m returns i32 ' > "$tmp/source"
i=0
while [ "$i" -lt 100 ]; do printf 'when true then ' >> "$tmp/source"; i=$((i+1)); done
i=0
while [ "$i" -lt 101 ]; do printf 'end ' >> "$tmp/source"; i=$((i+1)); done
lex
reject "block nesting too deep"

printf 'unit x; routine f() returns ' > "$tmp/source"
i=0
while [ "$i" -lt 100 ]; do printf 'V<' >> "$tmp/source"; i=$((i+1)); done
printf i64 >> "$tmp/source"
i=0
while [ "$i" -lt 100 ]; do printf '>' >> "$tmp/source"; i=$((i+1)); done
printf ' end' >> "$tmp/source"
lex
reject "type nesting too deep"

# Long flat expressions must not accumulate recursion with every operator.
printf 'unit x; entry m returns i32 give ' > "$tmp/source"
i=0
while [ "$i" -lt 8000 ]; do printf '1+' >> "$tmp/source"; i=$((i+1)); done
printf '1; end' >> "$tmp/source"
ok

printf 'All %s parser checks passed.\n' "$count"
