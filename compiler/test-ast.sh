#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export LC_ALL=C

run_bin() {
    if [ -n "${RUNNER:-}" ]; then
        "$RUNNER" "$@"
    else
        "$@"
    fi
}

build() {
    run_bin "$dir/$1" < "$2" > "$dir/$3"
    chmod +x "$dir/$3"
}

count=0
d=bootstrap/experiments/x86_64-linux
for dir in "$tmp/first" "$tmp/second"; do
    mkdir "$dir"
    cp "$d/hex0.elf" "$dir/hex0"
    chmod +x "$dir/hex0"
    build hex0 "$d/hex0c.hex" hex0c
    build hex0c "$d/hex1.hexsrc" hex1
    build hex1 "$d/hex2.hexsrc" hex2
    build hex2 "$d/hex3.hexsrc" hex3
    build hex3 "$d/hex4.hexsrc" hex4
    build hex4 bootstrap/dilocc0/dilocc0.hex4src dilocc0
    build dilocc0 compiler/lexer.dilo lexer
    build dilocc0 compiler/parser.dilo parser
    sh compiler/ast-source.sh > "$dir/ast.dilo"
    build dilocc0 "$dir/ast.dilo" ast
done
for f in hex0c hex1 hex2 hex3 hex4 dilocc0 lexer parser ast.dilo ast; do
    cmp "$tmp/first/$f" "$tmp/second/$f"
    count=$((count+1))
done

# Check both input paths, the complete embedded token and source bytes,
# determinism across builds and the native read-back verifier.
roundtrip() {
    run_bin "$dir/lexer" < "$tmp/src" > "$tmp/tokens"
    run_bin "$dir/parser" < "$tmp/tokens" > "$tmp/out"
    [ ! -s "$tmp/out" ]
    cat "$tmp/tokens" "$tmp/src" > "$tmp/pair"
    run_bin "$dir/ast" < "$tmp/src" > "$tmp/tree" 2> "$tmp/err" || {
        cat "$tmp/err" >&2
        exit 1
    }
    [ ! -s "$tmp/err" ]
    run_bin "$tmp/first/ast" < "$tmp/pair" > "$tmp/other" 2> "$tmp/err"
    [ ! -s "$tmp/err" ]
    cmp "$tmp/tree" "$tmp/other"
    tail -c "$(wc -c < "$tmp/pair")" "$tmp/tree" | cmp "$tmp/pair" -
    run_bin "$dir/ast" < "$tmp/tree" > "$tmp/out" 2> "$tmp/err"
    [ ! -s "$tmp/out" ]
    [ ! -s "$tmp/err" ]
    count=$((count+1))
}

