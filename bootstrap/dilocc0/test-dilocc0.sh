#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

run_bin() {
    if [ -n "${RUNNER:-}" ]; then
        "$RUNNER" "$@"
    else
        "$@"
    fi
}

# Reproducible build from committed hex0.elf through all stages to dilocc0.
cp bootstrap/experiments/x86_64-linux/hex0.elf "$tmp/hex0"
chmod +x "$tmp/hex0"
run_bin "$tmp/hex0" < bootstrap/experiments/x86_64-linux/hex0c.hex > "$tmp/hex0c"
chmod +x "$tmp/hex0c"
run_bin "$tmp/hex0c" < bootstrap/experiments/x86_64-linux/hex1.hexsrc > "$tmp/hex1"
chmod +x "$tmp/hex1"
run_bin "$tmp/hex1" < bootstrap/experiments/x86_64-linux/hex2.hexsrc > "$tmp/hex2"
chmod +x "$tmp/hex2"
run_bin "$tmp/hex2" < bootstrap/experiments/x86_64-linux/hex3.hexsrc > "$tmp/hex3"
chmod +x "$tmp/hex3"
run_bin "$tmp/hex3" < bootstrap/experiments/x86_64-linux/hex4.hexsrc > "$tmp/hex4"
chmod +x "$tmp/hex4"
run_bin "$tmp/hex4" < bootstrap/dilocc0/dilocc0.hex4src > "$tmp/dilocc0"
chmod +x "$tmp/dilocc0"

cc="$tmp/dilocc0"
count=0

# compile_and_run <expected_exit> <expected_stdout_file>
compile_and_run() {
    exp_rc=$1
    exp_out=$2
    run_bin "$cc" < "$tmp/src.dilo" > "$tmp/prog" 2> "$tmp/err"
    [ ! -s "$tmp/err" ]
    chmod +x "$tmp/prog"
    rc=0
    run_bin "$tmp/prog" > "$tmp/out" || rc=$?
    if [ "$rc" -ne "$exp_rc" ]; then
        printf 'FAIL run rc: expected %s got %s for:\n' "$exp_rc" "$rc" >&2
        cat "$tmp/src.dilo" >&2
        exit 1
    fi
    if ! cmp "$exp_out" "$tmp/out"; then
        printf 'FAIL stdout mismatch for:\n' >&2
        cat "$tmp/src.dilo" >&2
        exit 1
    fi
    count=$((count+1))
}

# expect_err <expected_exit> <substring_in_stderr>
expect_err() {
    exp_rc=$1
    needle=$2
    rc=0
    run_bin "$cc" < "$tmp/src.dilo" > "$tmp/prog" 2> "$tmp/err" || rc=$?
    if [ "$rc" -ne "$exp_rc" ]; then
        printf 'FAIL compile rc: expected %s got %s (stderr=%s) for:\n' "$exp_rc" "$rc" "$(cat "$tmp/err")" >&2
        cat "$tmp/src.dilo" >&2
        exit 1
    fi
    if [ -s "$tmp/prog" ]; then
        printf 'FAIL non-empty stdout on compile error for:\n' >&2
        cat "$tmp/src.dilo" >&2
        exit 1
    fi
    if ! grep -qF "$needle" "$tmp/err"; then
        printf 'FAIL stderr missing %s (got: %s)\n' "$needle" "$(cat "$tmp/err")" >&2
        exit 1
    fi
    count=$((count+1))
}

# 1. Unmodified repository example: examples/hello.dilo.
cp examples/hello.dilo "$tmp/src.dilo"
printf 'Hello, world!\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# 2. Determinism: compiling hello.dilo twice produces byte-identical output.
run_bin "$cc" < examples/hello.dilo > "$tmp/hello_a"
run_bin "$cc" < examples/hello.dilo > "$tmp/hello_b"
cmp "$tmp/hello_a" "$tmp/hello_b"
count=$((count+1))

# 3. Different unit/entry names, comments (incl. trailing comment w/o NL), escapes, empty write, exit status.
printf 'unit app.demo_1;\naccess stdout.write;\n// line comment\nentry run_it returns i32\n  stdout.write("");\n  stdout.write("A\\tB\\n");\n  stdout.write("\\"C\\\\D\\r\\n");\n  give 42;\nend // eof' > "$tmp/src.dilo"
printf 'A\tB\n"C\\D\r\n' > "$tmp/expected"
compile_and_run 42 "$tmp/expected"

# 4. No access declaration allowed when stdout.write is not called.
cat > "$tmp/src.dilo" <<'EOF'
unit quiet;
entry main returns i32
    give 7;
end
EOF
: > "$tmp/expected"
compile_and_run 7 "$tmp/expected"

# 5. Low 8 bits of i32 return value exposed as Linux process exit status (256 -> 0, 257 -> 1, -1 -> 255).
for spec in '256:0' '257:1' '-1:255' '2147483647:255'; do
    expr=${spec%%:*}
    want=${spec#*:}
    printf 'unit exit_bits;\nentry main returns i32 give %s; end\n' "$expr" > "$tmp/src.dilo"
    compile_and_run "$want" "$tmp/expected"
done

# 6. bind, vary, assignment, precedence, left-associativity, unary minus and parentheses.
cat > "$tmp/src.dilo" <<'EOF'
unit arith;
access stdout.write;
entry main returns i32
    bind a of i32 = 2 + 3 * 4;
    vary b of i32 = (2 + 3) * 4 - 1;
    b = b - a + (-2);
    vary c of i32 = 10 - 3 - 2;
    c = c * 2;
    bind d of i32 = --5;
    when a == 14 then stdout.write("a"); end
    when b == 3 then stdout.write("b"); end
    when c == 10 then stdout.write("c"); end
    when d == 5 then stdout.write("d"); end
    give a + b + c + d;
end
EOF
printf 'abcd' > "$tmp/expected"
compile_and_run 32 "$tmp/expected"

# 7. All six integer comparisons (true and false paths), true/false literals, not, nested when/otherwise.
cat > "$tmp/src.dilo" <<'EOF'
unit conds;
access stdout.write;
entry main returns i32
    bind x of i32 = 5;
    bind y of i32 = 10;
    bind z of i32 = 5;
    when x == z then stdout.write("1"); otherwise stdout.write("X"); end
    when x == y then stdout.write("X"); otherwise stdout.write("2"); end
    when x != y then stdout.write("3"); otherwise stdout.write("X"); end
    when x != z then stdout.write("X"); otherwise stdout.write("4"); end
    when x < y then stdout.write("5"); otherwise stdout.write("X"); end
    when x < z then stdout.write("X"); otherwise stdout.write("6"); end
    when x <= z then stdout.write("7"); otherwise stdout.write("X"); end
    when y <= x then stdout.write("X"); otherwise stdout.write("8"); end
    when y > x then stdout.write("9"); otherwise stdout.write("X"); end
    when x > z then stdout.write("X"); otherwise stdout.write("A"); end
    when y >= x then stdout.write("B"); otherwise stdout.write("X"); end
    when x >= y then stdout.write("X"); otherwise stdout.write("C"); end
    when -1 < 0 then stdout.write("D"); otherwise stdout.write("X"); end
    when true then stdout.write("E"); otherwise stdout.write("X"); end
    when false then stdout.write("X"); otherwise stdout.write("F"); end
    when not false then stdout.write("G"); otherwise stdout.write("X"); end
    when not (x == y) then
        when x < y then
            give 0;
        otherwise
            give 91;
        end
    otherwise
        give 92;
    end
end
EOF
printf '123456789ABCDEFG' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Equality compares the results of two comparisons. Keep i64 context
# for the small literal on the right of an i64 comparison or equality.
cat > "$tmp/src.dilo" <<'EOF'
unit precedence;
routine check(n of i64) returns bool
    give n == -1 == n > -2;
end
entry main returns i32
    bind a of bool = 2 < 3 == 4 < 5;
    bind b of bool = false != -2 < -1;
    bind n of i64 = -1;
    when not a then give 1; end
    when not b then give 2; end
    when true != n >= -1 then give 3; end
    when check(n) then give 42; end
    give 4;
end
EOF
: > "$tmp/expected"
compile_and_run 42 "$tmp/expected"

# 8. Exactly 64 local variables accepted; 65th rejected.
{
    printf 'unit vars64;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 64 ]; do
        printf '  bind v%d of i32 = %d;\n' "$i" "$i"
        i=$((i+1))
    done
    printf '  give v0 + v63;\nend\n'
} > "$tmp/src.dilo"
: > "$tmp/expected"
compile_and_run 63 "$tmp/expected"

{
    printf 'unit vars65;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 65 ]; do
        printf '  bind v%d of i32 = %d;\n' "$i" "$i"
        i=$((i+1))
    done
    printf '  give 0;\nend\n'
} > "$tmp/src.dilo"
expect_err 2 'too many variables'

# 9. Compiled binary reports write error with exit status 1.
run_bin "$cc" < examples/hello.dilo > "$tmp/hello_err"
chmod +x "$tmp/hello_err"
rc=0
run_bin "$tmp/hello_err" 1</dev/null || rc=$?
[ "$rc" -eq 1 ]
count=$((count+1))

# 10. Negative semantic, access, type, lexical and syntax checks (empty stdout, stderr diagnostic, exit 2).
printf 'unit no_acc;\nentry main returns i32\n  stdout.write("hi");\n  give 0;\nend\n' > "$tmp/src.dilo"
expect_err 2 '3:10: error: undeclared access stdout.write'

printf 'unit bad_acc;\naccess network.send;\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'unsupported access declaration'

printf 'unit dup_acc;\naccess stdout.write;\naccess stdout.write;\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'duplicate access declaration'

printf 'unit bad_call;\naccess stdout.write;\nentry main returns i32\n  stderr.write("x");\n  give 0;\nend\n' > "$tmp/src.dilo"
expect_err 2 'undeclared access stderr.write'

printf 'unit bad_call2;\naccess stdout.write;\nentry main returns i32\n  network.send("x");\n  give 0;\nend\n' > "$tmp/src.dilo"
expect_err 2 'unsupported call'

printf 'unit bad_ret;\nentry main returns i64 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'entry must return i32'

printf 'unit bad_ret_bool;\nentry main returns bool give true; end\n' > "$tmp/src.dilo"
expect_err 2 'entry must return i32'

printf 'unit bad_ret_text;\nentry main returns text give "x"; end\n' > "$tmp/src.dilo"
expect_err 2 'entry must return i32'

printf 'unit bad_ret_void;\nentry main returns void give; end\n' > "$tmp/src.dilo"
expect_err 2 'entry must return i32'

printf 'unit bad_bind_type;\nentry main returns i32 bind x of unknown = 1; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'unsupported type'

printf 'unit immut;\nentry main returns i32 bind x of i32 = 1; x = 2; give x; end\n' > "$tmp/src.dilo"
expect_err 2 'cannot assign to immutable binding'

printf 'unit dup_var;\nentry main returns i32 bind x of i32 = 1; vary x of i32 = 2; give x; end\n' > "$tmp/src.dilo"
expect_err 2 'duplicate variable declaration'

printf 'unit self_ref;\nentry main returns i32 bind x of i32 = x; give x; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared variable'

printf 'unit undef_var;\nentry main returns i32 give y; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared variable'

printf 'unit undef_assign;\nentry main returns i32 y = 1; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared variable'

printf 'unit cond_i32;\nentry main returns i32 when 1 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected bool'

printf 'unit bind_bool;\nentry main returns i32 bind x of i32 = 1 < 2; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'

printf 'unit give_bool;\nentry main returns i32 give true; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'

printf 'unit neg_bool;\nentry main returns i32 when -true then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected integer'

printf 'unit not_i32;\nentry main returns i32 when not 1 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected bool'

printf 'unit cmp_chain;\nentry main returns i32 when 1 == 2 == 3 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected bool'

printf 'unit no_give;\nentry main returns i32 bind x of i32 = 1; end\n' > "$tmp/src.dilo"
expect_err 2 'missing give statement'

printf 'unit partial_give;\nentry main returns i32 when 1 == 1 then give 0; end end\n' > "$tmp/src.dilo"
expect_err 2 'missing give statement'

printf 'unit partial_else;\nentry main returns i32 when 1 == 1 then give 0; otherwise end end\n' > "$tmp/src.dilo"
expect_err 2 'missing give statement'

printf 'unit no_entry;\n' > "$tmp/src.dilo"
expect_err 2 'missing entry point'

printf 'unit bad_end;\nentry main returns i32 give 0;\n' > "$tmp/src.dilo"
expect_err 2 'unexpected or unsupported statement'

printf 'unit bad_when;\nentry main returns i32 when 1 == 1 then give 0;\n' > "$tmp/src.dilo"
expect_err 2 'unexpected or unsupported statement'

printf 'unit div_op;\nentry main returns i32 give 10 / 2; end\n' > "$tmp/src.dilo"
: > "$tmp/expected"
compile_and_run 5 "$tmp/expected"

printf 'unit mod_op;\nentry main returns i32 give 10 %% 3; end\n' > "$tmp/src.dilo"
compile_and_run 1 "$tmp/expected"

printf 'unit trailing;\nentry main returns i32 give 0; end extra\n' > "$tmp/src.dilo"
expect_err 2 'unexpected trailing token'

printf 'unit int_ovf;\nentry main returns i32 give 2147483648; end\n' > "$tmp/src.dilo"
expect_err 2 'integer literal out of i32 range'

printf 'unit bad_int;\nentry main returns i32 give 12abc; end\n' > "$tmp/src.dilo"
expect_err 2 'malformed integer literal'

printf 'unit bad_str;\naccess stdout.write;\nentry main returns i32 stdout.write("unterminated\n"); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'unterminated or invalid string literal'

printf 'unit bad_esc;\naccess stdout.write;\nentry main returns i32 stdout.write("\\x"); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'invalid escape sequence'

printf 'unit bad_char;\nentry main returns i32 give @; end\n' > "$tmp/src.dilo"
expect_err 2 'unexpected character'

printf 'unit bad_bang;\nentry main returns i32 give !; end\n' > "$tmp/src.dilo"
expect_err 2 'unexpected character'

printf 'unit id_big;\nentry %s returns i32 give 0; end\n' 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' > "$tmp/src.dilo"
expect_err 2 'identifier exceeds 48 bytes'

# Missing unit keyword / empty input / NUL byte / CRLF support.
: > "$tmp/src.dilo"
expect_err 2 "expected 'unit'"

printf 'unit nul;\000\n' > "$tmp/src.dilo"
expect_err 2 'unexpected character'

printf 'unit crlf;\r\naccess stdout.write;\r\nentry main returns i32\r\n  stdout.write("ok\\n");\r\n  give 0;\r\nend\r\n' > "$tmp/src.dilo"
printf 'ok\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# examples/square.dilo now compiles and executes unchanged.
cp examples/square.dilo "$tmp/src.dilo"
: > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# examples/filter.dilo and examples/reject-network.dilo are routine-only (no entry point).
cp examples/filter.dilo "$tmp/src.dilo"
expect_err 2 'missing entry point'

cp examples/reject-network.dilo "$tmp/src.dilo"
expect_err 2 'missing entry point'

# With an entry harness, reject-network.dilo parses 'returns void' and rejects network.send.
{
    cat examples/reject-network.dilo
    printf '\nentry main returns i32 sync(); give 0; end\n'
} > "$tmp/src.dilo"
expect_err 2 'unsupported call'

# reject-secret.dilo uses unsupported generic Secret<text>.
cp examples/reject-secret.dilo "$tmp/src.dilo"
expect_err 2 'unsupported type'

# Input size boundary: > 65,536 bytes rejected.
head -c 65537 /dev/zero | tr '\000' ' ' > "$tmp/src.dilo"
expect_err 2 'input exceeds 65536 bytes'

# The first high-bit byte must fail at its own byte column, including
# after a completed token. The UTF-8 literal tests below accept the same bytes.
printf 'unit x;\r\nentry main returns i32\r\n  give caf\303\251; end' > "$tmp/src.dilo"
expect_err 2 '3:11: error: unexpected character'
printf 'unit x;\nentry main returns i32\n  give 9\200; end' > "$tmp/src.dilo"
expect_err 2 '3:9: error: unexpected character'

# Fill the token table without filling the code buffer. 11 + 2*8186
# source tokens leave exactly one slot for EOF.
awk 'BEGIN {
    printf "unit a"
    for (i=0; i<8186; i++) printf ".b"
    print "; entry main returns i32 give 42; end"
}' > "$tmp/full"
cp "$tmp/full" "$tmp/src.dilo"
: > "$tmp/empty"
compile_and_run 42 "$tmp/empty"
sed 's/give 42/give -42/' "$tmp/full" > "$tmp/src.dilo"
expect_err 2 'too many tokens, max 16383'

