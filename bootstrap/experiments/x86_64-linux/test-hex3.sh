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
run_bin "$tmp/hex2" < hex3.hexsrc > "$tmp/hex3"
chmod +x "$tmp/hex3"

seed="$tmp/hex3"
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

hex_bytes() {
    s=$1
    while [ -n "$s" ]; do
        pair=${s%"${s#??}"}
        s=${s#??}
        oct=$(printf '%03o' "0x$pair")
        printf "\\$oct"
    done
}

# Empty, whitespace, comments, raw hex and split nibbles.
: > "$tmp/input"; : > "$tmp/expected"; check 0
printf ' \t\r\n # only comment' > "$tmp/input"; check 0
printf '48# comment\n65 6c 6C 6f 0a' > "$tmp/input"
printf 'Hello\n' > "$tmp/expected"; check 0
printf '4# split nibble\r8' > "$tmp/input"
printf 'H' > "$tmp/expected"; check 0

# All 256 raw byte values.
: > "$tmp/input"; : > "$tmp/expected"
i=0
while [ "$i" -lt 256 ]; do
    printf '%02x ' "$i" >> "$tmp/input"
    octal=$(printf '%03o' "$i")
    printf "\\$octal" >> "$tmp/expected"
    i=$((i+1))
done
check 0

# Preserved hex2 instructions (case-insensitive, comments, labels).
printf 'NOP RET SYSCALL nop ret syscall' > "$tmp/input"
hex_bytes '90c30f0590c30f05' > "$tmp/expected"; check 0
printf 'NOP#c\nRET#c\rSYSCALL#c\nXOR EAX,EAX#c\nMOV EDI,1#c' > "$tmp/input"
hex_bytes '90c30f0531c0bf01000000' > "$tmp/expected"; check 0
printf 'e9 @A MOV EAX,42 NOP :A RET' > "$tmp/input"
hex_bytes 'e906000000b82a00000090c3' > "$tmp/expected"; check 0
printf ':A NOP e9 @A' > "$tmp/input"
hex_bytes '90e9faffffff' > "$tmp/expected"; check 0
printf 'MOV EAX,1:A XOR ECX,EDX:B @A @B' > "$tmp/input"
hex_bytes 'b80100000031d1fafffffff8ffffff' > "$tmp/expected"; check 0
printf ':Z @Z @Z' > "$tmp/input"
hex_bytes 'fcfffffff8ffffff' > "$tmp/expected"; check 0
printf '@Z @A :A 00 :Z' > "$tmp/input"
hex_bytes '050000000000000000' > "$tmp/expected"; check 0
printf ':A :B @A @B' > "$tmp/input"
hex_bytes 'fcfffffff8ffffff' > "$tmp/expected"; check 0
: > "$tmp/expected"; printf ':A' > "$tmp/input"; check 0

# All 8 MOV r32, imm32 registers (b8..bf) with decimal and hex immediates.
mov_idx=0
for reg in EAX ECX EDX EBX ESP EBP ESI EDI; do
    op=$(printf '%02x' $((0xb8 + mov_idx)))
    printf 'MOV %s, 0x11223344' "$reg" > "$tmp/input"
    hex_bytes "${op}44332211" > "$tmp/expected"; check 0
    mov_idx=$((mov_idx+1))
done

# MOV immediate boundary values (decimal, leading zeros, hex, mixed case).
printf 'MOV EAX, 0' > "$tmp/input"; hex_bytes 'b800000000' > "$tmp/expected"; check 0
printf 'MOV EAX, 00' > "$tmp/input"; hex_bytes 'b800000000' > "$tmp/expected"; check 0
printf 'MOV EAX, 007' > "$tmp/input"; hex_bytes 'b807000000' > "$tmp/expected"; check 0
printf 'MOV EAX, 000000000000000000042' > "$tmp/input"; hex_bytes 'b82a000000' > "$tmp/expected"; check 0
printf 'MOV EAX, 255' > "$tmp/input"; hex_bytes 'b8ff000000' > "$tmp/expected"; check 0
printf 'MOV EAX, 256' > "$tmp/input"; hex_bytes 'b800010000' > "$tmp/expected"; check 0
printf 'MOV EAX, 65535' > "$tmp/input"; hex_bytes 'b8ffff0000' > "$tmp/expected"; check 0
printf 'MOV EAX, 65536' > "$tmp/input"; hex_bytes 'b800000100' > "$tmp/expected"; check 0
printf 'MOV EAX, 2147483647' > "$tmp/input"; hex_bytes 'b8ffffff7f' > "$tmp/expected"; check 0
printf 'MOV EAX, 2147483648' > "$tmp/input"; hex_bytes 'b800000080' > "$tmp/expected"; check 0
printf 'MOV EAX, 4294967295' > "$tmp/input"; hex_bytes 'b8ffffffff' > "$tmp/expected"; check 0
printf 'MOV EAX, 00004294967295' > "$tmp/input"; hex_bytes 'b8ffffffff' > "$tmp/expected"; check 0
printf 'MOV ECX, 0x0' > "$tmp/input"; hex_bytes 'b900000000' > "$tmp/expected"; check 0
printf 'MOV EDX, 0X0' > "$tmp/input"; hex_bytes 'ba00000000' > "$tmp/expected"; check 0
printf 'MOV EBX, 0x7fffffff' > "$tmp/input"; hex_bytes 'bbffffff7f' > "$tmp/expected"; check 0
printf 'MOV ESP, 0x80000000' > "$tmp/input"; hex_bytes 'bc00000080' > "$tmp/expected"; check 0
printf 'MOV EBP, 0xDeAdBeEf' > "$tmp/input"; hex_bytes 'bdefbeadde' > "$tmp/expected"; check 0
printf 'MOV ESI, 0XFFFFFFFF' > "$tmp/input"; hex_bytes 'beffffffff' > "$tmp/expected"; check 0
printf 'MOV EDI, 0x00000000ffffffff' > "$tmp/input"; hex_bytes 'bfffffffff' > "$tmp/expected"; check 0
printf 'mov\teax\t,\t0x01020304' > "$tmp/input"; hex_bytes 'b804030201' > "$tmp/expected"; check 0
printf 'MoV eDi,33' > "$tmp/input"; hex_bytes 'bf21000000' > "$tmp/expected"; check 0

# All 64 XOR r32, r32 combinations: 0x31, 0xc0 | (src << 3) | dst.
: > "$tmp/input"; : > "$tmp/expected"
dst=0
for dreg in EAX ECX EDX EBX ESP EBP ESI EDI; do
    src=0
    for sreg in EAX ECX EDX EBX ESP EBP ESI EDI; do
        printf 'XOR %s,%s\n' "$dreg" "$sreg" >> "$tmp/input"
        modrm=$(printf '%02x' $((0xc0 | (src << 3) | dst)))
        hex_bytes "31${modrm}" >> "$tmp/expected"
        src=$((src+1))
    done
    dst=$((dst+1))
done
check 0

# Spot-check asymmetric XOR pairs individually with mixed case and whitespace.
printf 'xor eax , edi' > "$tmp/input"; hex_bytes '31f8' > "$tmp/expected"; check 0
printf 'XOR\tEDI\t,\tEAX' > "$tmp/input"; hex_bytes '31c7' > "$tmp/expected"; check 0
printf 'xOr eSp, eBp' > "$tmp/input"; hex_bytes '31ec' > "$tmp/expected"; check 0
printf 'xor ebp,esp' > "$tmp/input"; hex_bytes '31e5' > "$tmp/expected"; check 0

# Invalid inputs (must exit 2 with empty stdout).
: > "$tmp/expected"
for src in \
    '0' '00 1' '00 ?' '00 @A' '00 :A :A' '0:A' '0@A' ':' '@' ':a' '@1' ':[' '@ ' \
    '00 :A @B' '0# pending' '0 NOP' '0#c\nRET' '0 MOV EAX,1' 'f XOR EAX,ECX' \
    'NOPX' '0NOP' 'NOP0' 'RET1' 'SYSCALL2' 'XORX' 'MOVX' 'NOP_' '_NOP' 'NOPNOP' \
    'ADD' 'ADD EAX,1' 'SUB EAX,EAX' 'JMP' 'CALL' 'PUSH EAX' 'POP EAX' 'INT3' 'HLT' \
    'FOO' '0g' '0x10' 'MOVEAX,1' 'XOREAX,ECX' 'MOVQ EAX,1' \
    'MOV' 'MOV ' 'MOV EAX' 'MOV EAX,' 'MOV EAX, ' 'MOV ,1' 'MOV EAX,,1' \
    'MOV EAX 1' 'MOV EAX,1,' 'MOV EAX,1;' 'MOV EAX,1:a' \
    'MOV EAX,4294967296' 'MOV EAX,4294967297' 'MOV EAX,99999999999999999999' \
    'MOV EAX,0x100000000' 'MOV EAX,0X100000000' 'MOV EAX,0x0000000100000000' \
    'MOV EAX,0xfffffffff' 'MOV EAX,0x10000000000000000' \
    'MOV EAX,0x' 'MOV EAX,0X' 'MOV EAX,0xg' 'MOV EAX,0x1g' 'MOV EAX,0x1_0' \
    'MOV EAX,00x1' 'MOV EAX,0b10' 'MOV EAX,-1' 'MOV EAX,+1' 'MOV EAX,12a' \
    'MOV EAX,12_3' 'MOV EAX,12x' 'MOV EAX,EBX' 'MOV EAX,0x1;' 'MOV EAX,1?' \
    'MOV RAX,1' 'MOV RBX,1' 'MOV RCX,1' 'MOV RDX,1' 'MOV RSP,1' 'MOV RBP,1' \
    'MOV RSI,1' 'MOV RDI,1' 'MOV R8D,1' 'MOV R15D,1' 'MOV AX,1' 'MOV AL,1' \
    'MOV AH,1' 'MOV EIP,1' 'MOV EAX0,1' 'MOV 0,1' 'MOV FOO,1' \
    'MOV\nEAX,1' 'MOV\rEAX,1' 'MOV EAX,\n1' 'MOV EAX,\r1' \
    'MOV#c\nEAX,1' 'MOV EAX,#c\n1' 'MOV EAX,1 @Z' ':A MOV EAX,1 :A RET' \
    'MOV EAX,1 00 ?' \
    'XOR' 'XOR ' 'XOR EAX' 'XOR EAX,' 'XOR EAX, ' 'XOR ,EAX' 'XOR EAX,,EAX' \
    'XOR EAX EAX' 'XOR EAX,ECX,' 'XOR EAX,ECX;' 'XOR EAX,ECX@1' \
    'XOR RAX,RAX' 'XOR EAX,RAX' 'XOR RAX,EAX' 'XOR AX,AX' 'XOR AL,AL' \
    'XOR R8D,R8D' 'XOR EIP,EIP' 'XOR EAX,0' 'XOR 0,EAX' 'XOR EAX,EAX0' \
    'XOR EAX0,EAX' 'XOR\nEAX,ECX' 'XOR\rEAX,ECX' 'XOR EAX,\nECX' \
    'XOR EAX,\rECX' 'XOR#c\nEAX,ECX' 'XOR EAX,#c\nECX' \
    'NOP;' 'RET,' 'SYSCALL!' 'EAX,EAX' 'EAX'; do
    printf '%b' "$src" > "$tmp/input"; check 2
done
printf '\000' > "$tmp/input"; check 2
printf '\377' > "$tmp/input"; check 2

# Buffer boundaries: 65,536 accepted, 65,537 rejected.
head -c 65536 /dev/zero | tr '\000' '0' > "$tmp/input"
head -c 32768 /dev/zero > "$tmp/expected"; check 0
printf '0' >> "$tmp/input"; : > "$tmp/expected"; check 2

# Large MOV stream: 6,553 * "MOV EAX,1 " = 65,530 bytes -> 32,765 bytes output.
awk 'BEGIN { for (i = 0; i < 6553; i++) printf "MOV EAX,1 " }' > "$tmp/input"
# Use shell printf because some awk implementations truncate at NUL.
i=0
while [ "$i" -lt 6553 ]; do
    printf '\270\001\000\000\000'
    i=$((i+1))
done > "$tmp/expected"
check 0

# Maximum output size: 32,767 label refs + label at EOF = 131,068 bytes.
awk 'BEGIN { for (i = 0; i < 32767; i++) printf "@A"; printf ":A" }' > "$tmp/input"
run_bin "$seed" < "$tmp/input" > "$tmp/out"
[ "$(wc -c < "$tmp/out")" -eq 131068 ]
printf '\370\377\001\000' > "$tmp/expected"
head -c 4 "$tmp/out" | cmp "$tmp/expected" -
printf '\000\000\000\000' > "$tmp/expected"
tail -c 4 "$tmp/out" | cmp "$tmp/expected" -
count=$((count+1))

# Self-reproduction: hex3 rebuilds itself byte-for-byte from hex3.hexsrc.
cp hex3.hexsrc "$tmp/input"
cp "$seed" "$tmp/expected"
check 0

# Execute a real ELF testing MOV into all 8 registers, asymmetric XOR, NOP, CALL/RET, SYSCALL.
# Each mismatch jumps to :F (exit 1); if every check passes, exits 0.
cat > "$tmp/exec_test.hex3src" <<'EOF'
7f 45 4c 46 02 01 01 00 00 00 00 00 00 00 00 00
02 00 3e 00 01 00 00 00 b0 00 40 00 00 00 00 00
40 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 40 00 38 00 02 00 00 00 00 00 00 00
01 00 00 00 05 00 00 00 00 00 00 00 00 00 00 00
00 00 40 00 00 00 00 00 00 00 40 00 00 00 00 00
39 01 00 00 00 00 00 00 39 01 00 00 00 00 00 00
00 10 00 00 00 00 00 00 51 e5 74 64 06 00 00 00
00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 00 00 00 00 10 00 00 00 00 00 00 00
NOP
e8 @R                           # call :R (RET)
MOV EAX, 0x11223344
MOV ECX, 0x00ff00ff
XOR EAX, ECX                    # eax = 0x11dd33bb
3d bb 33 dd 11                  # cmp eax, 0x11dd33bb
0f 85 @F
MOV EDX, 0x22334455
MOV EBX, 0x0f0f0f0f
XOR EDX, EBX                    # edx = 0x2d3c4b5a
81 fa 5a 4b 3c 2d               # cmp edx, 0x2d3c4b5a
0f 85 @F
49 89 e4                        # mov r12, rsp (save stack pointer)
MOV ESP, 0x12345678
81 fc 78 56 34 12               # cmp esp, 0x12345678
4c 89 e4                        # mov rsp, r12 (restore before branch)
0f 85 @F
MOV EBP, 0x80000000
MOV ESI, 0x7fffffff
XOR EBP, ESI                    # ebp = 0xffffffff
81 fd ff ff ff ff               # cmp ebp, 0xffffffff
0f 85 @F
MOV EDI, 4294967295
XOR EDI, EBP                    # edi = 0
85 ff                           # test edi, edi
0f 85 @F
MOV EAX, 60                     # sys_exit
XOR EDI, EDI                    # status 0
SYSCALL
:F
MOV EAX, 60                     # sys_exit
MOV EDI, 1                      # status 1
SYSCALL
:R
RET
EOF
run_bin "$seed" < "$tmp/exec_test.hex3src" > "$tmp/exec_test"
chmod +x "$tmp/exec_test"
[ "$(wc -c < "$tmp/exec_test")" -eq 313 ]
run_bin "$tmp/exec_test"
count=$((count+1))

# Hello World from hex3 matches hex0c, hex1 and hex2 byte-for-byte and executes.
run_bin "$seed" < hello.hexsrc > "$tmp/hello.from_0c"
run_bin "$seed" < hello.hex1src > "$tmp/hello.from_1"
run_bin "$seed" < hello.hex2src > "$tmp/hello.from_2"
run_bin "$seed" < hello.hex3src > "$tmp/hello"
run_bin "$tmp/hex2" < hello.hex2src > "$tmp/hello.expected"
cmp "$tmp/hello" "$tmp/hello.expected"
cmp "$tmp/hello.from_0c" "$tmp/hello.expected"
cmp "$tmp/hello.from_1" "$tmp/hello.expected"
cmp "$tmp/hello.from_2" "$tmp/hello.expected"
chmod +x "$tmp/hello"
run_bin "$tmp/hello" > "$tmp/out"
printf 'Hello from Diloscript bootstrap!\n' > "$tmp/expected"
cmp "$tmp/out" "$tmp/expected"
count=$((count+1))

# I/O error handling (exit 1, empty stdout on read failure).
status=0
run_bin "$seed" 0>/dev/null > "$tmp/out" || status=$?
[ "$status" -eq 1 ]; [ ! -s "$tmp/out" ]
count=$((count+1))
status=0
printf 'MOV EAX,1' | run_bin "$seed" 1</dev/null || status=$?
[ "$status" -eq 1 ]
count=$((count+1))

[ "$count" -eq 196 ]
printf '%s/196 checks passed\n' "$count"
