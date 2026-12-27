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
run_bin "$tmp/hex1" < hex2.hexsrc > "$tmp/hex2"
chmod +x "$tmp/hex2"

seed="$tmp/hex2"
count=0

check() {
    status=0
    run_bin "$seed" < "$tmp/input" > "$tmp/out" || status=$?
    if [ "$status" -ne "$1" ]; then
        printf 'FAIL status: expected %s got %s for input:\n' "$1" "$status" >&2
        cat "$tmp/input" >&2
        printf '\n' >&2
        exit 1
    fi
    if ! cmp "$tmp/expected" "$tmp/out"; then
        printf 'FAIL output mismatch for input:\n' >&2
        cat "$tmp/input" >&2
        printf '\n' >&2
        exit 1
    fi
    count=$((count+1))
}

# Empty, whitespace, comments and raw hex compatibility.
: > "$tmp/input"; : > "$tmp/expected"; check 0
printf ' \t\r\n # only comment' > "$tmp/input"; check 0
printf '48# comment\n65 6c 6C 6f 0a' > "$tmp/input"
printf 'Hello\n' > "$tmp/expected"; check 0
printf '4# split nibble\r8' > "$tmp/input"
printf 'H' > "$tmp/expected"; check 0

# Individual required mnemonics (uppercase).
printf 'NOP' > "$tmp/input"
printf '\220' > "$tmp/expected"; check 0
printf 'RET' > "$tmp/input"
printf '\303' > "$tmp/expected"; check 0
printf 'SYSCALL' > "$tmp/input"
printf '\017\005' > "$tmp/expected"; check 0
printf 'XOR EAX,EAX' > "$tmp/input"
printf '\061\300' > "$tmp/expected"; check 0
printf 'XOR EDI,EDI' > "$tmp/input"
printf '\061\377' > "$tmp/expected"; check 0

# Case insensitivity, optional horizontal whitespace around comma, and comments.
printf 'nop\tret\r\nsyscall\nxor eax,eax\nxor edi,edi\n' > "$tmp/input"
printf '\220\303\017\005\061\300\061\377' > "$tmp/expected"; check 0
printf 'NoP rEt SyScAlL XoR EaX , eAx xOr\teDi\t,\tEdI' > "$tmp/input"
check 0
printf 'NOP#c\nRET#c\rSYSCALL#c\nXOR EAX,EAX#c\nXOR EDI,EDI#c' > "$tmp/input"
check 0

# Mixing mnemonics, raw hex and hex1 forward/backward label references.
printf 'e9 @A NOP :A RET' > "$tmp/input"
printf '\351\001\000\000\000\220\303' > "$tmp/expected"; check 0
printf ':A NOP e9 @A' > "$tmp/input"
printf '\220\351\372\377\377\377' > "$tmp/expected"; check 0
printf 'e9 @A XOR EAX,EAX SYSCALL :A RET' > "$tmp/input"
printf '\351\004\000\000\000\061\300\017\005\303' > "$tmp/expected"; check 0
printf 'NOP:A XOR EAX,EAX:B @A @B' > "$tmp/input"
printf '\220\061\300\372\377\377\377\370\377\377\377' > "$tmp/expected"; check 0
printf ':Z @Z @Z' > "$tmp/input"
printf '\374\377\377\377\370\377\377\377' > "$tmp/expected"; check 0
printf '@Z @A :A 00 :Z' > "$tmp/input"
printf '\005\000\000\000\000\000\000\000\000' > "$tmp/expected"; check 0
printf ':A :B @A @B' > "$tmp/input"
printf '\374\377\377\377\370\377\377\377' > "$tmp/expected"; check 0
: > "$tmp/expected"; printf ':A' > "$tmp/input"; check 0

# Invalid hex/label inputs (zero stdout output, exit 2).
: > "$tmp/expected"
for src in \
    '0' '00 1' '00 ?' '00 @A' '00 :A :A' '0:A' '0@A' ':' '@' ':a' '@1' ':[' '@ ' \
    '00 :A @B' '0# pending'; do
    printf '%s' "$src" > "$tmp/input"; check 2
done
printf '\000' > "$tmp/input"; check 2
printf '\377' > "$tmp/input"; check 2

# Invalid mnemonics, pending nibble before mnemonic, and malformed XOR forms.
for src in \
    '0 NOP' '0#c\nRET' 'a SYSCALL' 'f XOR EAX,EAX' \
    'MOV' 'JMP' 'HLT' 'INT3' 'FOO' '0g' '0x90' 'NOPX' '0NOP' 'NOP0' \
    'RET1' 'SYSCALL2' 'XORX' 'NOP_' '_NOP' 'NOPNOP' 'ADD EAX,EAX' 'DEC EAX' \
    'XOR' 'XOR ' 'XOR EAX' 'XOR EAX,' 'XOR EAX, ' 'XOR ,EAX' \
    'XOR EAX,,EAX' 'XOR EAX EAX' 'XOR EAX,EDI' 'XOR EDI,EAX' \
    'XOR ECX,ECX' 'XOR RAX,RAX' 'XOR EAX,EAX0' 'XOR EAX,EAX,' \
    'XOR EAX,EAX;' 'XOREAX,EAX' 'EAX,EAX' 'EAX' \
    'NOP;' 'RET,' 'SYSCALL!' 'NOP 00 ?' 'NOP @Z' ':A NOP :A RET' \
    'NOP:a' 'RET@1'; do
    printf '%b' "$src" > "$tmp/input"; check 2