# 10b. Lexical scope and definite-initialization regression tests.
# Exact reported bug: binding inside conditional branch must not leak after 'end'.
cat > "$tmp/src.dilo" <<'EOF'
unit scope;
entry main returns i32
    when false then
        bind x of i32 = 7;
    end
    give x;
end
EOF
expect_err 2 '6:10: error: undeclared variable'

# Even under constant true, a branch-local binding ends at 'end'.
printf 'unit s_true;\nentry main returns i32\n  when true then\n    bind x of i32 = 7;\n  end\n  give x;\nend\n' > "$tmp/src.dilo"
expect_err 2 '6:8: error: undeclared variable'

# Assignment to out-of-scope variable rejected.
printf 'unit s_assign;\nentry main returns i32\n  when false then\n    vary x of i32 = 7;\n  end\n  x = 9;\n  give 0;\nend\n' > "$tmp/src.dilo"
expect_err 2 '6:3: error: undeclared variable'

# Sibling branch isolation (then -> otherwise) for reads and assignments.
printf 'unit s_sib_r;\nentry main returns i32\n  when false then\n    bind x of i32 = 7;\n  otherwise\n    give x;\n  end\n  give 0;\nend\n' > "$tmp/src.dilo"
expect_err 2 '6:10: error: undeclared variable'

printf 'unit s_sib_w;\nentry main returns i32\n  when true then\n    vary x of i32 = 7;\n  otherwise\n    x = 9;\n  end\n  give 0;\nend\n' > "$tmp/src.dilo"
expect_err 2 '6:5: error: undeclared variable'

# Sequential sibling when-blocks do not share bindings.
printf 'unit s_seq;\nentry main returns i32\n  when true then bind x of i32 = 1; end\n  when true then give x; end\n  give 0;\nend\n' > "$tmp/src.dilo"
expect_err 2 '4:23: error: undeclared variable'

# Early give inside branch still restores scope at branch exit.
printf 'unit s_early1;\nentry main returns i32\n  when false then\n    give 1;\n    bind x of i32 = 7;\n  end\n  give x;\nend\n' > "$tmp/src.dilo"
expect_err 2 '7:8: error: undeclared variable'

printf 'unit s_early2;\nentry main returns i32\n  when false then\n    bind x of i32 = 7;\n    give 1;\n  end\n  give x;\nend\n' > "$tmp/src.dilo"
expect_err 2 '7:8: error: undeclared variable'

# Self-referential initializer after an exited branch with same name must fail.
printf 'unit s_self;\nentry main returns i32\n  when true then bind x of i32 = 1; end\n  bind x of i32 = x;\n  give 0;\nend\n' > "$tmp/src.dilo"
expect_err 2 '4:19: error: undeclared variable'

# Nested branch cannot mutate an outer immutable bind or shadow an outer name.
printf 'unit s_immut;\nentry main returns i32\n  bind x of i32 = 1;\n  when true then x = 2; end\n  give x;\nend\n' > "$tmp/src.dilo"
expect_err 2 '4:18: error: cannot assign to immutable binding'

printf 'unit s_shadow1;\nentry main returns i32\n  bind x of i32 = 1;\n  when true then bind x of i32 = 2; end\n  give x;\nend\n' > "$tmp/src.dilo"
expect_err 2 '4:23: error: duplicate variable declaration'

printf 'unit s_shadow2;\nentry main returns i32\n  vary x of i32 = 1;\n  when true then vary x of i32 = 2; end\n  give x;\nend\n' > "$tmp/src.dilo"
expect_err 2 '4:23: error: duplicate variable declaration'

# Nested 3-level scope exit: middle cannot read inner after inner 'end'.
printf 'unit s_nest_err;\nentry main returns i32\n  when true then\n    when true then\n      bind inner of i32 = 3;\n    end\n    give inner;\n  end\n  give 0;\nend\n' > "$tmp/src.dilo"
expect_err 2 '7:10: error: undeclared variable'

# Positive: outer variables preserved and mutated across nested branches; same name reused in disjoint scopes.
cat > "$tmp/src.dilo" <<'EOF'
unit s_pos1;
access stdout.write;
entry main returns i32
    vary a of i32 = 1;
    vary b of i32 = 2;
    bind c of i32 = 3;
    when a < b then
        bind d of i32 = 20;
        vary e of i32 = 30;
        a = 10;
        b = b + d + e;
        when e == 30 then
            bind k of i32 = 5;
            e = e + k;
            b = b + k;
        end
        stdout.write("T");
    otherwise
        bind d of i32 = 99;
        a = d;
        stdout.write("F");
    end
    bind d of i32 = 40;
    give a + b + c + d;
end
EOF
printf 'T' > "$tmp/expected"
compile_and_run 110 "$tmp/expected"

# Positive: false branch executes with its own same-named binding and leaves outer c intact.
cat > "$tmp/src.dilo" <<'EOF'
unit s_pos2;
access stdout.write;
entry main returns i32
    vary a of i32 = 1;
    bind c of i32 = 3;
    when a > 10 then
        bind x of i32 = 7;
        a = x;
        stdout.write("T");
    otherwise
        bind x of i32 = 20;
        a = a + x;
        stdout.write("F");
    end
    bind x of i32 = 30;
    give a + c + x;
end
EOF
printf 'F' > "$tmp/expected"
compile_and_run 54 "$tmp/expected"

