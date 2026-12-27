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

# Build full bootstrap chain: hex0 -> hex0c -> hex1 -> hex2 -> hex3 -> hex4.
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
run_bin "$tmp/hex3" < hex4.hexsrc > "$tmp/hex4"
chmod +x "$tmp/hex4"

seed="$tmp/hex4"
count=0

check() {
    status=0
    run_bin "$seed" < "$tmp/input" > "$tmp/out" || status=$?
    if [ "$status" -ne "$1" ]; then
        printf 'FAIL status: expected %s got %s for input:\n' "$1" "$status" >&2
        head -c 200 "$tmp/input" >&2
        printf '\n' >&2
        exit 1
    fi
    if ! cmp "$tmp/expected" "$tmp/out"; then
        printf 'FAIL output mismatch for input:\n' >&2
        head -c 200 "$tmp/input" >&2
        printf '\n' >&2
        exit 1
    fi
    count=$((count+1))
}

# Pure shell hex-to-bytes helper (safe for NUL and high bytes across all awk/sh).
hex_bytes() {
    hb_s=$1
    while [ -n "$hb_s" ]; do
        hb_p=${hb_s%"${hb_s#??}"}
        hb_s=${hb_s#??}
        hb_o=$(printf '%03o' "0x$hb_p")
        printf "\\$hb_o"
    done
}

# Emit a 4-byte little-endian unsigned integer via shell printf.
u32_le() {
    v=$1
    b0=$((v & 255))
    b1=$(((v >> 8) & 255))
    b2=$(((v >> 16) & 255))
    b3=$(((v >> 24) & 255))
    printf "\\$(printf '%03o' "$b0")\\$(printf '%03o' "$b1")\\$(printf '%03o' "$b2")\\$(printf '%03o' "$b3")"
}

# Empty, whitespace, comments, raw hex, split nibbles and all 256 byte values.
: > "$tmp/input"; : > "$tmp/expected"; check 0
printf ' \t\r\n # only comment' > "$tmp/input"; check 0
printf '48# comment\n65 6c 6C 6f 0a' > "$tmp/input"
printf 'Hello\n' > "$tmp/expected"; check 0
printf '4# split nibble\r8' > "$tmp/input"
printf 'H' > "$tmp/expected"; check 0
: > "$tmp/input"; : > "$tmp/expected"
i=0
while [ "$i" -lt 256 ]; do
    printf '%02x ' "$i" >> "$tmp/input"
    printf "\\$(printf '%03o' "$i")" >> "$tmp/expected"
    i=$((i+1))
done
check 0

# Named labels: forward, backward, multiple refs, zero disp, adjacent, case-sensitive.
printf 'e9 @{loop_end} NOP :{loop_end} RET' > "$tmp/input"
hex_bytes 'e90100000090c3' > "$tmp/expected"; check 0
printf ':{L_1} NOP e9 @{L_1}' > "$tmp/input"
hex_bytes '90e9faffffff' > "$tmp/expected"; check 0
printf ':{a}:{A} @{a} @{A}' > "$tmp/input"
hex_bytes 'fcfffffff8ffffff' > "$tmp/expected"; check 0
printf '@{here}:{here}' > "$tmp/input"
hex_bytes '00000000' > "$tmp/expected"; check 0
printf ':{_s1} @{_s1} @{_s1} :{s_2} @{s_2}' > "$tmp/input"
hex_bytes 'fcfffffff8fffffffcffffff' > "$tmp/expected"; check 0

# Max named symbol length: 56 bytes accepted, 57 bytes rejected.
n56='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
printf ':{%s} @{%s}' "$n56" "$n56" > "$tmp/input"
hex_bytes 'fcffffff' > "$tmp/expected"; check 0
printf ':{%sa} @{%sa}' "$n56" "$n56" > "$tmp/input"
: > "$tmp/expected"; check 2

# Symbol table capacity: 256 named symbols + independent legacy :A..:Z accepted; 257th rejected.
: > "$tmp/input"
i=0
while [ "$i" -lt 256 ]; do
    printf ':{s%d}' "$i" >> "$tmp/input"
    i=$((i+1))
done
printf 'NOP :A @A @{s0} @{s255}' >> "$tmp/input"
hex_bytes '90fcfffffff7fffffff3ffffff' > "$tmp/expected"; check 0
: > "$tmp/input"
i=0
while [ "$i" -lt 257 ]; do
    printf ':{s%d}' "$i" >> "$tmp/input"
    i=$((i+1))
done
: > "$tmp/expected"; check 2

# Legacy :A..:Z compatibility.
printf ':Z @Z @Z' > "$tmp/input"
hex_bytes 'fcfffffff8ffffff' > "$tmp/expected"; check 0
printf '@Z @A :A 00 :Z' > "$tmp/input"
hex_bytes '050000000000000000' > "$tmp/expected"; check 0

# All 8 !branch instructions: forward, backward, zero-length target and legacy @A.
printf '!JMP @{f} !CALL @{f} !JZ @{f} !JNZ @{f} !JL @{f} !JLE @{f} !JG @{f} !JGE @{f} :{f}' > "$tmp/input"
hex_bytes 'e929000000e8240000000f841e0000000f85180000000f8c120000000f8e0c0000000f8f060000000f8d00000000' > "$tmp/expected"; check 0
printf ':{b} !JMP @{b} !CALL @{b} !JZ @{b} !JNZ @{b} !JL @{b} !JLE @{b} !JG @{b} !JGE @{b}' > "$tmp/input"
hex_bytes 'e9fbffffffe8f6ffffff0f84f0ffffff0f85eaffffff0f8ce4ffffff0f8edeffffff0f8fd8ffffff0f8dd2ffffff' > "$tmp/expected"; check 0
printf '!jmp @A !call @A :A !jnz @A' > "$tmp/input"
hex_bytes 'e905000000e8000000000f85faffffff' > "$tmp/expected"; check 0

# Legacy NOP, RET, SYSCALL, MOV r32,imm32 and all 64 XOR r32,r32.
printf 'NOP RET SYSCALL' > "$tmp/input"
hex_bytes '90c30f05' > "$tmp/expected"; check 0
: > "$tmp/input"; : > "$tmp/expected"
i=0
for r in EAX ECX EDX EBX ESP EBP ESI EDI; do
    printf 'MOV %s, 0x11223344\n' "$r" >> "$tmp/input"
    hex_bytes "$(printf '%02x' $((0xb8 + i)))44332211" >> "$tmp/expected"
    i=$((i+1))
done
check 0
: > "$tmp/input"; : > "$tmp/expected"
d=0
for dr in EAX ECX EDX EBX ESP EBP ESI EDI; do
    s=0
    for sr in EAX ECX EDX EBX ESP EBP ESI EDI; do
        printf 'XOR %s,%s\n' "$dr" "$sr" >> "$tmp/input"
        hex_bytes "31$(printf '%02x' $((0xc0 | (s << 3) | d)))" >> "$tmp/expected"
        s=$((s+1))
    done
    d=$((d+1))
done
check 0

# All 7 !op r32, r32 instructions across all 64 register pairs (448 encodings).
for spec in 'MOV:89' 'ADD:01' 'SUB:29' 'CMP:39' 'AND:21' 'OR:09' 'TEST:85'; do
    mn=${spec%%:*}
    op=${spec#*:}
    : > "$tmp/input"; : > "$tmp/expected"
    d=0
    for dr in EAX ECX EDX EBX ESP EBP ESI EDI; do
        s=0
        for sr in EAX ECX EDX EBX ESP EBP ESI EDI; do
            printf '!%s %s, %s\n' "$mn" "$dr" "$sr" >> "$tmp/input"
            hex_bytes "${op}$(printf '%02x' $((0xc0 | (s << 3) | d)))" >> "$tmp/expected"
            s=$((s+1))
        done
        d=$((d+1))
    done
    check 0
done

# !ADD/!SUB/!CMP r32, imm32 across all 8 registers and immediate boundaries.
for spec in 'ADD:0' 'SUB:5' 'CMP:7'; do
    mn=${spec%%:*}
    ext=${spec#*:}
    : > "$tmp/input"; : > "$tmp/expected"
    d=0
    for dr in EAX ECX EDX EBX ESP EBP ESI EDI; do
        printf '!%s %s, 0\n' "$mn" "$dr" >> "$tmp/input"
        modrm=$(printf '%02x' $((0xc0 | (ext << 3) | d)))
        hex_bytes "81${modrm}00000000" >> "$tmp/expected"
        printf '!%s %s, 0x7fffffff\n' "$mn" "$dr" >> "$tmp/input"
        hex_bytes "81${modrm}ffffff7f" >> "$tmp/expected"
        printf '!%s %s, 4294967295\n' "$mn" "$dr" >> "$tmp/input"
        hex_bytes "81${modrm}ffffffff" >> "$tmp/expected"
        d=$((d+1))
    done
    check 0
done

# Case-insensitive and leading-zero immediate forms.
printf '!add eax,00\n!sub\tedx\t,\t0X80000000\n!cmp edi,0x00000000ffffffff\n' > "$tmp/input"
hex_bytes '81c00000000081ea0000008081ffffffffff' > "$tmp/expected"; check 0

# All 64 !MOV r64, r64 combinations.
: > "$tmp/input"; : > "$tmp/expected"
d=0
for dr in RAX RCX RDX RBX RSP RBP RSI RDI; do
    s=0
    for sr in RAX RCX RDX RBX RSP RBP RSI RDI; do
        printf '!mov %s,%s\n' "$dr" "$sr" >> "$tmp/input"
        hex_bytes "4889$(printf '%02x' $((0xc0 | (s << 3) | d)))" >> "$tmp/expected"
        s=$((s+1))
    done
    d=$((d+1))
done
check 0

# All 8 !LEA r64, @{label} (forward and zero disp), !PUSH r64 and !POP r64.
: > "$tmp/input"; : > "$tmp/expected"
i=0
for r in RAX RCX RDX RBX RSP RBP RSI RDI; do
    printf '!LEA %s, @{tgt}\n' "$r" >> "$tmp/input"
    modrm=$(printf '%02x' $(((i << 3) | 5)))
    hex_bytes "488d${modrm}" >> "$tmp/expected"
    u32_le $(((7 - i) * 7)) >> "$tmp/expected"
    i=$((i+1))
done
printf ':{tgt}\n' >> "$tmp/input"
check 0

: > "$tmp/input"; : > "$tmp/expected"
i=0
for r in RAX RCX RDX RBX RSP RBP RSI RDI; do
    printf '!PUSH %s !POP %s\n' "$r" "$r" >> "$tmp/input"
    hex_bytes "$(printf '%02x%02x' $((0x50 + i)) $((0x58 + i)))" >> "$tmp/expected"
    i=$((i+1))
done
check 0

# Malformed, overflow, mixed-size, symbol and unsupported inputs (exit 2, empty stdout).
: > "$tmp/expected"
for src in \
    ':{}' '@{}' ':{1a}' '@{1a}' ':{a-b}' ':{a b}' ':{abc' '@{abc' ':{a\nb}' \
    ':{dup} :{dup}' '@{missing}' ':{a} @{A}' '0:{x}' '0@{x}' \
    ':a' '@1' ':' '@' '0:A' '0@A' '00 :A :A' '00 :A @B' \
    '!' '! ' '!123' '!NOP' '!RET' '!SYSCALL' '!XOR EAX,EAX' '!FOO' \
    '0 !JMP @A' '!JMP@A' '!JMP\n@A' '!JMP foo' '!JMP @{missing}' \
    '!JMP @{unclosed' '!JMP @a' '!JMP @A,' '!JMP @A;' \
    '!ADD' '!ADD EAX' '!ADD EAX,' '!ADD ,1' '!ADD EAX,,1' '!ADD EAX 1' \
    '!ADD EAX,4294967296' '!ADD EAX,0x100000000' '!ADD EAX,0x' '!ADD EAX,-1' \
    '!ADD EAX,+1' '!ADD EAX,0x1g' '!ADD RAX,1' '!ADD RAX,RBX' '!ADD EAX,RBX' \
    '!SUB RAX,RBX' '!SUB EAX,4294967296' '!CMP RAX,RBX' '!CMP EAX,0x100000000' \
    '!AND EAX,1' '!AND RAX,RBX' '!OR EAX,1' '!OR RAX,RBX' \
    '!TEST EAX,1' '!TEST RAX,RBX' \
    '!MOV EAX,1' '!MOV EAX,RBX' '!MOV RAX,EBX' '!MOV RAX,1' \
    '!MOV EAX,,EBX' '!MOV EAX EBX' '!MOV\nEAX,EBX' '!MOV EAX,\nEBX' \
    '!MOV#c\nEAX,EBX' '!MOV EAX,EBX;' '!MOV R8,RAX' '!MOV AX,BX' \
    '!LEA EAX,@{a} :{a}' '!LEA RAX,1' '!LEA RAX,RBX' '!LEA RAX,[RAX]' \
    '!LEA RAX @{a} :{a}' '!LEA RAX,@{missing}' '!LEA RAX,@{unclosed' \
    '!PUSH EAX' '!PUSH 1' '!PUSH R8' '!PUSH @{a} :{a}' '!PUSH RAX,RBX' \
    '!POP EAX' '!POP 1' '!POP R8' '!POP RAX,RBX' \
    '0' '00 1' '00 ?' '0x10' 'MOV EAX,4294967296' 'XOR RAX,RAX' \
    'ADD EAX,1' 'NOPX' 'MOV EAX,1 00 ?'; do
    printf '%b' "$src" > "$tmp/input"; check 2
done
printf '\000' > "$tmp/input"; check 2
printf '\377' > "$tmp/input"; check 2

# Input/output buffer boundaries: 131,072 bytes accepted, 131,073 rejected.
head -c 131072 /dev/zero | tr '\000' '0' > "$tmp/input"
head -c 65536 /dev/zero > "$tmp/expected"; check 0
printf '0' >> "$tmp/input"; : > "$tmp/expected"; check 2

# Maximum output: 65,535 "@A" + ":A" (131,072 bytes input -> 262,140 bytes output).
awk 'BEGIN { for (i = 0; i < 65535; i++) printf "@A"; printf ":A" }' > "$tmp/input"
run_bin "$seed" < "$tmp/input" > "$tmp/out"
[ "$(wc -c < "$tmp/out")" -eq 262140 ]
printf '\370\377\003\000' > "$tmp/expected"
head -c 4 "$tmp/out" | cmp "$tmp/expected" -
printf '\000\000\000\000' > "$tmp/expected"
tail -c 4 "$tmp/out" | cmp "$tmp/expected" -
count=$((count+1))

# Self-reproduction and determinism across repeated runs.
cp hex4.hexsrc "$tmp/input"
cp "$seed" "$tmp/expected"
check 0
run_bin "$seed" < sum55.hex4src > "$tmp/sum55_a"
run_bin "$seed" < sum55.hex4src > "$tmp/sum55_b"
cmp "$tmp/sum55_a" "$tmp/sum55_b"
count=$((count+1))

# Execute sum55.hex4src (subroutine call, loop 1..10, check 55, RIP-relative LEA, write, exit 0).
chmod +x "$tmp/sum55_a"
[ "$(wc -c < "$tmp/sum55_a")" -eq 296 ]
run_bin "$tmp/sum55_a" > "$tmp/out"
printf 'sum = 55\n' > "$tmp/expected"
cmp "$tmp/out" "$tmp/expected"
count=$((count+1))

# Execute hello.hex4src and verify byte-for-byte match against hex0c, hex1, hex2 and hex3.
run_bin "$seed" < hello.hex4src > "$tmp/hello4"
run_bin "$tmp/hex0c" < hello.hexsrc > "$tmp/hello0c"
run_bin "$tmp/hex1" < hello.hex1src > "$tmp/hello1"
run_bin "$tmp/hex2" < hello.hex2src > "$tmp/hello2"
run_bin "$tmp/hex3" < hello.hex3src > "$tmp/hello3"
cmp "$tmp/hello4" "$tmp/hello0c"
cmp "$tmp/hello4" "$tmp/hello1"
cmp "$tmp/hello4" "$tmp/hello2"
cmp "$tmp/hello4" "$tmp/hello3"
chmod +x "$tmp/hello4"
run_bin "$tmp/hello4" > "$tmp/out"
printf 'Hello from Diloscript bootstrap!\n' > "$tmp/expected"
cmp "$tmp/out" "$tmp/expected"
count=$((count+1))

# Execute ALU, 64-bit MOV, PUSH/POP and conditional branch integration ELF.
cat > "$tmp/alu_ctl.hex4src" <<'EOF'
7f 45 4c 46 02 01 01 00 00 00 00 00 00 00 00 00
02 00 3e 00 01 00 00 00 b0 00 40 00 00 00 00 00
40 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 40 00 38 00 02 00 00 00 00 00 00 00
01 00 00 00 05 00 00 00 00 00 00 00 00 00 00 00
00 00 40 00 00 00 00 00 00 00 40 00 00 00 00 00
5a 01 00 00 00 00 00 00 5a 01 00 00 00 00 00 00
00 10 00 00 00 00 00 00 51 e5 74 64 06 00 00 00
00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 00 00 00 00 10 00 00 00 00 00 00 00
MOV EAX, 0x0f0f0f0f
MOV ECX, 0x00ff00ff
!MOV EDX, EAX
!AND EDX, ECX
!CMP EDX, 0x000f000f
!JNZ @{fail}
!MOV EDX, EAX
!OR EDX, ECX
!CMP EDX, 0x0fff0fff
!JNZ @{fail}
!SUB EDX, EAX
!CMP EDX, 0x00f000f0
!JNZ @{fail}
!TEST EDX, EAX
!JNZ @{fail}
!JZ @{ok_jz}
!JMP @{fail}
:{ok_jz}
MOV EAX, 5
!CMP EAX, 10
!JL @{ok_jl}
!JMP @{fail}
:{ok_jl}
!JLE @{ok_jle}
!JMP @{fail}
:{ok_jle}
!CMP EAX, 5
!JGE @{ok_jge}
!JMP @{fail}
:{ok_jge}
MOV EAX, 0x12345678
!MOV RBX, RAX
!PUSH RBX
XOR EAX, EAX
!POP RAX
!CMP EAX, 0x12345678
!JNZ @{fail}
MOV EAX, 60
XOR EDI, EDI
SYSCALL
:{fail}
MOV EAX, 60
MOV EDI, 1
SYSCALL
EOF
run_bin "$seed" < "$tmp/alu_ctl.hex4src" > "$tmp/alu_ctl"
chmod +x "$tmp/alu_ctl"
[ "$(wc -c < "$tmp/alu_ctl")" -eq 346 ]
run_bin "$tmp/alu_ctl"
count=$((count+1))

# I/O errors exit 1 (0>/dev/null and 1</dev/null trigger -EBADF natively and under bionic).
status=0
run_bin "$seed" 0>/dev/null > "$tmp/out" || status=$?
[ "$status" -eq 1 ]; [ ! -s "$tmp/out" ]
count=$((count+1))
status=0
printf 'NOP' | run_bin "$seed" 1</dev/null || status=$?
[ "$status" -eq 1 ]
count=$((count+1))

[ "$count" -eq 149 ]
printf '%s/149 checks passed\n' "$count"