done
# Newlines and comments are rejected inside XOR.
printf 'XOR\nEAX,EAX' > "$tmp/input"; check 2
printf 'XOR\rEAX,EAX' > "$tmp/input"; check 2
printf 'XOR EAX,\nEAX' > "$tmp/input"; check 2
printf 'XOR EAX,\rEAX' > "$tmp/input"; check 2
printf 'XOR#comment\nEAX,EAX' > "$tmp/input"; check 2

# All 256 raw byte values remain supported.
: > "$tmp/input"; : > "$tmp/expected"
i=0
while [ "$i" -lt 256 ]; do
    printf '%02x ' "$i" >> "$tmp/input"
    octal=$(printf '%03o' "$i")
    printf "\\$octal" >> "$tmp/expected"
    i=$((i+1))
done
check 0

# Input size boundary: 65,536 bytes accepted, 65,537 bytes rejected.
head -c 65536 /dev/zero | tr '\000' '0' > "$tmp/input"
head -c 32768 /dev/zero > "$tmp/expected"; check 0
printf '0' >> "$tmp/input"; : > "$tmp/expected"; check 2

# Large mnemonic stream (16,384 * "NOP " = 65,536 bytes -> 16,384 * 0x90).
awk 'BEGIN { for (i = 0; i < 16384; i++) printf "NOP " }' > "$tmp/input"
run_bin "$seed" < "$tmp/input" > "$tmp/out"
[ "$(wc -c < "$tmp/out")" -eq 16384 ]
head -c 16384 /dev/zero | tr '\000' '\220' | cmp - "$tmp/out"
count=$((count+1))

# Maximum output size: 32,767 label references and a label at EOF.
awk 'BEGIN { for (i = 0; i < 32767; i++) printf "@A"; printf ":A" }' > "$tmp/input"
run_bin "$seed" < "$tmp/input" > "$tmp/out"
[ "$(wc -c < "$tmp/out")" -eq 131068 ]
printf '\370\377\001\000' > "$tmp/expected"
head -c 4 "$tmp/out" | cmp "$tmp/expected" -
printf '\000\000\000\000' > "$tmp/expected"
tail -c 4 "$tmp/out" | cmp "$tmp/expected" -
count=$((count+1))

# Self-reproduction: hex2 rebuilds itself byte-for-byte from hex2.hexsrc.
cp hex2.hexsrc "$tmp/input"
cp "$seed" "$tmp/expected"
check 0

# Build and execute a minimal ELF that exercises all 5 required mnemonics.
cat > "$tmp/all5.hex2src" <<'EOF'
7f 45 4c 46 02 01 01 00 00 00 00 00 00 00 00 00
02 00 3e 00 01 00 00 00 b0 00 40 00 00 00 00 00
40 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 40 00 38 00 02 00 00 00 00 00 00 00
01 00 00 00 05 00 00 00 00 00 00 00 00 00 00 00
00 00 40 00 00 00 00 00 00 00 40 00 00 00 00 00
c0 00 00 00 00 00 00 00 c0 00 00 00 00 00 00 00
00 10 00 00 00 00 00 00 51 e5 74 64 06 00 00 00
00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 00 00 00 00 10 00 00 00 00 00 00 00
NOP
e8 @R         # call helper (returns immediately via RET)
XOR EAX,EAX
83 c0 3c      # add eax,60 (sys_exit)
XOR EDI,EDI   # exit code 0
SYSCALL
:R
RET
EOF
run_bin "$seed" < "$tmp/all5.hex2src" > "$tmp/all5"
chmod +x "$tmp/all5"
[ "$(wc -c < "$tmp/all5")" -eq 192 ]
run_bin "$tmp/all5"
count=$((count+1))

# Symbolic mnemonic Hello World matches hex0c/hex1 output and executes.
run_bin "$seed" < hello.hexsrc > "$tmp/hello.from_hexsrc"
run_bin "$seed" < hello.hex1src > "$tmp/hello.from_hex1src"
run_bin "$seed" < hello.hex2src > "$tmp/hello"
run_bin "$tmp/hex0c" < hello.hexsrc > "$tmp/hello.expected"
cmp "$tmp/hello" "$tmp/hello.expected"
cmp "$tmp/hello.from_hexsrc" "$tmp/hello.expected"
cmp "$tmp/hello.from_hex1src" "$tmp/hello.expected"
run_bin "$tmp/hex1" < hello.hex1src > "$tmp/hello.hex1"
cmp "$tmp/hello" "$tmp/hello.hex1"
chmod +x "$tmp/hello"
run_bin "$tmp/hello" > "$tmp/out"
printf 'Hello from Diloscript bootstrap!\n' > "$tmp/expected"
cmp "$tmp/out" "$tmp/expected"
count=$((count+1))

# Verify I/O error exit status (1) using write-only stdin and read-only stdout.
# (Portable across native Linux x86-64 and qemu-x86_64 under Android bionic,
# where closed stdio fds are reopened to /dev/null before exec'd binaries start.)
status=0
run_bin "$seed" 0>/dev/null > "$tmp/out" || status=$?
[ "$status" -eq 1 ]; [ ! -s "$tmp/out" ]
count=$((count+1))
status=0
printf 'NOP' | run_bin "$seed" 1</dev/null || status=$?
[ "$status" -eq 1 ]
count=$((count+1))

[ "$count" -eq 100 ]
printf '%s/100 checks passed\n' "$count"