# Positive: early give in both sibling branches using branch-local variables.
cat > "$tmp/src.dilo" <<'EOF'
unit s_early_ok;
entry main returns i32
    bind flag of i32 = 0;
    when flag == 1 then
        bind r of i32 = 11;
        give r;
    otherwise
        bind r of i32 = 22;
        give r;
    end
end
EOF
: > "$tmp/expected"
compile_and_run 22 "$tmp/expected"

# Slot limit with nested and sequential branches:
# 63 outer + 1 nested = 64 simultaneously live vars succeeds; sequential branches reuse freed slot.
{
    printf 'unit s_cap64;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 63 ]; do
        printf '  bind v%d of i32 = %d;\n' "$i" "$i"
        i=$((i+1))
    done
    i=0
    while [ "$i" -lt 10 ]; do
        printf '  when true then bind t of i32 = %d; end\n' "$i"
        i=$((i+1))
    done
    printf '  when true then\n    bind v63 of i32 = 63;\n    give v0 + v62 + v63;\n  end\n  give 0;\nend\n'
} > "$tmp/src.dilo"
: > "$tmp/expected"
compile_and_run 125 "$tmp/expected"

# 63 outer + 2 nested = 65 simultaneously live vars rejected.
{
    printf 'unit s_cap65;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 63 ]; do
        printf '  bind v%d of i32 = %d;\n' "$i" "$i"
        i=$((i+1))
    done
    printf '  when true then\n    bind v63 of i32 = 63;\n    bind v64 of i32 = 64;\n    give 0;\n  end\n  give 0;\nend\n'
} > "$tmp/src.dilo"
expect_err 2 'too many variables'

# Shared nesting depth boundary (when blocks + parse_expr + parse_unary share max 64):
# 62 nested when-true blocks succeed (62 + 2 = 64); 63 fail cleanly (63 + 2 = 65).
{
    printf 'unit d62;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 62 ]; do
        printf 'when true then '
        i=$((i+1))
    done
    printf 'give 17; '
    i=0
    while [ "$i" -lt 62 ]; do
        printf 'end '
        i=$((i+1))
    done
    printf 'give 0; end\n'
} > "$tmp/src.dilo"
: > "$tmp/expected"
compile_and_run 17 "$tmp/expected"

{
    printf 'unit d63;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 63 ]; do
        printf 'when true then '
        i=$((i+1))
    done
    printf 'give 17; '
    i=0
    while [ "$i" -lt 63 ]; do
        printf 'end '
        i=$((i+1))
    done
    printf 'give 0; end\n'
} > "$tmp/src.dilo"
expect_err 2 'expression or block nesting too deep'

# 11. Native routines, typed parameters, forward calls, recursion and ABI checks.
cat > "$tmp/src.dilo" <<'EOF'
unit square_i32;
access stdout.write;
routine square(n of i32) returns i32
    bind r of i32 = n * n;
    give r;
end
entry main returns i32
    vary c of i32 = 10;
    c = square(c);
    when c == 100 then
        stdout.write("square(10)=100\n");
        give 0;
    otherwise
        give 1;
    end
end
EOF
printf 'square(10)=100\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Forward and mutual recursion.
cat > "$tmp/src.dilo" <<'EOF'
unit mutual;
access stdout.write;
routine is_even(n of i32) returns i32
    when n == 0 then give 1; otherwise give is_odd(n - 1); end
end
routine is_odd(n of i32) returns i32
    when n == 0 then give 0; otherwise give is_even(n - 1); end
end
entry main returns i32
    when is_even(12) == 1 then
        when is_odd(13) == 1 then
            when is_even(7) == 0 then
                stdout.write("mutual=ok\n");
                give 0;
            end
        end
    end
    give 1;
end
EOF
printf 'mutual=ok\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Recursive factorial (fact(5)=120, fact(10)=3628800).
cat > "$tmp/src.dilo" <<'EOF'
unit factorial_demo;
access stdout.write;
routine fact(n of i32) returns i32
    when n <= 1 then give 1; otherwise give n * fact(n - 1); end
end
entry main returns i32
    when fact(5) == 120 then
        when fact(10) == 3628800 then
            stdout.write("fact(5)=120 fact(10)=3628800\n");
            give 0;
        end
    end
    give 1;
end
EOF
printf 'fact(5)=120 fact(10)=3628800\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Recursive Fibonacci (fib(10)=55, fib(15)=610).
cat > "$tmp/src.dilo" <<'EOF'
unit fib_demo;
access stdout.write;
routine fib(n of i32) returns i32
    when n <= 1 then give n; otherwise give fib(n - 1) + fib(n - 2); end
end
entry main returns i32
    when fib(10) == 55 then
        when fib(15) == 610 then
            stdout.write("fib(10)=55 fib(15)=610\n");
            give 0;
        end
    end
    give 1;
end
EOF
printf 'fib(10)=55 fib(15)=610\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Combined: statement call, expr calls, 0/1/3/8 args, nested args, arg order, caller-local isolation,
# recursive stdout.write inside routine, mutable locals across calls.
cat > "$tmp/src.dilo" <<'EOF'
unit combo;
access stdout.write;
routine announce(tag of i32) returns i32
    vary x of i32 = tag * 10;
    when tag == 1 then stdout.write("one "); otherwise stdout.write("two "); end
    give x;
end
routine order(a of i32, b of i32, c of i32) returns i32
    give (a - b) * 3 - c;
end
routine eight(a of i32, b of i32, c of i32, d of i32, e of i32, f of i32, g of i32, h of i32) returns i32
    give a*1 + b*2 + c*3 + d*4 + e*5 + f*6 + g*7 + h*8;
end
routine zero() returns i32
    give 7;
end
routine stars(n of i32) returns i32
    when n <= 0 then
        give 0;
    otherwise
        stdout.write("*");
        give stars(n - 1) + 1;
    end
end
routine clobber(x of i32) returns i32
    vary local of i32 = 999;
    local = local + x;
    give local;
end
entry main returns i32
    vary saved of i32 = 100;
    vary local of i32 = 12;
    announce(1);
    bind t of i32 = announce(2);
    bind v of i32 = order(10, 3, zero()) + eight(1, 1, 1, 1, 1, 1, 1, 1);
    bind c of i32 = clobber(1);
    saved = saved + t + order(eight(0,0,0,0,0,0,0,1), 2, 1);
    bind s of i32 = stars(4);
    when v == 50 then
        when saved == 137 then
            when local == 12 then
                when c == 1000 then
                    when s == 4 then
                        stdout.write(" ok\n");
                        give 0;
                    end
                end
            end
        end
    end
    give 1;
end
EOF
printf 'one two **** ok\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Determinism check on routine program.
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/combo_a"
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/combo_b"
cmp "$tmp/combo_a" "$tmp/combo_b"
count=$((count+1))

# Routine-local binding ends at branch end even inside a routine.
printf 'unit rs;\nroutine f(a of i32) returns i32\n  when false then bind x of i32 = 1; end\n  give x;\nend\nentry main returns i32 give f(0); end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared variable'

# Routine-table capacity: 64 routines accepted, 65th rejected.
{
    printf 'unit r64;\n'
    i=0
    while [ "$i" -lt 64 ]; do
        printf 'routine r%d() returns i32 give %d; end\n' "$i" "$i"
        i=$((i+1))
    done
    printf 'entry main returns i32 give r0() + r63(); end\n'
} > "$tmp/src.dilo"
: > "$tmp/expected"
compile_and_run 63 "$tmp/expected"

{
    printf 'unit r65;\n'
    i=0
    while [ "$i" -lt 65 ]; do
        printf 'routine r%d() returns i32 give %d; end\n' "$i" "$i"
        i=$((i+1))
    done
    printf 'entry main returns i32 give 0; end\n'
} > "$tmp/src.dilo"
expect_err 2 'too many routines'

# Negative routine checks: missing entry, duplicates, param errors, call errors, access, missing give, order.
printf 'unit no_entry;\nroutine f() returns i32 give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'missing entry point'

printf 'unit dup_rtn;\nroutine f() returns i32 give 1; end\nroutine f() returns i32 give 2; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'duplicate routine declaration'

printf 'unit entry_conflict;\nroutine main() returns i32 give 1; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'entry name conflicts with routine'

printf 'unit call_entry;\nentry main returns i32 give main(); end\n' > "$tmp/src.dilo"
expect_err 2 'cannot call entry point as routine'

printf 'unit call_undef;\nentry main returns i32 give nope(1); end\n' > "$tmp/src.dilo"
expect_err 2 'unknown routine'

printf 'unit argc_low;\nroutine f(a of i32, b of i32) returns i32 give a + b; end\nentry main returns i32 give f(1); end\n' > "$tmp/src.dilo"
expect_err 2 'wrong argument count'

printf 'unit argc_high;\nroutine f(a of i32) returns i32 give a; end\nentry main returns i32 give f(1, 2); end\n' > "$tmp/src.dilo"
expect_err 2 'wrong argument count'

printf 'unit argc_zero;\nroutine f() returns i32 give 1; end\nentry main returns i32 give f(1); end\n' > "$tmp/src.dilo"
expect_err 2 'wrong argument count'

printf 'unit arg_type;\nroutine f(a of i32) returns i32 give a; end\nentry main returns i32 give f(true); end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'

printf 'unit dup_param;\nroutine f(a of i32, a of i32) returns i32 give a; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'duplicate parameter name'

printf 'unit mut_param;\nroutine f(a of i32) returns i32 a = 2; give a; end\nentry main returns i32 give f(1); end\n' > "$tmp/src.dilo"
expect_err 2 'cannot assign to immutable binding'

printf 'unit shadow_param;\nroutine f(a of i32) returns i32 bind a of i32 = 2; give a; end\nentry main returns i32 give f(1); end\n' > "$tmp/src.dilo"
expect_err 2 'duplicate variable declaration'

printf 'unit too_many_params;\nroutine f(a of i32, b of i32, c of i32, d of i32, e of i32, f of i32, g of i32, h of i32, i of i32) returns i32 give 0; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'too many parameters'

printf 'unit rtn_no_give;\nroutine f(a of i32) returns i32 when a == 0 then give 1; end end\nentry main returns i32 give f(0); end\n' > "$tmp/src.dilo"
expect_err 2 'missing give statement'

printf 'unit rtn_no_acc;\nroutine f() returns i32 stdout.write("hi"); give 0; end\nentry main returns i32 give f(); end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared access stdout.write'

printf 'unit rtn_after_entry;\nentry main returns i32 give 0; end\nroutine f() returns i32 give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'unexpected trailing token'

printf 'unit rtn_bad_ret;\nroutine f() returns unknown give 1; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'unsupported type'

printf 'unit rtn_ret_mismatch;\nroutine f() returns i64 give true; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'

printf 'unit rtn_unclosed;\nroutine f() returns i32 give 1;\n' > "$tmp/src.dilo"
expect_err 2 "expected 'end'"

printf 'unit entry_params;\nentry main(x of i32) returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 "expected 'returns'"

# 12. Native i64, bool, signed division/remainder, and mixed-width typed routines.

