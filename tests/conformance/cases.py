"""Black-box cases for the native stage0 subset. See CASES.md for test intent."""

from model import Case


OUT = "access stdout.write;\n"
IO = OUT + "access stdin.read;\naccess stderr.write;\n"


def program(body, prelude=""):
    return f"unit c;\n{prelude}entry main returns i32\n{body}\nend\n"


def invalid(name, source, position, message):
    return Case(name, source, reject=f"{position}: error: {message}\n".encode())


def arithmetic():
    for width in (32, 64):
        kind = f"i{width}"
        lo = -(1 << (width - 1))
        hi = -lo - 1
        yield Case(f"wrap-{kind}", program(f"""\
bind low of {kind} = {lo};
bind high of {kind} = 000{hi};
when low - 1 != high then give 1; end
when high + 1 != low then give 2; end
when high * 2 != -2 then give 3; end
when -low != low then give 4; end
when low / 1 != low then give 5; end
when low % 1 != 0 then give 6; end
give 42;"""), status=42)

        # Across the sign bit, at equality and in reverse order. All six
        # relations are evaluated by the native program, including false cases.
        for order, lhs, rhs in (("lt", lo, hi), ("eq", lo, lo), ("gt", hi, lo)):
            checks = [f"bind a of {kind} = {lhs};", f"bind b of {kind} = {rhs};"]
            relations = (("<", lhs < rhs), ("<=", lhs <= rhs), ("==", lhs == rhs),
                         ("!=", lhs != rhs), (">=", lhs >= rhs), (">", lhs > rhs))
            for index, (op, expected) in enumerate(relations, 1):
                condition = f"a {op} b"
                if expected:
                    condition = f"not ({condition})"
                checks.append(f"when {condition} then give {index}; end")
            yield Case(f"compare-{kind}-{order}", program("\n".join(checks + ["give 42;"])),
                       status=42)

        divisor = 1 << (width // 2)
        quotient, remainder = divmod(hi, divisor)
        for left, right, signs in ((1, 1, "pp"), (1, -1, "pn"), (-1, 1, "np"), (-1, -1, "nn")):
            yield Case(f"signed-{kind}-{signs}", program(f"""\
bind a of {kind} = {hi * left};
bind b of {kind} = {divisor * right};
when a / b != {quotient * left * right} then give 1; end
when a % b != {remainder * left} then give 2; end
when b / a != 0 then give 3; end
when b % a != b then give 4; end
give 42;"""), status=42)

        for name, op in (("div", "/"), ("rem", "%")):
            for reason, divisor, code in (("zero", 0, 3), ("overflow", -1, 4)):
                yield Case(f"trap-{kind}-{name}-{reason}", program(f"""\
bind a of {kind} = {lo};
bind b of {kind} = {divisor};
stdout.write("before");
bind result of {kind} = a {op} b;
stdout.write("after");
give 0;""", OUT), stdout=b"before", status=code)

        for label, value, col, message in (
            ("positive", hi + 1, 17, f"integer literal out of {kind} range"),
            ("negative", lo - 1, 18, "integer literal out of range" if width == 64
             else "integer literal out of i32 range"),
            ("parenthesized", f"-({-lo})", 19, f"integer literal out of {kind} range"),
        ):
            yield invalid(f"literal-{kind}-{label}",
                          program(f"bind x of {kind} = {value};\ngive 0;"),
                          f"3:{col}", message)

    yield Case("exit-low-byte", program("give -257;"), status=255)
    yield Case("precedence-product-sum", program("give 101 - 20 / 3 * 5 % 7 - -(4 + 2) * 3;"),
               status=117)
    for name, condition in (
        ("unary", "not false == true"),
        ("left-equality", "1 == 2 == false"),
        ("rhs-positive", "2 < 3 == 4 < 5"),
        ("rhs-positive-grouped", "2 < 3 == (4 < 5)"),
        ("rhs-negative", "false != -2 < -1"),
        ("rhs-negative-grouped", "false != (-2 < -1)"),
    ):
        yield Case(f"precedence-{name}", program(f"when {condition} then give 42; end give 99;"),
                   status=42)

    # Each grouped control must agree with the ungrouped comparison.
    # Use distinct outcomes so a constant Boolean result cannot pass.
    for name, lhs, op, rhs, expected in (
        ("le", "true", "==", "-4 <= -4", True),
        ("gt", "true", "==", "-4 > -3", False),
        ("ge", "false", "!=", "-5 >= -4", False),
        ("negated-sum", "false", "!=", "-(1 + 2) < 0", True),
        ("i64-min", "true", "==", "-9223372036854775808 < -1", True),
    ):
        for suffix, operand in (("", rhs), ("-grouped", f"({rhs})")):
            condition = f"{lhs} {op} {operand}"
            yield Case(f"precedence-rhs-{name}{suffix}",
                       program(f"when {condition} then give 42; end give 99;"),
                       status=42 if expected else 99)


def calls_and_scopes():
    yield Case("recursive-live-frames", """\
unit frames;
routine total(n of i64) returns i64
    when n == 0 then give 0; end
    bind saved of i64 = n + 4294967296;
    bind rest of i64 = total(n - 1);
    give rest + saved;
end
entry main returns i32
    when total(512) == 2199023386880 then give 42; end
    give 1;
end
""", status=42)
    yield Case("mutual-forward-slices", """\
unit parity;
access stdout.write;
routine even(s of text) returns text
    when text.len(s) == 1 then give s; end
    give odd(text.slice(s, 1, text.len(s)));
end
routine odd(s of text) returns text
    when text.len(s) == 1 then give "odd"; end
    give even(text.slice(s, 1, text.len(s)));
end
entry main returns i32
    stdout.write(even("01234"));
    stdout.write(even("012345"));
    give 0;
end
""", stdout=b"4odd")
    yield Case("arguments-effect-order", """\
unit order;
access stdout.write;
routine mark(b of bytes, n of i32) returns i32
    bytes.push_u8(b, n);
    give n;
end
routine mix(b of bytes, a of i32, wide of i64, x of text, flag of bool,
            c of i32, y of text, d of i32) returns i32
    when not flag then give 1; end
    when wide != 4294967297 then give 2; end
    stdout.write(x);
    stdout.write(bytes.freeze(b));
    stdout.write(y);
    give a - c + d;
end
entry main returns i32
    bind b of bytes = bytes.alloc(3);
    give mix(b, mark(b, 65), 4294967297, "[", true, mark(b, 66), "]", mark(b, 67));
end
""", stdout=b"[ABC]", status=66)
    yield Case("arguments-stack-reuse", """\
unit stack;
routine last(a of i32, b of i32, c of i32, d of i32,
             e of i32, f of i32, g of i32, h of i32) returns i32
    give h + a;
end
entry main returns i32
    vary i of i32 = 0;
    while i < 100000 do
        last(1, 2, 3, 4, 5, 6, 7, i);
        i = last(1, 2, 3, 4, 5, 6, 7, i);
    end
    give i / 1000;
end
""", status=100)
    yield Case("loop-nested-rebinding", program("""\
vary i of i32 = 0;
vary sum of i32 = 0;
while false do give 1 / 0; end
while i < 5 do
    vary j of i32 = 0;
    while j <= i do
        when j == i then
            bind step of text = "Z";
            sum = sum + text.byte_at(step, 0);
        otherwise
            bind step of i32 = 1;
            sum = sum + step;
        end
        j = j + 1;
    end
    bind step of bool = j == i + 1;
    when not step then give 77; end
    i = i + 1;
end
bind j of i32 = 100;
give sum / 10 + j;"""), status=146)

    routine = "routine f(a of i32) returns i32 give a; end\n"
    for label, expr, col, message in (
        ("few", "f()", 8, "wrong argument count"),
        ("many", "f(3, 4)", 9, "wrong argument count"),
        ("type", "f(false)", 13, "type mismatch"),
        ("entry", "main()", 6, "cannot call entry point as routine"),
        ("unknown", "unknown()", 6, "unknown routine"),
    ):
        yield invalid(f"call-{label}", program(f"give {expr};", routine), f"4:{col}", message)
    yield invalid("parameter-duplicate",
                  program("give 1;", "routine f(a of i32, a of i32) returns i32 give a; end\n"),
                  "2:21", "duplicate parameter name")
    yield invalid("parameter-assignment",
                  program("give 1;", "routine f(a of i32) returns i32 a = 1; give a; end\n"),
                  "2:33", "cannot assign to immutable binding")

    for name, body, location, message in (
        ("self-init", "bind a of i32 = a;\ngive 0;", "3:17", "undeclared variable"),
        ("after-branch", "when true then\nbind x of i32 = 42;\nend\ngive x;",
         "6:6", "undeclared variable"),
        ("sibling", "when false then bind x of i32 = 1; otherwise give x; end\ngive 0;",
         "3:51", "undeclared variable"),
        ("after-loop", "while false do bind x of i32 = 1; end\nx = 2;\ngive 0;",
         "4:1", "undeclared variable"),
        ("shadow", "bind x of i32 = 1;\nwhen true then bind x of i32 = 2; end\ngive x;",
         "4:21", "duplicate variable declaration"),
        ("immutable", "bind x of i32 = 1;\nwhen false then x = 3; end\ngive x;",
         "4:17", "cannot assign to immutable binding"),
        ("loop-return", "while false do give 1; end", "5:1", "missing give statement on some path"),
    ):
        yield invalid(f"scope-{name}", program(body), location, message)


def text_and_io():
    yield Case("text-escapes-comments", program(
        r'stdout.write("// \"\\\t\r\n"); // café' + "\r\n" +
        'stdout.write(text.slice("A🙂Z", 1, 5));\r' +
        'stdout.write("");\ngive 0;', OUT).rstrip() + "// no final newline",
        stdout=b'// "\\\t\r\n\xf0\x9f\x99\x82')
    yield Case("text-raw-literal-bytes",
               program('stdout.write("X");\ngive 0;', OUT).encode().replace(b"X", b"\x80\xff"),
               stdout=b"\x80\xff")
    yield Case("text-slice-identity", program("""\
bind a of text = stdin.read_all(8);
bind b of text = text.slice(a, 1, 7);
when b != "sample" then give 1; end
when b == "samplE" then give 2; end
when b == "sampl" then give 3; end
when text.slice(b, 6, 6) != "" then give 4; end
stdout.write(text.slice(b, 1, 5));
stderr.write(text.slice(a, 7, 8));
give 0;""", IO), stdin=b"\x00sample\xff", stdout=b"ampl", stderr=b"\xff")

    for name, expr in (
        ("negative-index", 'text.byte_at("a", -1)'),
        ("past-last", 'text.byte_at("a", 1)'),
        ("empty", 'text.byte_at("", 0)'),
        ("negative-start", 'text.len(text.slice("abc", -1, 0))'),
        ("reversed", 'text.len(text.slice("abc", 2, 1))'),
        ("huge-end", 'text.len(text.slice("abc", 0, 9223372036854775807))'),
    ):
        kind = "i32" if expr.startswith("text.byte_at") else "i64"
        yield Case(f"text-bounds-{name}", program(f"bind unused of {kind} = {expr};\ngive 0;"),
                   status=5)

    # The second read at EOF must preserve the first read and its last byte.
    full = bytes(range(256)) * 4096
    source = program("""\
bind data of text = stdin.read_all(1048576);
bind tail of text = text.slice(data, 1048572, 1048576);
bind eof of text = stdin.read_all(1048576);
when eof != "" then give 1; end
stdout.write(tail);
stderr.write(text.slice(data, 0, 4));
give text.byte_at(data, 1048575);""", IO)
    yield Case("stdin-exact-arena", source, stdin=full, stdout=full[-4:],
               stderr=full[:4], status=255)
    yield Case("stdin-over-arena", source, stdin=full + b"!", status=6)
    for name, cap, data, status in (
        ("empty", 0, b"", 0),
        ("zero-full", 0, b"\0", 6),
        ("negative", -1, b"", 6),
        ("cap-over", 1048577, b"", 6),
    ):
        yield Case(f"stdin-{name}", program(f"stdout.write(stdin.read_all({cap}));\ngive 0;", IO),
                   stdin=data, status=status)


def buffers():
    yield Case("bytes-alias-return", """\
unit alias;
access stdout.write;
routine append(b of bytes, value of i64) returns bytes
    bytes.push_u32_le(b, value);
    give b;
end
entry main returns i32
    bind b of bytes = bytes.alloc(9);
    bytes.push_u8(b, 255);
    vary alias of bytes = append(b, 4294967295);
    alias = append(alias, 0);
    bytes.patch_u32_le(alias, 1, 305419896);
    bytes.patch_u32_le(b, 5, 2147483648);
    when bytes.len(b) != 9 then give 1; end
    when bytes.cap(alias) != 9 then give 2; end
    bind view of text = bytes.freeze(alias);
    bind other of bytes = bytes.alloc(9);
    bytes.push_slice(other, view);
    when bytes.freeze(b) != bytes.freeze(other) then give 3; end
    stdout.write(view);
    give bytes.byte_at(alias, 8);
end
""", stdout=b"\xff\x78\x56\x34\x12\0\0\0\x80", status=128)

    for name, operation in (
        ("byte", "push_u8(b, 1)"),
        ("word", "push_u32_le(b, 1)"),
        ("empty", 'push_slice(b, "")'),
        ("patch", "patch_u32_le(b, 0, 1)"),
    ):
        yield Case(f"bytes-frozen-{name}", program(f"""\
bind b of bytes = bytes.alloc(8);
bytes.push_slice(b, "live");
bind alias of bytes = b;
stdout.write(bytes.freeze(alias));
bytes.{operation};
give 0;""", OUT), stdout=b"live", status=7)

    for name, operation, status in (
        ("negative-u8", "bytes.push_u8(b, -1);", 7),
        ("high-u8", "bytes.push_u8(b, 256);", 7),
        ("negative-u32", "bytes.push_u32_le(b, -1);", 7),
        ("high-u32", "bytes.push_u32_le(b, 4294967296);", 7),
        ("patch-value", "bytes.patch_u32_le(b, 0, 4294967296);", 7),
        ("patch-negative", "bytes.patch_u32_le(b, -1, 0);", 5),
        ("patch-unwritten", "bytes.patch_u32_le(b, 1, 0);", 5),
        ("patch-huge", "bytes.patch_u32_le(b, 9223372036854775807, 0);", 5),
        ("read-unwritten", "give bytes.byte_at(b, 4);", 5),
        ("read-negative", "give bytes.byte_at(b, -1);", 5),
        ("slice-too-long", 'bytes.push_slice(b, "12345");', 7),
        ("word-too-long", "bytes.push_u8(b, 1); bytes.push_u32_le(b, 0);", 7),
        ("byte-too-long", "bytes.push_u32_le(b, 0); bytes.push_u8(b, 0);", 7),
    ):
        yield Case(f"bytes-{name}", program(
            'bind b of bytes = bytes.alloc(8);\nbytes.push_slice(b, "ABCD");\n' +
            operation + "\ngive 0;"), status=status)

    for label, cap, status in (("negative", -1, 7), ("max", 4194272, 0),
                               ("over", 4194273, 7), ("huge", 9223372036854775807, 7)):
        yield Case(f"bytes-alloc-{label}", program(
            f"bind b of bytes = bytes.alloc({cap});\n"
            f"when bytes.cap(b) != {cap} then give 1; end\ngive 0;"),
            status=status)

    # First buffer costs 40 bytes (32 + align8(1)). Headers count even at cap 0.
    for label, cap, status in (("exact", 4194200, 0), ("over", 4194201, 7)):
        yield Case(f"bytes-budget-{label}", program(f"""\
bind first of bytes = bytes.alloc(1);
bytes.push_u8(first, 42);
bind second of bytes = bytes.alloc({cap});
bind empty of bytes = bytes.alloc(0);
when bytes.byte_at(first, 0) != 42 then give 1; end
when bytes.freeze(empty) != "" then give 2; end
give 0;"""), status=status)


def capabilities():
    yield invalid("access-stdout-in-unused",
                  program("give 0;", "access stderr.write;\nroutine never() returns void\n"
                          'stdout.write("");\nend\n'),
                  "4:8", "undeclared access stdout.write")
    yield invalid("access-stderr-dead-path",
                  program('when false then stderr.write("no"); end\ngive 1;', OUT),
                  "4:24", "undeclared access stderr.write")
    yield invalid("access-stdin-zero",
                  program("bind ignored of text = stdin.read_all(0);\ngive 0;"),
                  "3:30", "undeclared access stdin.read")
    yield invalid("access-duplicate", program("give 0;", OUT + OUT),
                  "3:20", "duplicate access declaration")
    yield invalid("access-unknown", program("give 0;", OUT + "access network.send;\n"),
                  "3:8", "unsupported access declaration")
    yield invalid("access-unknown-call", program('give 0;\nnetwork.send("a");'),
                  "4:1", "unsupported call")
    yield invalid("access-unfrozen", program("stdout.write(bytes.alloc(0));\ngive 0;", OUT),
                  "4:28", "type mismatch: expected text")


def malformed():
    yield invalid("syntax-empty", "", "1:1", "expected 'unit'")
    yield invalid("syntax-trailing", program("give 0;") + "entry other returns i32 give 0; end\n",
                  "5:1", "unexpected trailing token")
    yield invalid("syntax-library", "unit c;\nroutine f(a of i32) returns i32 give a; end\n",
                  "3:1", "missing entry point")
    for name, body, position in (
        ("identifier-utf8", "give café;".encode(), "3:9"),
        ("isolated-80", b"give \x80;", "3:6"),
        ("after-integer", b"give 17\xff;", "3:8"),
        ("after-crlf", b"// comment\r\n\t\xbf", "4:2"),
    ):
        source = program("BAD").encode().replace(b"BAD", body)
        yield invalid(f"syntax-{name}", source, position, "unexpected character")
    for name, body, position, message in (
        ("nul", "give \x00;", "3:6", "unexpected character"),
        ("non-ascii", "give é;", "3:6", "unexpected character"),
        ("mixed-lines", "give 0; // x\r\n \r  !", "5:3", "unexpected character"),
        ("integer", "give 11abc;", "3:6", "malformed integer literal"),
        ("bang", "give 0!0;", "3:7", "unexpected character"),
        ("bad-escape", r'bind s of text = "\z";' + "\ngive 0;", "3:21", "invalid escape sequence"),
        ("newline", 'bind t of text = "x\ny";\ngive 0;',
         "3:18", "unterminated or invalid string literal"),
        ("reserved", "bind true of i32 = 2;\ngive 0;", "3:6", "expected identifier"),
        ("paren", "give (1 + 2;", "3:12", "expected ')'"),
        ("semicolon", "give 0", "4:1", "expected ';'"),
        ("operand", "give 1 + ;", "3:10", "invalid or unsupported expression"),
        ("return", "give ;", "3:6", "non-void routine must return a value"),
        ("narrowing", "bind a of i64 = 0;\ngive a;", "4:7", "type mismatch"),
        ("not-binding", "when not 1 < 2 then give 42; end give 99;",
         "3:10", "type mismatch: expected bool"),
        ("comparison-chain", "bind a of bool = 1 < 2 < 3;\ngive 0;",
         "3:24", "type mismatch: expected integer"),
        ("comparison-eq-int", "when 1 < 2 == 3 then give 1; end give 0;",
         "3:17", "type mismatch: expected bool"),
        ("int-eq-comparison", "when 1 == 2 < 3 then give 1; end give 0;",
         "3:17", "type mismatch"),
        ("comparison-width", "bind x of i32 = 1;\nbind y of i64 = 2;\n"
         "when false != x < y then give 1; end give 0;", "5:21", "type mismatch"),
        ("bytes-equality", "bind a of bool = bytes.alloc(0) == bytes.alloc(0);\ngive 0;",
         "3:33", "type mismatch"),
    ):
        yield invalid(f"syntax-{name}", program(body), position, message)


def compiler_limits():
    # Use almost the entire source budget for one literal. Appending one space
    # preserves syntax and token count, isolating the source length check.
    template = program('stdout.write("");\ngive 0;', OUT)
    payload = "x" * (65536 - len(template))
    source = template.replace('""', f'"{payload}"')
    yield Case("limit-source-exact", source, stdout=payload.encode())
    yield invalid("limit-source-over", source + " ", "1:1", "input exceeds 65536 bytes")

    # 10 surrounding tokens + 2729 * 5 per term + 2728 plus signs = 16383.
    # Grouping fills the token table without exhausting the code buffer.
    chain = "+".join(["((1))"] * 2729)
    yield Case("limit-tokens-exact", program(f"give {chain};"), status=2729 % 256)
    yield invalid("limit-tokens-over", program(f"give -{chain};"),
                  "5:1", "too many tokens, max 16383")

    ident = "x" * 47
    yield Case("limit-name-exact", program(
        f"bind {ident}a of i32 = 17;\nbind {ident}A of i32 = 25;\ngive {ident}a + {ident}A;"),
        status=42)
    yield invalid("limit-name-over", program(f"bind {ident}ab of i32 = 1;\ngive 0;"),
                  "3:6", "identifier exceeds 48 bytes")

    locals64 = "".join(f"bind v{i} of i32 = {i};\n" for i in range(64))
    yield Case("limit-variables-exact", program(locals64 + "give v63 - v0;"), status=63)
    yield invalid("limit-variables-over",
                  program(locals64 + "bind v64 of i32 = 64;\ngive v63 - v0;"),
                  "67:6", "too many variables (max 64)")

    # 2 scalar parameters and 31 text locals consume 16 + 496 bytes.
    frame = "routine check(a of i64, b of i32) returns i32\n"
    frame += "".join(f'bind v{i} of text = "v{i}";\n' for i in range(31))
    tail = "when a == 4294967296 then give text.byte_at(v30, 1) + b; end give 0;\nend\n"
    call = "give check(4294967296, 40);"
    yield Case("limit-frame-exact", program(call, frame + tail), status=91)
    yield invalid("limit-frame-over", program(call, frame + "bind extra of i32 = 0;\n" + tail),
                  "34:6", "local stack frame overflow (max 512 bytes)")

    routines = "".join(f"routine f{i}() returns i32 give {i}; end\n" for i in range(64))
    yield Case("limit-routines-exact", program("give f63() - f0();", routines), status=63)
    yield invalid("limit-routines-over",
                  program("give f63() - f0();",
                          routines + "routine f64() returns i32 give 64; end\n"),
                  "66:9", "too many routines (max 64)")
    params = ", ".join(f"p{i} of i32" for i in range(9))
    yield invalid("limit-parameters-over",
                  program("give 0;", f"routine f({params}) returns i32 give p7; end\n"),
                  "2:97", "too many parameters (max 8)")

    depth_error = "expression or block nesting too deep"
    # Each parenthesis adds parse_expr + parse_unary. The leaf also needs two.
    yield Case("limit-parens-exact", program("give " + "(" * 31 + "42" + ")" * 31 + ";"), status=42)
    yield invalid("limit-parens-over", program("give " + "(" * 32 + "42" + ")" * 32 + ";"),
                  "3:37", depth_error)
    blocks = "when true then\n" * 62
    yield Case("limit-blocks-exact", program(blocks + "give 10;\n" + "end\n" * 62 + "give 1;"),
               status=10)
    yield invalid("limit-blocks-over", program(blocks + "when true then\ngive 10;\n"
                                               + "end\n" * 63 + "give 1;"), "65:1", depth_error)


def emission_limits():
    # Calls share one relocation table across all statements. Nesting them
    # keeps the source under the token limit (51 * 20 + 4 = 1024).
    increment = "routine f(x of i32) returns i32 give x + 1; end\n"
    calls = "vary x of i32 = 0;\n" + ("x = " + "f(" * 20 + "x" + ")" * 20 + ";\n") * 51
    check = "\nwhen x == 1024 then give 16; end give 0;"
    yield Case("limit-calls-exact", program(calls + "x = f(f(f(f(x))));" + check, increment),
               status=16)
    yield invalid("limit-calls-over",
                  program(calls + "x = f(f(f(f(f(x)))));" + check, increment),
                  "56:20", "too many call patches (max 1024)")

    # Verify all 1024 non-empty literal addresses through their output.
    params = ", ".join(f"p{i} of text" for i in range(8))
    writes = " ".join(f"stdout.write(p{i});" for i in range(8))
    emit = OUT + f"routine emit({params}) returns void {writes} end\n"
    lines = []
    expected = bytearray()
    for row in range(128):
        values = [f"{row * 8 + column:04d}" for column in range(8)]
        lines.append("emit(" + ", ".join(f'"{value}"' for value in values) + ");\n")
        expected.extend("".join(values).encode())
    body = "".join(lines)
    yield Case("limit-strings-exact", program(body + 'bind s of text = "";\ngive 0;', emit),
               stdout=bytes(expected))
    yield invalid("limit-strings-over", program(body + 'bind s of text = "x";\ngive 0;', emit),
                  "133:18", "too many string patches (max 1024)")

    # Current x86-64 encoding: 43 base bytes, 296 per stdin assignment,
    # 2 per unary negation of a subexpression, 33 per addition of a zero.
    # 43 + 442*296 + 16*2 + 5*33 = 131072. Six additions cost one byte more.
    reads = 'vary s of text = "";\n' + "s = stdin.read_all(0);\n" * 442
    access = "access stdin.read;\n"
    exact = "give " + "-" * 16 + "(19)" + " + 0" * 5 + ";"
    yield Case("limit-code-exact", program(reads + exact, access), status=19,
               expected_image_size=232 + 131072)
    yield invalid("limit-code-over", program(reads + "give 19" + " + 0" * 6 + ";", access),
                  "447:32", "code buffer overflow (max 131072 bytes)")


def cases():
    yield from arithmetic()
    yield from calls_and_scopes()
    yield from text_and_io()
    yield from buffers()
    yield from capabilities()
    yield from malformed()
    yield from compiler_limits()
    yield from emission_limits()
