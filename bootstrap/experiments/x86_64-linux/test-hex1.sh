#!/bin/sh
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

run_bin() {
    if [ -n "${RUNNER:-}" ]; then
        "$RUNNER" "$@"
    else
        "$@"
    fi
}

cp hex0.elf "$tmp/hex0"
chmod +x "$tmp/hex0"
run_bin "$tmp/hex0" < hex0c.hex > "$tmp/hex0c"
chmod +x "$tmp/hex0c"
run_bin "$tmp/hex0c" < hex1.hexsrc > "$tmp/hex1"
chmod +x "$tmp/hex1"
seed="$tmp/hex1"
count=0
check() {
    status=0
    run_bin "$seed" < "$tmp/input" > "$tmp/out" || status=$?
    [ "$status" -eq "$1" ]
    cmp "$tmp/expected" "$tmp/out"
    count=$((count+1))
}
: > "$tmp/input"; : > "$tmp/expected"; check 0
printf ' \t\r\n # only comment' > "$tmp/input"; check 0
printf '48# comment\n65 6c 6C 6f 0a' > "$tmp/input"
printf 'Hello\n' > "$tmp/expected"; check 0
printf '4# split nibble\r8' > "$tmp/input"
printf H > "$tmp/expected"; check 0
printf 'e9 @A 90 :A cc' > "$tmp/input"
printf '\351\001\000\000\000\220\314' > "$tmp/expected"; check 0
printf ':A 90 e9 @A' > "$tmp/input"
printf '\220\351\372\377\377\377' > "$tmp/expected"; check 0
printf '@A :A' > "$tmp/input"
printf '\000\000\000\000' > "$tmp/expected"; check 0
printf ':Z @Z @Z' > "$tmp/input"
printf '\374\377\377\377\370\377\377\377' > "$tmp/expected"; check 0
printf '@Z @A :A 00 :Z' > "$tmp/input"
printf '\005\000\000\000\000\000\000\000\000' > "$tmp/expected"; check 0
printf ':A :B @A @B' > "$tmp/input"
printf '\374\377\377\377\370\377\377\377' > "$tmp/expected"; check 0
: > "$tmp/expected"; printf ':A' > "$tmp/input"; check 0
for src in '0' '00 1' '00 ?' '00 @A' '00 :A :A' '0:A' '0@A' ':' '@' ':a' '@1' ':[' '@ ' '00 :A @B' '0# pending'; do
    printf '%s' "$src" > "$tmp/input"; check 2
done
printf '\000' > "$tmp/input"; check 2
printf '\377' > "$tmp/input"; check 2
# A full-size input (exactly 65,536 bytes), then one byte too many.
head -c 65536 /dev/zero | tr '\000' '0' > "$tmp/input"
head -c 32768 /dev/zero > "$tmp/expected"; check 0
printf 0 >> "$tmp/input"; : > "$tmp/expected"; check 2
# Maximum output: 32,767 references and a label at EOF.
awk 'BEGIN { for(i=0;i<32767;i++) printf "@A"; printf ":A" }' > "$tmp/input"
run_bin "$seed" < "$tmp/input" > "$tmp/out"
[ "$(wc -c < "$tmp/out")" -eq 131068 ]
# First reference points to EOF, last points to exactly next byte.
printf '\370\377\001\000' > "$tmp/expected"
head -c 4 "$tmp/out" | cmp "$tmp/expected" -
printf '\000\000\000\000' > "$tmp/expected"
tail -c 4 "$tmp/out" | cmp "$tmp/expected" -
count=$((count+1))
# Reconstruct resolver exactly with its predecessor and itself.
cp hex1.hexsrc "$tmp/input"; cp "$seed" "$tmp/expected"; check 0
# Symbolic hello must match the original byte-for-byte and execute.
run_bin "$seed" < hello.hex1src > "$tmp/hello"
run_bin "$tmp/hex0c" < hello.hexsrc > "$tmp/hello.expected"
cmp "$tmp/hello" "$tmp/hello.expected"
chmod +x "$tmp/hello"
run_bin "$tmp/hello" > "$tmp/out"
printf 'Hello from Diloscript bootstrap!\n' > "$tmp/expected"
cmp "$tmp/out" "$tmp/expected"; count=$((count+1))
status=0
run_bin "$seed" 0>/dev/null > "$tmp/out" || status=$?
[ "$status" -eq 1 ]; [ ! -s "$tmp/out" ]; count=$((count+1))
status=0
printf 00 | run_bin "$seed" 1</dev/null || status=$?
[ "$status" -eq 1 ]; count=$((count+1))
[ "$count" -eq 35 ]
printf '%s/35 checks passed\n' "$count"