# Executable harness for routine-only examples/filter.dilo (original file untouched).
{
    cat examples/filter.dilo
    cat <<'EOF'

entry main returns i32
    when on_request(true) == true then
        when on_request(false) == false then
            when not on_request(false) then
                give 0;
            end
        end
    end
    give 1;
end
EOF
} > "$tmp/src.dilo"
: > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# i64 square exceeding i32 range (including negative input and 2^32 low-bits-zero preservation).
cat > "$tmp/src.dilo" <<'EOF'
unit sq64;
access stdout.write;
routine square64(n of i64) returns i64
    bind r of i64 = n * n;
    give r;
end
routine id64(x of i64) returns i64
    give x;
end
entry main returns i32
    vary a of i64 = 50000;
    a = square64(a);
    bind b of i64 = square64(1000000);
    bind c of i64 = square64(-1000000);
    bind hi of i64 = id64(4294967296);
    bind min32 of i64 = -2147483648;
    when a == 2500000000 then
        when b == 1000000000000 then
            when c == 1000000000000 then
                when hi != 0 then
                    when hi / 4294967296 == 1 then
                        when hi % 4294967296 == 0 then
                            when min32 == -2147483647 - 1 then
                                when min32 < 0 then
                                    stdout.write("sq64=ok\n");
                                    give 0;
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    give 1;
end
EOF
printf 'sq64=ok\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Recursive i64 factorial(20) == 2432902008176640000 verified in-program.
cat > "$tmp/src.dilo" <<'EOF'
unit fact64;
access stdout.write;
routine fact(n of i64) returns i64
    when n <= 1 then give 1; otherwise give n * fact(n - 1); end
end
entry main returns i32
    bind f20 of i64 = fact(20);
    when f20 == 2432902008176640000 then
        when f20 / fact(19) == 20 then
            when f20 % 1000000007 == 146326063 then
                stdout.write("fact(20)=2432902008176640000\n");
                give 0;
            end
        end
    end
    give 1;
end
EOF
printf 'fact(20)=2432902008176640000\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Determinism check on fact64.
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/fact_a"
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/fact_b"
cmp "$tmp/fact_a" "$tmp/fact_b"
count=$((count+1))

# Bool bindings, mutable bool assignments, params, returns, not, ==, !=, normalized 0/1.
cat > "$tmp/src.dilo" <<'EOF'
unit bool_ops;
access stdout.write;
routine invert(b of bool) returns bool
    give not b;
end
routine xor_b(a of bool, b of bool) returns bool
    give a != b;
end
entry main returns i32
    bind t of bool = true;
    bind f of bool = false;
    vary cur of bool = 1 < 2;
    when cur == t then
        cur = not cur;
        when cur == f then
            when invert(f) == t then
                when invert(t) == false then
                    when (not not t) == true then
                        when xor_b(t, f) == true then
                            when xor_b(t, t) == false then
                                when (not t == f) == true then
                                    when (1 == 2) == false then
                                        when (1 == 2) != true then
                                            when (1000000000000 > 500000000000) == true then
                                                stdout.write("bool=ok\n");
                                                give 0;
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    give 1;
end
EOF
printf 'bool=ok\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Mixed i32/i64/bool routine chain, nested calls, 8 mixed-width args, caller-local preservation.
cat > "$tmp/src.dilo" <<'EOF'
unit mixed_abi;
access stdout.write;
routine scale_check(a of i32, b of i64, flag of bool) returns i64
    when flag then
        give b * 2 + 1;
    otherwise
        when a > 0 then give b - 1; otherwise give -b; end
    end
end
routine mix8(a of i32, b of i64, c of bool, d of i32, e of i64, f of bool, g of i32, h of i64) returns i64
    vary acc of i64 = b + e + h;
    when c then acc = acc + 100; end
    when f then acc = acc + 200; end
    when a + d + g == 6 then
        give acc;
    otherwise
        give 0;
    end
end
entry main returns i32
    bind keep_i32 of i32 = 123456;
    bind keep_i64 of i64 = 9000000000;
    vary keep_b of bool = true;
    bind r1 of i64 = scale_check(5, 3000000000, keep_b);
    bind r2 of i64 = scale_check(0, 3000000000, false);
    bind r3 of i64 = mix8(1, 10000000000, true, 2, 20000000000, false, 3, 30000000000);
    bind r4 of i64 = mix8(1, r1, r2 == -3000000000, 2, r3, not keep_b, 3, keep_i64);
    when keep_i32 == 123456 then
        when keep_i64 == 9000000000 then
            when keep_b == true then
                when r1 == 6000000001 then
                    when r2 == -3000000000 then
                        when r3 == 60000000100 then
                            when r4 == 75000000201 then
                                stdout.write("mixed=ok\n");
                                give 0;
                            end
                        end
                    end
                end
            end
        end
    end
    give 1;
end
EOF
printf 'mixed=ok\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# 64 simultaneously live mixed-width variables (i32, i64 > 2^32, bool) do not alias.
{
    printf 'unit mix64vars;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 64 ]; do
        m=$((i % 3))
        if [ "$m" -eq 0 ]; then
            printf '  bind v%d of i64 = %d;\n' "$i" "$((4294967296 + i * 7))"
        elif [ "$m" -eq 1 ]; then
            printf '  bind v%d of i32 = %d;\n' "$i" "$((i * 11 - 50))"
        else
            if [ $((i % 2)) -eq 0 ]; then
                printf '  bind v%d of bool = true;\n' "$i"
            else
                printf '  bind v%d of bool = false;\n' "$i"
            fi
        fi
        i=$((i+1))
    done
    printf '  when v0 == 4294967296 then\n'
    printf '    when v1 == -39 then\n'
    printf '      when v2 == true then\n'
    printf '        when v5 == false then\n'
    printf '          when v63 == 4294967737 then\n'
    printf '            when v61 == 621 then\n'
    printf '              give 0;\n'
    printf '            end\n'
    printf '          end\n'
    printf '        end\n'
    printf '      end\n'
    printf '    end\n'
    printf '  end\n'
    printf '  give 1;\nend\n'
} > "$tmp/src.dilo"
: > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Signed / and % for i32 and i64: all 4 sign combinations, zero dividend, precedence, left-associativity.
cat > "$tmp/src.dilo" <<'EOF'
unit divrem_all;
access stdout.write;
entry main returns i32
    bind p32 of i32 = 10;
    bind q32 of i32 = 3;
    bind p64 of i64 = 10000000000;
    bind q64 of i64 = 3000000000;
    when p32 / q32 == 3 then
        when (-p32) / q32 == -3 then
            when p32 / (-q32) == -3 then
                when (-p32) / (-q32) == 3 then
                    when p32 % q32 == 1 then
                        when (-p32) % q32 == -1 then
                            when p32 % (-q32) == 1 then
                                when (-p32) % (-q32) == -1 then
                                    when 0 / -5 == 0 then
                                        when 0 % -5 == 0 then
                                            when 20 / 3 / 2 == 3 then
                                                when 20 / 2 * 3 == 30 then
                                                    when 20 % 6 % 4 == 2 then
                                                        when 2 + 10 / 3 == 5 then
                                                            when 10 - 10 % 3 == 9 then
                                                                when p64 / q64 == 3 then
                                                                    when (-p64) / q64 == -3 then
                                                                        when p64 / (-q64) == -3 then
                                                                            when (-p64) / (-q64) == 3 then
                                                                                when p64 % q64 == 1000000000 then
                                                                                    when (-p64) % q64 == -1000000000 then
                                                                                        when p64 % (-q64) == 1000000000 then
                                                                                            when (-p64) % (-q64) == -1000000000 then
                                                                                                stdout.write("divrem=ok\n");
                                                                                                give 0;
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    give 1;
end
EOF
printf 'divrem=ok\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Provisional runtime traps (no SIGFPE): div-by-zero exits 3, MIN / -1 and MIN % -1 exit 4.
: > "$tmp/expected"
printf 'unit dz32a;\nentry main returns i32 give 1 / 0; end\n' > "$tmp/src.dilo"
compile_and_run 3 "$tmp/expected"
printf 'unit dz32b;\nentry main returns i32 give 0 / 0; end\n' > "$tmp/src.dilo"
compile_and_run 3 "$tmp/expected"
printf 'unit dz32c;\nentry main returns i32 give 1 %% 0; end\n' > "$tmp/src.dilo"
compile_and_run 3 "$tmp/expected"
printf 'unit dz64a;\nentry main returns i32 bind a of i64 = 1; bind b of i64 = 0; when a / b == 0 then give 0; end give 1; end\n' > "$tmp/src.dilo"
compile_and_run 3 "$tmp/expected"
printf 'unit dz64b;\nentry main returns i32 bind a of i64 = 1; bind b of i64 = 0; when a %% b == 0 then give 0; end give 1; end\n' > "$tmp/src.dilo"
compile_and_run 3 "$tmp/expected"
printf 'unit ovf32d;\nentry main returns i32 bind a of i32 = -2147483648; bind b of i32 = -1; give a / b; end\n' > "$tmp/src.dilo"
compile_and_run 4 "$tmp/expected"
printf 'unit ovf32r;\nentry main returns i32 bind a of i32 = -2147483648; bind b of i32 = -1; give a %% b; end\n' > "$tmp/src.dilo"
compile_and_run 4 "$tmp/expected"
printf 'unit ovf64d;\nentry main returns i32 bind a of i64 = -9223372036854775808; bind b of i64 = -1; when a / b == 0 then give 0; end give 1; end\n' > "$tmp/src.dilo"
compile_and_run 4 "$tmp/expected"
printf 'unit ovf64r;\nentry main returns i32 bind a of i64 = -9223372036854775808; bind b of i64 = -1; when a %% b == 0 then give 0; end give 1; end\n' > "$tmp/src.dilo"
compile_and_run 4 "$tmp/expected"

# Exact literal boundaries, contextual typing, and leading zeros.
cat > "$tmp/src.dilo" <<'EOF'
unit lits;
entry main returns i32
    bind a of i32 = -2147483648;
    bind b of i32 = 2147483647;
    bind c of i64 = -9223372036854775808;
    bind d of i64 = 9223372036854775807;
    bind z of i32 = 0000;
    bind s of i32 = 0007;
    bind p of i64 = (1000000) * (1000000);
    when a == -2147483648 then
        when b == 2147483647 then
            when c == -9223372036854775808 then
                when d == 9223372036854775807 then
                    when c < 0 then
                        when d > c then
                            when z == 0 then
                                when s == 7 then
                                    when p == 1000000000000 then
                                        give 0;
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    give 1;
end
EOF
compile_and_run 0 "$tmp/expected"