for f in examples/*.dilo bootstrap/dilocc0/*.dilo compiler/*.dilo "$dir/ast.dilo"; do
    cp "$f" "$tmp/src"
    roundtrip
done

# Exact DLA1 for an empty body. The block is anchored at the 'end' token.
u32() {
    v=$1
    for byte_index in 1 2 3 4; do
        printf "\\$(printf '%03o' "$((v%256))")"
        v=$((v/256))
    done
}

printf %s 'unit x; entry m returns T end' > "$tmp/src"
roundtrip
{
    printf DLA1
    u32 1; u32 8; u32 "$(wc -c < "$tmp/src")"
    for v32 in 8 1 2 0   2 0 3 0   9 4 5 2   8 6 7 3 \
               7 6 7 3  10 7 7 5   5 3 8 2   1 0 8 0; do
        u32 "$v32"
    done
    cat "$tmp/pair"
} > "$tmp/expected"
cmp "$tmp/expected" "$tmp/tree"
count=$((count+1))

# Decode small fixtures independently as a stack of completed subtrees.
# Leaf spelling comes from the token range in the embedded source.
shape() {
    od -An -tu1 -v "$tmp/tree" | awk '
    function word(p) {
        return b[p]+256*b[p+1]+65536*b[p+2]+16777216*b[p+3]
    }
    { for (i=1; i<=NF; i++) b[len++]=$i }
    END {
        split("program unit access routine entry param type path name block bind vary assign give when while discard call group int text true false neg not", tag)
        split("== != < <= > >= + - * / %", op)
        n=word(8); t=16+16*n; src=len-word(12)
        if (t+16+32*word(t+8)+word(t+12)!=src) exit 1
        for (i=0; i<n; i++) {
            r=16+i*16; k=word(r); p=word(r+4); q=word(r+8); base=word(r+12)
            list=""
            while (top>0 && root[top]>=base) {
                list=value[top] (list=="" ? "" : ",") list
                top--
            }
            if (k==8 || k==9 || k==20 || k==21) {
                lo=t+16+32*p; hi=t+16+32*(q-1)
                for (j=word(lo+12); j<word(hi+12)+word(hi+16); j++)
                    list=list sprintf("%c", b[src+j])
            }
            root[++top]=i
            value[top]=(k>=43 ? op[k-42] : tag[k]) "(" list ")"
        }
        if (top!=1) exit 1
        print value[1]
    }'
}

tree_is() {
    printf %s "$1" > "$tmp/src"
    roundtrip
    got=$(shape)
    if [ "$got" != "$2" ]; then
        printf 'Expected %s\nGot      %s\n' "$2" "$got" >&2
        exit 1
    fi
}

expr_is() {
    tree_is "unit u; entry m returns T give $1; end" \
        "program(unit(path(u)),entry(name(m),type(path(T)),block(give($2))))"
}

expr_is '1+2*3-4/5%6' '-(+(int(1),*(int(2),int(3))),%(/(int(4),int(5)),int(6)))'
expr_is 'a==b<c+d*e!=f' '!=(==(path(a),<(path(b),+(path(c),*(path(d),path(e))))),path(f))'
expr_is 'a<=b>c>=d' '>=(>(<=(path(a),path(b)),path(c)),path(d))'
expr_is '10-3-2' '-(-(int(10),int(3)),int(2))'
expr_is 'not -(-x+1)*2' '*(not(neg(group(+(neg(path(x)),int(1))))),int(2))'
expr_is 'f(g(),obj.x,h.i(true,false))' 'call(path(f),call(path(g)),path(obj.x),call(path(h.i),true(),false()))'
expr_is '-0009223372036854775808' 'neg(int(0009223372036854775808))'
expr_is '"a\n\t\"\\"' 'text("a\n\t\"\\")'
tree_is 'unit net.app; access io.read("dir"); access stdout.write; routine f(x of M.K<A,V<B>>,y of text) returns T give x; end routine g() returns void give; end' \
    'program(unit(path(net.app)),access(path(io.read),text("dir")),access(path(stdout.write)),routine(name(f),param(name(x),type(path(M.K),type(path(A)),type(path(V),type(path(B))))),param(name(y),type(path(text))),type(path(T)),block(give(path(x)))),routine(name(g),type(path(void)),block(give())))'
tree_is 'unit u; entry m returns T bind x of T=0; vary y of T=x; while true do when false then y=f(x); otherwise log(y); end end when x then end give; end' \
    'program(unit(path(u)),entry(name(m),type(path(T)),block(bind(name(x),type(path(T)),int(0)),vary(name(y),type(path(T)),path(x)),while(true(),block(when(false(),block(assign(name(y),call(path(f),path(x)))),block(discard(call(path(log),path(y))))))),when(path(x),block()),give())))'
tree_is 'unit u; entry m returns T when true then otherwise end end' \
    'program(unit(path(u)),entry(name(m),type(path(T)),block(when(true(),block(),block()))))'
tree_is 'unit u; routine f() returns void f(); end entry m returns i32 stdout.write(bytes.freeze(b)); give f(); end' \
    'program(unit(path(u)),routine(name(f),type(path(void)),block(discard(call(path(f))))),entry(name(m),type(path(i32)),block(discard(call(path(stdout.write),call(path(bytes.freeze),path(b)))),give(call(path(f))))))'

# Built-ins have ordinary call nodes, with access and type checking deferred.
cat > "$tmp/src" <<'DILO'
unit io;
access stdin.read;
access stdout.write;
access stderr.write;
entry run returns i32
    bind src of text = stdin.read_all(65536);
    bind b of bytes = bytes.alloc(42);
    bytes.push_u8(b,text.byte_at(src,0));
    bytes.push_u32_le(b,text.len(src));
    bytes.push_slice(b,text.slice(src,0,1));
    bytes.patch_u32_le(b,1,bytes.cap(b)-bytes.len(b));
    log(bytes.byte_at(b,0));
    stderr.write("ok");
    stdout.write(bytes.freeze(b));
    give 0;
end
DILO
roundtrip
shape > "$tmp/shape"
for op in stdin.read_all bytes.alloc bytes.push_u8 text.byte_at bytes.push_u32_le \
    text.len bytes.push_slice text.slice bytes.patch_u32_le bytes.cap bytes.len \
    bytes.byte_at stderr.write stdout.write bytes.freeze; do
    grep -Fq "call(path($op)," "$tmp/shape"
done

# Same-width identifier changes must survive the round trip even though
# DLT1 omits their spelling. Preserve trivia, byte columns and raw strings.
printf ' // head\r\nunit\tExample;\rentry abc returns T\n give "a\\n\303\251"; end // tail\r\n' > "$tmp/src"
roundtrip
cp "$tmp/tokens" "$tmp/prior"
cp "$tmp/tree" "$tmp/original"
sed 's/abc/xyz/' "$tmp/src" > "$tmp/renamed"
cp "$tmp/renamed" "$tmp/src"
roundtrip
cmp "$tmp/prior" "$tmp/tokens"
if cmp -s "$tmp/tree" "$tmp/original"; then exit 1; fi
shape | grep -Fq 'entry(name(xyz),'

reject() {
    rc=0
    run_bin "$dir/ast" < "$tmp/bad" > "$tmp/out" 2> "$tmp/err" || rc=$?
    if [ "$rc" -ne 2 ] || [ -s "$tmp/out" ] || ! grep -Fq "$1" "$tmp/err"; then
        printf 'Expected rejection "%s", got status %s and "%s"\n' "$1" "$rc" "$(cat "$tmp/err")" >&2
        exit 1
    fi
    count=$((count+1))
}

bad_source() {
    printf %s "$1" > "$tmp/bad"
    reject "$2"
}

bad_source '' "1:1: error: expected 'unit'"
bad_source 'unit a;' 'expected routine or entry'
bad_source 'unit a; entry m returns T routine nested() returns T end end' 'expected statement'
bad_source 'unit a; routine f() returns T entry m returns T end end' 'expected statement'
bad_source 'unit a; entry m returns T f(,); end' 'expected expression'
bad_source 'unit a; entry m returns T x.y=1; end' "expected '('"
bad_source 'unit a; entry m returns T give "abc' 'unterminated'
bad_source 'unit a; entry m returns T give 1;' 'expected statement'
bad_source 'unit a; entry m returns T end routine f() returns T end' 'expected end of input'
printf 'unit a;\r\nentry m returns T\r\n give 1 + ; end' > "$tmp/src"
run_bin "$dir/lexer" < "$tmp/src" > "$tmp/tokens"
cat "$tmp/tokens" "$tmp/src" > "$tmp/bad"
reject '3:11: error: expected expression'

mutate() {
    cp "$tmp/good" "$tmp/bad"
    u32 "$2" | dd of="$tmp/bad" bs=1 seek="$1" conv=notrunc 2>/dev/null
    reject "$3"
}

truncate_at() {
    head -c "$1" "$tmp/good" > "$tmp/bad"
    reject "$2"
}

# DLT1 header, source extent, pool, EOF and record fields. A valid
# record with the wrong value or operator must also fail re-lexing.
printf %s 'unit x; entry m returns T give 1+"a"; end' > "$tmp/src"
roundtrip
cp "$tmp/pair" "$tmp/good"
length=$(wc -c < "$tmp/tokens")
truncate_at 4 'truncated DLT1 header'
truncate_at 15 'truncated DLT1 header'
truncate_at 16 'truncated DLT1 stream'
truncate_at "$((length-1))" 'truncated DLT1 stream'
truncate_at "$length" 'source length'
truncate_at "$(($(wc -c < "$tmp/good")-1))" 'source length'
cat "$tmp/good" "$tmp/src" > "$tmp/bad"
reject 'source length'
mutate 4 2 'invalid DLT1'
mutate 8 0 'invalid DLT1'
mutate 8 4294967295 'truncated DLT1'
mutate 12 4294967295 'truncated DLT1'
for off in 0 4 8 12 16 20 24 28; do
    mutate "$((16+off))" 4294967295 'invalid DLT1'
done
mutate "$((16+13*32))" 1 'invalid DLT1'
mutate "$((16+10*32+24))" 1 'invalid DLT1'
mutate "$((16+8*32+24))" 2 'DLT1 does not match source'
mutate "$((16+9*32))" 18 'DLT1 does not match source'
cp "$tmp/good" "$tmp/bad"
printf b | dd of="$tmp/bad" bs=1 seek="$((length-1))" conv=notrunc 2>/dev/null
reject 'DLT1 does not match source'
sed 's/unit/vary/' "$tmp/src" > "$tmp/changed"
cat "$tmp/tokens" "$tmp/changed" > "$tmp/bad"
reject 'DLT1 does not match source'

# DLA1 header, missing sections, corrupt embedded tokens and source,
# unknown kinds, reversed spans, overlaps and invalid subtree links.
# Minimal golden tree above has 8 nodes and 9 token records.
cp "$tmp/expected" "$tmp/good"
truncate_at 4 'truncated DLA1 header'
truncate_at 15 'truncated DLA1 header'
truncate_at 143 'truncated DLA1 nodes'
truncate_at 144 'truncated DLT1 header'
truncate_at 160 'truncated DLT1 stream'
truncate_at "$(($(wc -c < "$tmp/good")-1))" 'source length'
mutate 4 0 'invalid DLA1 version'
mutate 8 0 'missing DLA1 root'
mutate 8 16385 'node limit'
mutate 8 4294967295 'node limit'
mutate 12 65537 'DLA1 source length'
mutate 144 0 'invalid DLT1'
mutate 160 0 'invalid DLT1'
bad_node() {
    mutate "$((16+16*$1+$2))" "$3" 'invalid DLA1 node'
}
bad_node 0 0 999
bad_node 0 4 2
bad_node 0 4 3
bad_node 0 8 4294967295
bad_node 0 12 1
bad_node 1 8 5
bad_node 2 4 2
bad_node 4 12 4
bad_node 5 12 4294967295
bad_node 6 12 4
bad_node 6 12 1
bad_node 7 12 2
bad_node 7 0 10
# These have legal arity and bounds, but contradict the grammar/source.
mutate "$((16+16*2))" 8 'tree does not match source'
mutate "$((16+16*1+8))" 2 'tree does not match source'
mutate "$((16+16*6))" 4 'tree does not match source'

# Exercise the exact recursion boundaries and the first forbidden depth.
nested() {
    awk -v before="$1" -v left="$2" -v middle="$3" -v right="$4" -v after="$5" -v n="$6" '
        BEGIN {
            printf "unit x; entry m returns %s",before
            for (i=0;i<n;i++) printf "%s",left
            printf "%s",middle
            for (i=0;i<n;i++) printf "%s",right
            printf "%s end",after
        }' > "$tmp/src"
}

boundary() {
    nested "$1" "$2" "$3" "$4" "$5" "$6"
    roundtrip
    nested "$1" "$2" "$3" "$4" "$5" "$(($6+1))"
    cp "$tmp/src" "$tmp/bad"
    reject "$7 nesting too deep"
}

boundary 'T give ' '(' 0 ')' ';' 48 expression
boundary 'T give ' '-' 0 '' ';' 48 expression
boundary 'T give ' 'f(' 0 ')' ';' 24 expression
boundary '' 'T<' T '>' '' 48 type
boundary 'T ' 'while true do ' 'give;' ' end' '' 48 block

# Full token table and a left spine of 8,186 additions. Verify and
# reparse without a recursion frame per binary node.
nested 'T give ' '1+' 1 '' ';' 8186
roundtrip
u32 16382 > "$tmp/n"
dd if="$tmp/tree" bs=1 skip=8 count=4 2>/dev/null | cmp "$tmp/n" -
nested 'T give -' '1+' 1 '' ';' 8186
cp "$tmp/src" "$tmp/bad"
reject 'too many tokens'

# Full source with a large string, including decoded bytes in DLT1.
printf %s 'unit x; entry m returns T give "' > "$tmp/src"
printf %s '"; end' > "$tmp/suffix"
pad=$((65536-$(wc -c < "$tmp/src")-$(wc -c < "$tmp/suffix")))
head -c "$pad" /dev/zero | tr '\000' a >> "$tmp/src"
cat "$tmp/suffix" >> "$tmp/src"
roundtrip
cp "$tmp/src" "$tmp/bad"; printf ' ' >> "$tmp/bad"
reject 'source exceeds 65536 bytes'
head -c 1048577 /dev/zero > "$tmp/bad"
rc=0
run_bin "$dir/ast" < "$tmp/bad" > "$tmp/out" || rc=$?
[ "$rc" -eq 6 ]
[ ! -s "$tmp/out" ]
count=$((count+1))

printf 'All %s AST checks passed.\n' "$count"
