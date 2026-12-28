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
seed="$tmp/hex0c"
count=0
check() {
    status=0
    run_bin "$seed" < "$tmp/input" > "$tmp/output" || status=$?
    [ "$status" -eq "$1" ]
    cmp "$tmp/expected" "$tmp/output"
    count=$((count+1))
}
: > "$tmp/input"; : > "$tmp/expected"
check 0
printf ' \t\r\n' > "$tmp/input"
check 0
printf '# comment only' > "$tmp/input"
check 0
printf '# comment only\r\n' > "$tmp/input"
check 0
printf '48 65 6c 6C 6f 0a' > "$tmp/input"
printf 'Hello\n' > "$tmp/expected"
check 0
printf '# header\n48 # H\r\n65 6c\t6C 6f 0a # end' > "$tmp/input"
check 0
printf '4# split byte\n8 65 6c 6c 6f 0a' > "$tmp/input"
check 0
printf '48# suspended\r65 6c 6c 6f 0a' > "$tmp/input"
check 0
printf '48#\377\000 ?invalid text\n65 6c 6c 6f 0a' > "$tmp/input"
check 0
printf 'aB Cd E f' > "$tmp/input"
printf '\253\315\357' > "$tmp/expected"
check 0
: > "$tmp/input"; : > "$tmp/expected"
i=0
while [ "$i" -lt 256 ]; do
    printf '%02x # byte %d\n' "$i" "$i" >> "$tmp/input"
    octal=$(printf '%03o' "$i")
    printf "\\$octal" >> "$tmp/expected"
    i=$((i+1))
done
check 0
: > "$tmp/expected"
printf '0' > "$tmp/input"
check 2
printf '0# pending nibble' > "$tmp/input"
check 2
printf 'g0' > "$tmp/input"
check 2
printf '\377' > "$tmp/input"
check 2
printf '\000' > "$tmp/input"
check 2
printf '00 # valid\n?' > "$tmp/input"
printf '\000' > "$tmp/expected"
check 2
printf '00 1' > "$tmp/input"
check 2
# Reproduce the second seed from its annotated and plain representations.
cp "$seed" "$tmp/expected"
cp hex0c.hexsrc "$tmp/input"
check 0
cp hex0c.hex "$tmp/input"
check 0
# Produce a separate runnable ELF from annotated machine bytes.
run_bin "$seed" < hello.hexsrc > "$tmp/hello"
chmod +x "$tmp/hello"
run_bin "$tmp/hello" > "$tmp/output"
printf 'Hello from Diloscript bootstrap!\n' > "$tmp/expected"
cmp "$tmp/expected" "$tmp/output"
count=$((count+1))
# An unreadable input and an unwritable output must report I/O errors.
status=0
run_bin "$seed" 0>/dev/null > "$tmp/output" || status=$?
[ "$status" -eq 1 ]; [ ! -s "$tmp/output" ]
count=$((count+1))
printf '00' > "$tmp/input"
status=0
run_bin "$seed" < "$tmp/input" 1</dev/null || status=$?
[ "$status" -eq 1 ]
count=$((count+1))
[ "$count" -eq 23 ]
printf '%s/23 checks passed\n' "$count"