# Out-of-range integer literals (including sign-extension guard for > INT32_MIN magnitude in i32 context).
printf 'unit m32;\nentry main returns i32 bind x of i32 = -2147483649; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'integer literal out of i32 range'
printf 'unit m32big;\nentry main returns i32 bind x of i32 = -9223372036854775808; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'integer literal out of i32 range'
printf 'unit m32p;\nentry main returns i32 bind x of i32 = -(2147483648); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'integer literal out of i32 range'
printf 'unit p64ovf;\nentry main returns i32 bind x of i64 = 9223372036854775808; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'integer literal out of i64 range'
printf 'unit p64big;\nentry main returns i32 bind x of i64 = 9223372036854775809; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'integer literal out of range'
printf 'unit m64ovf;\nentry main returns i32 bind x of i64 = -9223372036854775809; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'integer literal out of range'
printf 'unit m64p;\nentry main returns i32 bind x of i64 = -(9223372036854775808); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'integer literal out of i64 range'
printf 'unit zero_sub_min32;\nentry main returns i32 bind x of i32 = 0 - 2147483648; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'integer literal out of i32 range'
printf 'unit cmp_i32_big;\nentry main returns i32 bind x of i32 = 1; when x < 5000000000 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'integer literal out of i32 range'

# Strict type mismatch rejections across i32, i64, bool (no implicit conversions).
printf 'unit mix_bind;\nentry main returns i32 bind a of i32 = 1; bind b of i64 = a; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit mix_assign;\nentry main returns i32 bind a of i32 = 1; vary b of i64 = 0; b = a; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit mix_add;\nentry main returns i32 bind a of i32 = 1; bind b of i64 = 2; when a + b == 3 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit mix_div;\nentry main returns i32 bind a of i32 = 4; bind b of i64 = 2; when a / b == 2 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit mix_eq;\nentry main returns i32 bind a of i32 = 1; bind b of i64 = 1; when a == b then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit mix_lt;\nentry main returns i32 bind a of i32 = 1; bind b of i64 = 2; when a < b then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit mix_arg;\nroutine f(x of i64) returns i64 give x; end\nentry main returns i32 bind a of i32 = 1; when f(a) == 1 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit mix_ret;\nroutine f(x of i64) returns i32 give x; end\nentry main returns i32 give f(1); end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit lit_lhs_i64;\nentry main returns i32 bind x of i64 = 100; when 100 == x then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit bool_add;\nentry main returns i32 bind x of bool = true; when x + x == x then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected integer'
printf 'unit bool_lt;\nentry main returns i32 when true < false then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected integer'
printf 'unit bool_eq_int;\nentry main returns i32 when true == 1 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit int_eq_bool;\nentry main returns i32 when 1 == true then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit bool_from_int;\nentry main returns i32 bind b of bool = 1; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit int_from_bool;\nentry main returns i32 bind x of i64 = false; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit cond_i64;\nentry main returns i32 bind x of i64 = 1; when x then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected bool'
printf 'unit no_and;\nentry main returns i32 when true and false then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 "expected 'then'"

# 13. Native void routines, immutable text (ptr,len), text ==/!=, and stdout.write(text_expr).

# Routine returning text, routine taking text and returning void (explicit give; and fallthrough),
# conditional selection, nested calls, mutable text reassignment, empty string, escapes, repeated calls.
cat > "$tmp/src.dilo" <<'EOF'
unit text_void_demo;
access stdout.write;
routine choose(flag of bool) returns text
    when flag then
        give "alpha\n";
    otherwise
        give "beta\n";
    end
end
routine relay(s of text) returns text
    bind copy of text = s;
    when copy == "" then
        give "<empty>";
    otherwise
        give copy;
    end
end
routine emit_line(msg of text) returns void
    when msg == "" then
        give;
    end
    stdout.write(msg);
end
routine emit_twice(msg of text) returns void
    stdout.write(msg);
    stdout.write(msg);
    give;
end
routine countdown_msg(n of i32, tag of text) returns void
    when n <= 0 then
        give;
    end
    stdout.write(tag);
    countdown_msg(n - 1, tag);
end
entry main returns i32
    bind a of text = choose(true);
    vary cur of text = choose(false);
    emit_line(a);
    emit_line(cur);
    cur = relay("");
    stdout.write(cur);
    stdout.write("\n");
    cur = relay("nested\t\"q\"\\r\r\n");
    stdout.write(cur);
    emit_line("");
    stdout.write("");
    emit_twice("X");
    stdout.write("\n");
    countdown_msg(3, ".");
    stdout.write("\n");
    when cur == "nested\t\"q\"\\r\r\n" then
        when a != cur then
            when "" == "" then
                when "" != "a" then
                    when "ab" != "abc" then
                        when "abc" != "ab" then
                            give 0;
                        end
                    end
                end
            end
        end
    end
    give 1;
end
EOF
printf 'alpha\nbeta\n<empty>\nnested\t"q"\\r\r\nXX\n...\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Determinism on text/void program.
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/tv_a"
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/tv_b"
cmp "$tmp/tv_a" "$tmp/tv_b"
count=$((count+1))

# UTF-8 multi-byte byte sequences preserved verbatim through literals, params, returns, ==, stdout.write.
printf 'unit utf8_demo;\naccess stdout.write;\nroutine echo_t(s of text) returns text give s; end\nroutine put_t(s of text) returns void stdout.write(s); end\nentry main returns i32\n  bind u1 of text = "caf\303\251 \316\273 \344\270\255\\n";\n  bind u2 of text = echo_t("caf\303\251 \316\273 \344\270\255\\n");\n  when u1 == u2 then\n    when u1 != "caf\303\251 \316\273 \344\270\254\\n" then\n      put_t(u2);\n      give 0;\n    end\n  end\n  give 1;\nend\n' > "$tmp/src.dilo"
printf 'caf\303\251 \316\273 \344\270\255\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Long text literal (20,000 bytes) written twice via binding without truncation or corruption.
{
    printf 'unit long_txt;\naccess stdout.write;\nentry main returns i32\n  bind s of text = "'
    i=0
    while [ "$i" -lt 2000 ]; do
        printf '0123456789'
        i=$((i+1))
    done
    printf '";\n  stdout.write(s);\n  stdout.write(s);\n  give 0;\nend\n'
} > "$tmp/src.dilo"
{
    i=0
    while [ "$i" -lt 4000 ]; do
        printf '0123456789'
        i=$((i+1))
    done
} > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Mixed i32/i64/bool/text 8-argument routine + caller-local non-overlap + branch-local text return.
cat > "$tmp/src.dilo" <<'EOF'
unit mix_text_abi;
access stdout.write;
routine pick_branch_text(b of bool) returns text
    when b then
        bind local_t of text = "branch_yes\n";
        give local_t;
    otherwise
        bind local_t of text = "branch_no\n";
        give local_t;
    end
end
routine mix_all(a of i32, s1 of text, b of i64, flag of bool, s2 of text, c of i32, d of i64, s3 of text) returns bool
    when flag then
        stdout.write(s1);
        stdout.write(s2);
        stdout.write(s3);
    end
    when a + c == 30 then
        when b + d == 15000000000 then
            give s1 != s2;
        end
    end
    give false;
end
entry main returns i32
    bind k_i32 of i32 = 777;
    bind k_t1 of text = "one|";
    bind k_i64 of i64 = 5000000000;
    vary k_b of bool = true;
    vary k_t2 of text = "two|";
    when k_b then
        k_t2 = "TWO|";
    end
    bind r of bool = mix_all(10, k_t1, k_i64, k_b, k_t2, 20, 10000000000, pick_branch_text(true));
    when r then
        when k_i32 == 777 then
            when k_i64 == 5000000000 then
                when k_b == true then
                    when k_t1 == "one|" then
                        when k_t2 == "TWO|" then
                            stdout.write(pick_branch_text(false));
                            give 0;
                        end
                    end
                end
            end
        end
    end
    give 1;
end
EOF
printf 'one|TWO|branch_yes\nbranch_no\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Dynamic stdout.write(var) write error exits 1.
printf 'unit dyn_werr;\naccess stdout.write;\nentry main returns i32 bind s of text = "hi"; stdout.write(s); give 0; end\n' > "$tmp/src.dilo"
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/dw"
chmod +x "$tmp/dw"
rc=0
run_bin "$tmp/dw" 1</dev/null || rc=$?
[ "$rc" -eq 1 ]
count=$((count+1))

# Stack-frame byte limit: 32 live text vars (512 B) passes; 33 (528 B) fails.
{
    printf 'unit t32;\naccess stdout.write;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 32 ]; do
        printf '  bind s%d of text = "v%d";\n' "$i" "$i"
        i=$((i+1))
    done
    printf '  stdout.write(s0); stdout.write(s31);\n  when s0 == "v0" then when s31 == "v31" then give 0; end end\n  give 1;\nend\n'
} > "$tmp/src.dilo"
printf 'v0v31' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

{
    printf 'unit t33;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 33 ]; do
        printf '  bind s%d of text = "x";\n' "$i"
        i=$((i+1))
    done
    printf '  give 0;\nend\n'
} > "$tmp/src.dilo"
expect_err 2 'local stack frame overflow'

# Mixed frame limit: 1 i32 + 31 text (504 B) passes; 1 i32 + 32 text (520 B) fails.
{
    printf 'unit m504;\nentry main returns i32\n  bind n of i32 = 9;\n'
    i=0
    while [ "$i" -lt 31 ]; do
        printf '  bind s%d of text = "x";\n' "$i"
        i=$((i+1))
    done
    printf '  when s30 == "x" then give n; end\n  give 1;\nend\n'
} > "$tmp/src.dilo"
: > "$tmp/expected"
compile_and_run 9 "$tmp/expected"

{
    printf 'unit m520;\nentry main returns i32\n  bind n of i32 = 9;\n'
    i=0
    while [ "$i" -lt 32 ]; do
        printf '  bind s%d of text = "x";\n' "$i"
        i=$((i+1))
    done
    printf '  give n;\nend\n'
} > "$tmp/src.dilo"
expect_err 2 'local stack frame overflow'

