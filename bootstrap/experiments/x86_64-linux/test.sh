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
seed="$tmp/hex0"
count=0
check() {
    expected_status=$1
    status=0
    run_bin "$seed" < "$tmp/input" > "$tmp/output" || status=$?
    [ "$status" -eq "$expected_status" ]
    cmp "$tmp/expected" "$tmp/output"
    count=$((count+1))
}
printf '48 65 6c 6c 6f 0a' > "$tmp/input"
printf 'Hello\n' > "$tmp/expected"
check 0
: > "$tmp/input"; : > "$tmp/expected"
i=0
while [ "$i" -lt 256 ]; do
    printf '%02x' "$i" >> "$tmp/input"
    octal=$(printf '%03o' "$i")
    printf "\\$octal" >> "$tmp/expected"
    i=$((i+1))
done
check 0
printf 'AA\tbb\rCc\nDD' > "$tmp/input"
printf '\252\273\314\335' > "$tmp/expected"
check 0
: > "$tmp/input"; : > "$tmp/expected"
check 0
printf '0' > "$tmp/input"
check 2
printf '0g' > "$tmp/input"
check 2
printf 'ff?' > "$tmp/input"
printf '\377' > "$tmp/expected"
check 2
printf '\377' > "$tmp/input"
: > "$tmp/expected"
check 2
printf ' \n\r\t' > "$tmp/input"
check 0
cp hex0.hex "$tmp/input"
cp hex0.elf "$tmp/expected"
check 0
printf '%s/10 checks passed\n' "$count"
