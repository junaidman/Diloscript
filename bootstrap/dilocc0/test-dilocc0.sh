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
expect_err 2 'duplicate access stdout.write'

printf 'unit bad_call;\naccess stdout.write;\nentry main returns i32\n  stderr.write("x");\n  give 0;\nend\n' > "$tmp/src.dilo"
expect_err 2 'unsupported call'

printf 'unit bad_ret;\nentry main returns i64 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'unsupported type'

printf 'unit bad_bind_type;\nentry main returns i32 bind x of i64 = 1; give 0; end\n' > "$tmp/src.dilo"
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
expect_err 2 'type mismatch: expected i32'

printf 'unit give_bool;\nentry main returns i32 give true; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected i32'

printf 'unit neg_bool;\nentry main returns i32 when -true then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected i32'

printf 'unit not_i32;\nentry main returns i32 when not 1 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected bool'

printf 'unit cmp_chain;\nentry main returns i32 when 1 == 2 == 3 then give 0; end give 1; end\n' > "$tmp/src.dilo"
expect_err 2 'type mismatch: expected i32'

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
expect_err 2 "expected ';'"

printf 'unit mod_op;\nentry main returns i32 give 10 %% 2; end\n' > "$tmp/src.dilo"
expect_err 2 "expected ';'"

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

# Existing unsupported repository examples must fail cleanly with clear diagnostics.
for ex in examples/square.dilo examples/filter.dilo examples/reject-network.dilo examples/reject-secret.dilo; do
    cp "$ex" "$tmp/src.dilo"
    expect_err 2 'unsupported type'
done

# Input size boundary: > 65,536 bytes rejected.
head -c 65537 /dev/zero | tr '\000' ' ' > "$tmp/src.dilo"
expect_err 2 'input exceeds 65536 bytes'

# Token count boundary: > 4,094 non-EOF tokens rejected.
{
    printf 'unit tok;\nentry main returns i32\n  give 1'
    i=0
    while [ "$i" -lt 2050 ]; do
        printf '+1'
        i=$((i+1))
    done
    printf ';\nend\n'
} > "$tmp/src.dilo"
expect_err 2 'too many tokens'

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
expect_err 2 'type mismatch: expected i32'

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

printf 'unit rtn_bad_ret;\nroutine f() returns i64 give 1; end\nentry main returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 'unsupported type'

printf 'unit rtn_unclosed;\nroutine f() returns i32 give 1;\n' > "$tmp/src.dilo"
expect_err 2 "expected 'end'"

printf 'unit entry_params;\nentry main(x of i32) returns i32 give 0; end\n' > "$tmp/src.dilo"
expect_err 2 "expected 'returns'"

# Compiler I/O errors exit 1.
rc=0
run_bin "$cc" 0>/dev/null > "$tmp/prog" 2> "$tmp/err" || rc=$?
[ "$rc" -eq 1 ]; [ ! -s "$tmp/prog" ]
count=$((count+1))
rc=0
run_bin "$cc" < examples/hello.dilo 1</dev/null 2> "$tmp/err" || rc=$?
[ "$rc" -eq 1 ]
count=$((count+1))

[ "$count" -eq 105 ]
printf '%s/105 checks passed\n' "$count"