# Sequential branch frame-slot reuse for text bindings.
{
    printf 'unit t_reuse;\naccess stdout.write;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 31 ]; do
        printf '  bind s%d of text = "k";\n' "$i"
        i=$((i+1))
    done
    i=0
    while [ "$i" -lt 8 ]; do
        printf '  when true then bind tmp of text = "t%d"; end\n' "$i"
        i=$((i+1))
    done
    printf '  when true then bind last of text = "ok"; stdout.write(last); give 0; end\n  give 1;\nend\n'
} > "$tmp/src.dilo"
printf 'ok' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Negative void, text, scope, access, and type checks (exit 2, stderr, 0 stdout bytes).
printf 'unit v_bind;\nroutine v() returns void give; end\nentry main returns i32 bind x of i32 = v(); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'void call cannot be used as an expression'
printf 'unit v_give;\nroutine v() returns void give; end\nentry main returns i32 give v(); end\n' > "$tmp/src.dilo"
expect_err 2 'void call cannot be used as an expression'
printf 'unit v_write;\naccess stdout.write;\nroutine v() returns void give; end\nentry main returns i32 stdout.write(v()); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'void call cannot be used as an expression'
printf 'unit v_cond;\nroutine v() returns void give; end\nentry main returns i32 when v() then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'void call cannot be used as an expression'
printf 'unit v_arg;\nroutine v() returns void give; end\nroutine f(x of i32) returns i32 give x; end\nentry main returns i32 give f(v()); end\n' > "$tmp/src.dilo"
expect_err 2 'void call cannot be used as an expression'
printf 'unit v_ret_val;\nroutine v() returns void give 1; end\nentry main returns i32 v(); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'void routine cannot return a value'
printf 'unit v_ret_str;\nroutine v() returns void give "x"; end\nentry main returns i32 v(); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'void routine cannot return a value'
printf 'unit bare_entry;\nentry main returns i32 give; end\n' > "$tmp/src.dilo"
expect_err 2 'non-void routine must return a value'
printf 'unit bare_i64;\nroutine f() returns i64 give; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'non-void routine must return a value'
printf 'unit bare_text;\nroutine f() returns text give; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'non-void routine must return a value'
printf 'unit void_local;\nentry main returns i32 bind x of void = 0; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'void cannot be used as variable or parameter type'
printf 'unit void_param;\nroutine f(x of void) returns void give; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'void cannot be used as variable or parameter type'
printf 'unit void_no_acc;\nroutine v() returns void stdout.write("hi"); end\nentry main returns i32 v(); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared access stdout.write'
printf 'unit txt_no_acc;\nroutine f() returns text stdout.write("hi"); give "x"; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared access stdout.write'
printf 'unit t_immut;\nentry main returns i32 bind s of text = "a"; s = "b"; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'cannot assign to immutable binding'
printf 'unit t_mut_p;\nroutine f(s of text) returns void s = "b"; end\nentry main returns i32 f("a"); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'cannot assign to immutable binding'
printf 'unit t_shadow;\nroutine f(s of text) returns text bind s of text = "b"; give s; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'duplicate variable declaration'
printf 'unit t_scope;\nentry main returns i32 when false then bind s of text = "a"; end when s == "a" then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared variable'
printf 'unit t_sib;\naccess stdout.write;\nentry main returns i32 when false then bind s of text = "a"; otherwise stdout.write(s); end give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared variable'
printf 'unit t_add;\nentry main returns i32 bind s of text = "a" + "b"; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected integer'
printf 'unit t_lt;\nentry main returns i32 when "a" < "b" then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected integer'
printf 'unit t_neg;\nentry main returns i32 bind s of text = -"a"; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected integer'
printf 'unit t_not;\nentry main returns i32 when not "a" then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected bool'
printf 'unit t_cond;\nentry main returns i32 when "a" then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected bool'
printf 'unit t_eq_int;\nentry main returns i32 when "a" == 1 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit int_eq_t;\nentry main returns i32 when 1 == "a" then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit t_eq_bool;\nentry main returns i32 when "a" == true then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit t_chain;\nentry main returns i32 when "a" == "b" == "c" then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit t_from_int;\nentry main returns i32 bind s of text = 1; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected text'
printf 'unit int_from_t;\nentry main returns i32 bind x of i32 = "a"; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit t_from_bool;\nentry main returns i32 bind s of text = true; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit w_int;\naccess stdout.write;\nentry main returns i32 stdout.write(42); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected text'
printf 'unit w_bool;\naccess stdout.write;\nentry main returns i32 stdout.write(true); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit w_multi;\naccess stdout.write;\nentry main returns i32 stdout.write("a", "b"); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 "expected ')'"
printf 'unit t_arg_bad;\nroutine f(s of text) returns void stdout.write(s); end\nentry main returns i32 f(1); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit i_arg_bad;\nroutine f(x of i64) returns i64 give x; end\nentry main returns i32 when f("a") == 1 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'

# 14. Native while loops, text.len/byte_at/slice, stdin.read_all, stderr.write, and lex_demo.dilo.

# while: zero iterations, condition reevaluation, sum 1..100, nested loops, early give/give;, pr_skip_loop.
cat > "$tmp/src.dilo" <<'EOF'
unit while_demo;
access stdout.write;
routine find_ge(limit of i32) returns i32
    vary i of i32 = 0;
    while i < 100 do
        when i >= limit then
            give i;
        end
        i = i + 1;
    end
    give -1;
end
routine put_dots(n of i32) returns void
    vary i of i32 = 0;
    while i < n do
        when i == 3 then
            give;
        end
        stdout.write(".");
        i = i + 1;
    end
end
entry main returns i32
    vary zero of i32 = 0;
    while false do
        zero = 99;
    end
    vary neg of i32 = 5;
    while neg < 0 do
        zero = 88;
    end
    vary sum of i32 = 0;
    vary k of i32 = 1;
    while k <= 100 do
        sum = sum + k;
        k = k + 1;
    end
    vary grid of i32 = 0;
    vary r of i32 = 0;
    while r < 4 do
        vary c of i32 = 0;
        while c < 5 do
            grid = grid + 1;
            c = c + 1;
        end
        r = r + 1;
    end
    put_dots(5);
    when zero == 0 then
        when sum == 5050 then
            when grid == 20 then
                when find_ge(7) == 7 then
                    when find_ge(200) == -1 then
                        stdout.write("ok\n");
                        give 0;
                    end
                end
            end
        end
    end
    give 1;
end
EOF
printf '...ok\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Loop-local slot reuse (62 outer + 1 loop flag + 10 sequential loop-locals = max 64 live) and lexical isolation.
{
    printf 'unit w_reuse;\nentry main returns i32\n'
    i=0
    while [ "$i" -lt 62 ]; do
        printf '  bind v%d of i32 = %d;\n' "$i" "$i"
        i=$((i+1))
    done
    printf '  vary flag of bool = true;\n'
    i=0
    while [ "$i" -lt 10 ]; do
        printf '  flag = true; while flag do bind t of i32 = %d; flag = false; end\n' "$i"
        i=$((i+1))
    done
    printf '  give v0 + v61;\nend\n'
} > "$tmp/src.dilo"
: > "$tmp/expected"
compile_and_run 61 "$tmp/expected"

# Loop-local negative checks & while does not satisfy non-void return.
printf 'unit w_leak;\nentry main returns i32 while false do bind x of i32 = 1; end give x; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared variable'
printf 'unit w_immut;\nentry main returns i32 bind x of i32 = 1; while false do x = 2; end give x; end\n' > "$tmp/src.dilo"
expect_err 2 'cannot assign to immutable binding'
printf 'unit w_shadow;\nentry main returns i32 bind x of i32 = 1; while false do bind x of i32 = 2; end give x; end\n' > "$tmp/src.dilo"
expect_err 2 'duplicate variable declaration'
printf 'unit w_noret;\nroutine f() returns i32 while true do give 0; end end\nentry main returns i32 give f(); end\n' > "$tmp/src.dilo"
expect_err 2 'missing give statement'
printf 'unit w_nonbool;\nentry main returns i32 while 1 do give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected bool'
printf 'unit w_str;\nentry main returns i32 while "x" do give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected bool'
printf 'unit w_nodo;\nentry main returns i32 while true give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 "expected 'do'"
printf 'unit w_else;\nentry main returns i32 while false do otherwise end give 0; end\n' > "$tmp/src.dilo"
expect_err 2 "expected 'end'"

# text.len, text.byte_at, text.slice valid cases including UTF-8 byte length, empty & nested slices.
printf 'unit txt_ops;\naccess stdout.write;\nroutine mid(s of text) returns text give text.slice(s, 1, text.len(s) - 1); end\nentry main returns i32\n  bind u of text = "caf\303\251";\n  when text.len("") == 0 then\n    when text.len("abc") == 3 then\n      when text.len("\\n\\t\\\\\\"") == 4 then\n        when text.len(u) == 5 then\n          when text.byte_at(u, 3) == 195 then\n            when text.byte_at(u, 4) == 169 then\n              when text.slice("", 0, 0) == "" then\n                when text.slice("abc", 3, 3) == "" then\n                  when text.slice("abc", 0, 3) == "abc" then\n                    when mid(text.slice("abcdef", 0, 6)) == "bcde" then\n                      stdout.write(text.slice("XhelloY", 1, 6));\n                      give 0;\n                    end\n                  end\n                end\n              end\n            end\n          end\n        end\n      end\n    end\n  end\n  give 1;\nend\n' > "$tmp/src.dilo"
printf 'hello' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Full byte range 0..255 via stdin.read_all (proves binary-safe, NUL-safe, unsigned byte_at 0..255).
cat > "$tmp/src.dilo" <<'EOF'
unit allbytes;
access stdin.read;
entry main returns i32
    bind buf of text = stdin.read_all(256);
    when text.len(buf) != 256 then give 9; end
    vary i of i64 = 0;
    while i < 256 do
        bind b of i32 = text.byte_at(buf, i);
        bind want of i64 = i;
        when b < 0 then give 10; end
        when b > 255 then give 11; end
        when text.byte_at(text.slice(buf, i, i + 1), 0) != b then give 12; end
        when b == 0 then when i != 0 then give 13; end end
        when b == 255 then when i != 255 then give 14; end end
        when b == 128 then when i != 128 then give 15; end end
        i = i + 1;
    end
    give 0;
end
EOF
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/ab"
chmod +x "$tmp/ab"
: > "$tmp/all256"
i=0
while [ "$i" -lt 256 ]; do
    oct=$(printf '%03o' "$i")
    printf "\\$oct" >> "$tmp/all256"
    i=$((i+1))
done
run_bin "$tmp/ab" < "$tmp/all256"
count=$((count+1))

# Bounds checks for text.byte_at and text.slice (all exit 5, no overflow).
: > "$tmp/expected"
for expr in \
    'text.byte_at("", 0)' \
    'text.byte_at("abc", -1)' \
    'text.byte_at("abc", 3)' \
    'text.byte_at("abc", -9223372036854775808)' \
    'text.byte_at("abc", 9223372036854775807)'
do
    printf 'unit oob;\nentry main returns i32 give %s; end\n' "$expr" > "$tmp/src.dilo"
    compile_and_run 5 "$tmp/expected"
done
for expr in \
    'text.slice("abc", -1, 1)' \
    'text.slice("abc", 0, -1)' \
    'text.slice("abc", 2, 1)' \
    'text.slice("abc", 0, 4)' \
    'text.slice("abc", 4, 4)' \
    'text.slice("abc", -9223372036854775808, 0)' \
    'text.slice("abc", 0, 9223372036854775807)' \
    'text.slice("", 0, 1)'
do
    printf 'unit soob;\nentry main returns i32 when %s == "" then give 0; end give 1; end\n' "$expr" > "$tmp/src.dilo"
    compile_and_run 5 "$tmp/expected"
done

# stdin.read_all and stderr.write: EOF, exact limit, over limit, negative/over-1MiB, repeated reads, separation, I/O errors.
cat > "$tmp/src.dilo" <<'EOF'
unit io_sep;
access stdin.read;
access stdout.write;
access stderr.write;
routine load_it(n of i64) returns text
    give stdin.read_all(n);
end
routine warn(msg of text) returns void
    stderr.write(msg);
end
entry main returns i32
    bind first of text = load_it(100);
    vary reps of i32 = 0;
    while reps < 200 do
        bind again of text = stdin.read_all(1000000);
        when again != "" then give 9; end
        reps = reps + 1;
    end
    stdout.write(first);
    warn("err-line\n");
    stderr.write("");
    give 0;
end
EOF
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/iosep"
chmod +x "$tmp/iosep"
printf 'hello-stdin\n' | run_bin "$tmp/iosep" > "$tmp/out" 2> "$tmp/err"
printf 'hello-stdin\n' > "$tmp/exp_o"
printf 'err-line\n' > "$tmp/exp_e"
cmp "$tmp/exp_o" "$tmp/out"
cmp "$tmp/exp_e" "$tmp/err"
count=$((count+1))
# Empty stdin.
: > "$tmp/exp_o"
: < /dev/null | run_bin "$tmp/iosep" > "$tmp/out" 2> "$tmp/err"
cmp "$tmp/exp_o" "$tmp/out"
cmp "$tmp/exp_e" "$tmp/err"
count=$((count+1))
# stderr write error exits 1.
rc=0
run_bin "$tmp/iosep" < /dev/null > "$tmp/out" 2</dev/null || rc=$?
[ "$rc" -eq 1 ]
count=$((count+1))
# stdin read error exits 1.
rc=0
run_bin "$tmp/iosep" 0>/dev/null > "$tmp/out" 2> "$tmp/err" || rc=$?
[ "$rc" -eq 1 ]
count=$((count+1))

# Exact-limit and over-limit stdin.read_all (0, 5, 1048576).
printf 'unit lim0;\naccess stdin.read;\nentry main returns i32 when stdin.read_all(0) == "" then give 0; end give 1; end\n' > "$tmp/src.dilo"
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/lim0" && chmod +x "$tmp/lim0"
run_bin "$tmp/lim0" < /dev/null
rc=0; printf 'x' | run_bin "$tmp/lim0" || rc=$?; [ "$rc" -eq 6 ]
count=$((count+1))

printf 'unit lim5;\naccess stdin.read;\nentry main returns i32 when stdin.read_all(5) == "abcde" then give 0; end give 1; end\n' > "$tmp/src.dilo"
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/lim5" && chmod +x "$tmp/lim5"
printf 'abcde' | run_bin "$tmp/lim5"
rc=0; printf 'abcdef' | run_bin "$tmp/lim5" || rc=$?; [ "$rc" -eq 6 ]
count=$((count+1))

cat > "$tmp/src.dilo" <<'EOF'
unit lim1m;
access stdin.read;
entry main returns i32
    bind b of text = stdin.read_all(1048576);
    when text.len(b) == 1048576 then
        when text.byte_at(b, 0) == 97 then
            when text.byte_at(b, 1048575) == 97 then
                give 0;
            end
        end
    end
    give 1;
end
EOF
run_bin "$cc" < "$tmp/src.dilo" > "$tmp/lim1m" && chmod +x "$tmp/lim1m"
head -c 1048576 /dev/zero | tr '\000' 'a' | run_bin "$tmp/lim1m"
rc=0; head -c 1048577 /dev/zero | tr '\000' 'a' | run_bin "$tmp/lim1m" || rc=$?; [ "$rc" -eq 6 ]
count=$((count+1))

# Negative and > 1 MiB max_bytes trap exit 6.
printf 'unit lim_neg;\naccess stdin.read;\nentry main returns i32 bind b of text = stdin.read_all(-1); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 6 "$tmp/expected"
printf 'unit lim_big;\naccess stdin.read;\nentry main returns i32 bind b of text = stdin.read_all(1048577); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 6 "$tmp/expected"

# Denied capability, type, and arity checks for stdin.read, stderr.write, and text.*.
printf 'unit no_in;\nentry main returns i32 bind b of text = stdin.read_all(10); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared access stdin.read'
printf 'unit no_in_r;\nroutine f() returns text give stdin.read_all(10); end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared access stdin.read'
printf 'unit no_err;\nentry main returns i32 stderr.write("x"); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared access stderr.write'
printf 'unit dup_in;\naccess stdin.read;\naccess stdin.read;\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'duplicate access declaration'
printf 'unit dup_err;\naccess stderr.write;\naccess stderr.write;\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'duplicate access declaration'
printf 'unit err_int;\naccess stderr.write;\nentry main returns i32 stderr.write(1); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected text'
printf 'unit in_i32;\naccess stdin.read;\nentry main returns i32 bind n of i32 = 1; bind b of text = stdin.read_all(n); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit len_int;\nentry main returns i32 when text.len(1) == 0 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected text'
printf 'unit len_2;\nentry main returns i32 when text.len("a", 1) == 0 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 "expected ')'"
printf 'unit ba_i32;\nentry main returns i32 bind i of i32 = 0; give text.byte_at("a", i); end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit ba_1;\nentry main returns i32 give text.byte_at("a"); end\n' > "$tmp/src.dilo"
expect_err 2 "expected ','"
printf 'unit sl_i32;\nentry main returns i32 bind i of i32 = 0; when text.slice("a", i, 1) == "" then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit sl_2;\nentry main returns i32 when text.slice("a", 0) == "" then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 "expected ','"
printf 'unit mod_bad;\nentry main returns i32 when text.nope("a") == 0 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'unsupported call'
printf 'unit mod_out_expr;\naccess stdout.write;\nentry main returns i32 bind x of i32 = stdout.write("a"); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'unsupported call'

# Real Diloscript lexer demonstrator (bootstrap/dilocc0/lex_demo.dilo): determinism + 5 input shapes.
run_bin "$cc" < bootstrap/dilocc0/lex_demo.dilo > "$tmp/lex_a"
run_bin "$cc" < bootstrap/dilocc0/lex_demo.dilo > "$tmp/lex_b"
cmp "$tmp/lex_a" "$tmp/lex_b"
chmod +x "$tmp/lex_a"
count=$((count+1))

# 1) Diloscript source.
run_bin "$tmp/lex_a" < examples/square.dilo > "$tmp/lo" 2> "$tmp/le"
[ ! -s "$tmp/le" ]
grep -qx 'ID routine' "$tmp/lo"
grep -qx 'ID square' "$tmp/lo"
grep -qx 'INT 100' "$tmp/lo"
grep -qx 'PUNCT ;' "$tmp/lo"
count=$((count+1))

# 2) Different arbitrary input.
printf '_foo123 = 45 + (67);\n' | run_bin "$tmp/lex_a" > "$tmp/lo" 2> "$tmp/le"
[ ! -s "$tmp/le" ]
printf 'ID _foo123\nPUNCT =\nINT 45\nPUNCT +\nPUNCT (\nINT 67\nPUNCT )\nPUNCT ;\n' > "$tmp/lex_exp"
cmp "$tmp/lex_exp" "$tmp/lo"
count=$((count+1))

# 3) Empty input.
run_bin "$tmp/lex_a" < /dev/null > "$tmp/lo" 2> "$tmp/le"
[ ! -s "$tmp/lo" ]
[ ! -s "$tmp/le" ]
count=$((count+1))

# 4) UTF-8 bytes & unsupported characters -> stdout has valid tokens, stderr reports BAD bytes, exit 2.
rc=0
printf 'caf\303\251@1' | run_bin "$tmp/lex_a" > "$tmp/lo" 2> "$tmp/le" || rc=$?
[ "$rc" -eq 2 ]
printf 'ID caf\nINT 1\n' > "$tmp/lex_exp"
cmp "$tmp/lex_exp" "$tmp/lo"
printf 'BAD \303\nBAD \251\nBAD @\n' > "$tmp/lex_err"
cmp "$tmp/lex_err" "$tmp/le"
count=$((count+1))

# 5) Long input (50,000 bytes = 10,000 x 'x1+2 ' -> 30,000 tokens).
{
    i=0
    while [ "$i" -lt 10000 ]; do
        printf 'x1+2 '
        i=$((i+1))
    done
} > "$tmp/long_lex_in"
run_bin "$tmp/lex_a" < "$tmp/long_lex_in" > "$tmp/lo" 2> "$tmp/le"
[ ! -s "$tmp/le" ]
[ "$(wc -l < "$tmp/lo")" -eq 30000 ]
[ "$(head -n 1 "$tmp/lo")" = 'ID x1' ]
[ "$(tail -n 1 "$tmp/lo")" = 'INT 2' ]
count=$((count+1))

# 15. Bounded native bytes buffers, aliasing, irreversible freeze, binary output, and elf_gen_demo.dilo.

# All 256 byte values written via push_u8, checked via byte_at, frozen, and emitted intact via stdout.write.
cat > "$tmp/src.dilo" <<'EOF'
unit bytes_256;
access stdout.write;
entry main returns i32
    bind b of bytes = bytes.alloc(256);
    vary i of i32 = 0;
    while i < 256 do
        bytes.push_u8(b, i);
        i = i + 1;
    end
    when bytes.len(b) != 256 then give 9; end
    when bytes.cap(b) != 256 then give 10; end
    vary j of i64 = 0;
    while j < 256 do
        when bytes.byte_at(b, j) != 0 then
            when j == 0 then give 11; end
        end
        when j == 255 then
            when bytes.byte_at(b, j) != 255 then give 12; end
        end
        j = j + 1;
    end
    bind out of text = bytes.freeze(b);
    when text.len(out) != 256 then give 13; end
    stdout.write(out);
    give 0;
end
EOF
: > "$tmp/all256"
i=0
while [ "$i" -lt 256 ]; do
    oct=$(printf '%03o' "$i")
    printf "\\$oct" >> "$tmp/all256"
    i=$((i+1))
done
compile_and_run 0 "$tmp/all256"

# Little-endian push_u32_le/patch_u32_le (incl. u32 max 0xffffffff), alias sharing, recursion, mixed params,
# frozen view lifetime across subsequent calls & allocations, and idempotent freeze.
cat > "$tmp/src.dilo" <<'EOF'
unit bytes_abi;
access stdout.write;
routine fill_rec(b of bytes, n of i32) returns void
    when n <= 0 then give; end
    bytes.push_u8(b, 64 + n);
    fill_rec(b, n - 1);
end
routine mix_and_freeze(tag of i32, b of bytes, pad of i64, flag of bool, suffix of text) returns text
    when flag then
        bytes.push_slice(b, suffix);
    end
    when tag + 1 == 2 then
        when pad == 5000000000 then
            give bytes.freeze(b);
        end
    end
    give "";
end
entry main returns i32
    bind b of bytes = bytes.alloc(32);
    bind a of bytes = b;
    bytes.push_u32_le(b, 305419896);
    when bytes.byte_at(a, 0) != 120 then give 9; end
    when bytes.byte_at(a, 1) != 86 then give 10; end
    when bytes.byte_at(a, 2) != 52 then give 11; end
    when bytes.byte_at(a, 3) != 18 then give 12; end
    bytes.push_u32_le(a, 0);
    bytes.patch_u32_le(b, 4, 4294967295);
    when bytes.byte_at(b, 4) != 255 then give 13; end
    when bytes.byte_at(b, 7) != 255 then give 14; end
    bytes.patch_u32_le(a, 0, 1145258561);
    fill_rec(a, 3);
    bind view1 of text = mix_and_freeze(1, b, 5000000000, true, "!\n");
    bind other of bytes = bytes.alloc(64);
    bytes.push_slice(other, "NOISE");
    bind view2 of text = bytes.freeze(a);
    when view1 != view2 then give 15; end
    when bytes.len(b) != 13 then give 16; end
    stdout.write(text.slice(view1, 0, 4));
    stdout.write(text.slice(view1, 8, 13));
    give 0;
end
EOF
printf 'ABCDCBA!\n' > "$tmp/expected"
compile_and_run 0 "$tmp/expected"

# Zero-capacity buffer valid ops and exact 4 MiB - 32B single allocation & cumulative budget.
: > "$tmp/expected"
cat > "$tmp/src.dilo" <<'EOF'
unit bytes_zero;
entry main returns i32
    bind b of bytes = bytes.alloc(0);
    when bytes.len(b) != 0 then give 9; end
    when bytes.cap(b) != 0 then give 10; end
    bytes.push_slice(b, "");
    when bytes.freeze(b) != "" then give 11; end
    give 0;
end
EOF
compile_and_run 0 "$tmp/expected"

printf 'unit b_max;\nentry main returns i32 bind b of bytes = bytes.alloc(4194272); when bytes.cap(b) == 4194272 then give 0; end give 1; end\n' > "$tmp/src.dilo"
compile_and_run 0 "$tmp/expected"
printf 'unit b_over1;\nentry main returns i32 bind b of bytes = bytes.alloc(4194273); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit b_neg;\nentry main returns i32 bind b of bytes = bytes.alloc(-1); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit b_huge;\nentry main returns i32 bind b of bytes = bytes.alloc(4194305); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"

# Cumulative budget: 2 x (2097120 + 32B header) = 4,194,304 exact succeeds; one more alloc(0) exits 7.
cat > "$tmp/src.dilo" <<'EOF'
unit b_cum_ok;
entry main returns i32
    bind a of bytes = bytes.alloc(2097120);
    bind b of bytes = bytes.alloc(2097120);
    when bytes.cap(a) + bytes.cap(b) == 4194240 then give 0; end
    give 1;
end
EOF
compile_and_run 0 "$tmp/expected"
cat > "$tmp/src.dilo" <<'EOF'
unit b_cum_fail;
entry main returns i32
    bind a of bytes = bytes.alloc(2097120);
    bind b of bytes = bytes.alloc(2097120);
    bind c of bytes = bytes.alloc(0);
    give 0;
end
EOF
compile_and_run 7 "$tmp/expected"

# Freeze irreversibility across aliases (all 4 mutators reject with exit 7, including empty push_slice).
printf 'unit frz_u8;\nentry main returns i32 bind a of bytes = bytes.alloc(8); bind b of bytes = a; bind t of text = bytes.freeze(b); bytes.push_u8(a, 1); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit frz_u32;\nentry main returns i32 bind a of bytes = bytes.alloc(8); bind b of bytes = a; bind t of text = bytes.freeze(a); bytes.push_u32_le(b, 1); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit frz_sl;\nentry main returns i32 bind a of bytes = bytes.alloc(8); bind b of bytes = a; bind t of text = bytes.freeze(b); bytes.push_slice(a, ""); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit frz_pt;\nentry main returns i32 bind a of bytes = bytes.alloc(8); bytes.push_u32_le(a, 0); bind b of bytes = a; bind t of text = bytes.freeze(a); bytes.patch_u32_le(b, 0, 1); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit frz_z;\nentry main returns i32 bind a of bytes = bytes.alloc(0); bind t of text = bytes.freeze(a); bytes.push_slice(a, ""); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"

# Capacity and value range traps (exit 7) and bounds/patch offset traps (exit 5).
printf 'unit cap_u8;\nentry main returns i32 bind b of bytes = bytes.alloc(0); bytes.push_u8(b, 0); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit cap_u32;\nentry main returns i32 bind b of bytes = bytes.alloc(3); bytes.push_u32_le(b, 0); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit cap_sl;\nentry main returns i32 bind b of bytes = bytes.alloc(2); bytes.push_slice(b, "abc"); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit val_u8_n;\nentry main returns i32 bind b of bytes = bytes.alloc(4); bytes.push_u8(b, -1); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit val_u8_p;\nentry main returns i32 bind b of bytes = bytes.alloc(4); bytes.push_u8(b, 256); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit val_u32_n;\nentry main returns i32 bind b of bytes = bytes.alloc(4); bytes.push_u32_le(b, -1); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit val_u32_p;\nentry main returns i32 bind b of bytes = bytes.alloc(4); bytes.push_u32_le(b, 4294967296); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit val_pt_n;\nentry main returns i32 bind b of bytes = bytes.alloc(4); bytes.push_u32_le(b, 0); bytes.patch_u32_le(b, 0, -1); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit val_pt_p;\nentry main returns i32 bind b of bytes = bytes.alloc(4); bytes.push_u32_le(b, 0); bytes.patch_u32_le(b, 0, 4294967296); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 7 "$tmp/expected"
printf 'unit oob_ba_n;\nentry main returns i32 bind b of bytes = bytes.alloc(4); give bytes.byte_at(b, -1); end\n' > "$tmp/src.dilo"
compile_and_run 5 "$tmp/expected"
printf 'unit oob_ba_e;\nentry main returns i32 bind b of bytes = bytes.alloc(4); give bytes.byte_at(b, 0); end\n' > "$tmp/src.dilo"
compile_and_run 5 "$tmp/expected"
printf 'unit oob_pt_n;\nentry main returns i32 bind b of bytes = bytes.alloc(4); bytes.push_u32_le(b, 0); bytes.patch_u32_le(b, -1, 0); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 5 "$tmp/expected"
printf 'unit oob_pt_3;\nentry main returns i32 bind b of bytes = bytes.alloc(4); bytes.push_u8(b, 1); bytes.push_u8(b, 2); bytes.push_u8(b, 3); bytes.patch_u32_le(b, 0, 0); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 5 "$tmp/expected"
printf 'unit oob_pt_1;\nentry main returns i32 bind b of bytes = bytes.alloc(4); bytes.push_u32_le(b, 0); bytes.patch_u32_le(b, 1, 0); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 5 "$tmp/expected"
printf 'unit oob_pt_max;\nentry main returns i32 bind b of bytes = bytes.alloc(4); bytes.push_u32_le(b, 0); bytes.patch_u32_le(b, 9223372036854775807, 0); give 0; end\n' > "$tmp/src.dilo"
compile_and_run 5 "$tmp/expected"

# Compile-time rejections for bytes (exit 2, stderr, 0 stdout bytes).
printf 'unit b_ret_e;\nentry main returns bytes give bytes.alloc(0); end\n' > "$tmp/src.dilo"
expect_err 2 'entry must return i32'
printf 'unit b_eq;\nentry main returns i32 bind a of bytes = bytes.alloc(0); bind b of bytes = bytes.alloc(0); when a == b then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit b_add;\nentry main returns i32 bind a of bytes = bytes.alloc(0); bind b of bytes = a + a; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected integer'
printf 'unit b_lt;\nentry main returns i32 bind a of bytes = bytes.alloc(0); when a < a then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected integer'
printf 'unit b_cond;\nentry main returns i32 bind a of bytes = bytes.alloc(0); when a then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected bool'
printf 'unit b_write;\naccess stdout.write;\nentry main returns i32 bind a of bytes = bytes.alloc(0); stdout.write(a); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected text'
printf 'unit b_no_acc;\nentry main returns i32 bind a of bytes = bytes.alloc(0); stdout.write(bytes.freeze(a)); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'undeclared access stdout.write'
printf 'unit b_pu8_t;\nentry main returns i32 bind a of bytes = bytes.alloc(4); bind x of i64 = 1; bytes.push_u8(a, x); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit b_pu32_t;\nentry main returns i32 bind a of bytes = bytes.alloc(4); bind x of i32 = 1; bytes.push_u32_le(a, x); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'
printf 'unit b_expr_stmt;\nentry main returns i32 bind a of bytes = bytes.alloc(4); bind x of i32 = bytes.push_u8(a, 1); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'unsupported call'
printf 'unit b_stmt_expr;\nentry main returns i32 bytes.alloc(4); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'unsupported call'
printf 'unit b_nope;\nentry main returns i32 bind a of bytes = bytes.alloc(4); bind x of i64 = bytes.nope(a); give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'unsupported call'
printf 'unit b_from_t;\nentry main returns i32 bind a of bytes = "hi"; give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch'

# Diloscript ELF generator demonstrator (bootstrap/dilocc0/elf_gen_demo.dilo): determinism + 4 messages.
run_bin "$cc" < bootstrap/dilocc0/elf_gen_demo.dilo > "$tmp/eg_a"
run_bin "$cc" < bootstrap/dilocc0/elf_gen_demo.dilo > "$tmp/eg_b"
cmp "$tmp/eg_a" "$tmp/eg_b"
chmod +x "$tmp/eg_a"
count=$((count+1))

printf 'Hello, ELF!\n' | run_bin "$tmp/eg_a" > "$tmp/g1"
printf 'Hello, ELF!\n' | run_bin "$tmp/eg_a" > "$tmp/g2"
cmp "$tmp/g1" "$tmp/g2"
[ "$(head -c 4 "$tmp/g1" | od -An -tx1 | tr -d ' \n')" = '7f454c46' ]
chmod +x "$tmp/g1"
printf 'Hello, ELF!\n' > "$tmp/exp"
run_bin "$tmp/g1" > "$tmp/out"
cmp "$tmp/exp" "$tmp/out"
count=$((count+1))

: > "$tmp/exp"
run_bin "$tmp/eg_a" < /dev/null > "$tmp/g0"
chmod +x "$tmp/g0"
[ "$(wc -c < "$tmp/g0")" -eq 188 ]
run_bin "$tmp/g0" > "$tmp/out"
cmp "$tmp/exp" "$tmp/out"
count=$((count+1))

printf 'caf\303\251\000end\n' > "$tmp/exp"
run_bin "$tmp/eg_a" < "$tmp/exp" > "$tmp/gu"
chmod +x "$tmp/gu"
run_bin "$tmp/gu" > "$tmp/out"
cmp "$tmp/exp" "$tmp/out"
count=$((count+1))

{
    i=0
    while [ "$i" -lt 500 ]; do
        printf '0123456789'
        i=$((i+1))
    done
} > "$tmp/exp"
run_bin "$tmp/eg_a" < "$tmp/exp" > "$tmp/gl"
chmod +x "$tmp/gl"
run_bin "$tmp/gl" > "$tmp/out"
cmp "$tmp/exp" "$tmp/out"
count=$((count+1))

# Compiler I/O errors exit 1.
rc=0
run_bin "$cc" 0>/dev/null > "$tmp/prog" 2> "$tmp/err" || rc=$?
[ "$rc" -eq 1 ]; [ ! -s "$tmp/prog" ]
printf 'io error: read failed\n' > "$tmp/expected"
cmp "$tmp/expected" "$tmp/err"
count=$((count+1))
rc=0
run_bin "$cc" < examples/hello.dilo 1</dev/null 2> "$tmp/err" || rc=$?
[ "$rc" -eq 1 ]
count=$((count+1))

[ "$count" -eq 308 ]
printf '%s/308 checks passed\n' "$count"
