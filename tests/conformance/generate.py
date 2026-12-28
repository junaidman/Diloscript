"""Seeded independent integer, control-flow and binary-data oracles."""

import operator
from random import Random

from model import Case


def signed(n, bits):
    sign = 1 << (bits - 1)
    return (n + sign) % (sign * 2) - sign


def calculate(left, op, right, bits):
    if op in ("/", "%"):
        # Truncate toward zero with integer arithmetic, even above 2**53.
        quotient = abs(left) // abs(right)
        if (left < 0) != (right < 0):
            quotient = -quotient
        return quotient if op == "/" else left - quotient * right
    operation = {"+": operator.add, "-": operator.sub, "*": operator.mul}[op]
    return signed(operation(left, right), bits)


def expression(rng, bits, depth):
    """Return (source, result, precedence) for a bounded expression tree."""
    lo = -(1 << (bits - 1))
    if depth == 0 or rng.randrange(6) == 0:
        n = rng.choice([lo, -lo-1, -1, 0, 1, rng.randrange(lo, -lo),
                        rng.randrange(-10000, 10001)])
        return str(n), n, 3
    a, x, pa = expression(rng, bits, depth - 1)
    op = rng.choice(("+", "-", "*", "/", "%", "neg"))
    if op == "neg":
        return f"-({a})", signed(-x, bits), 3
    b, y, pb = expression(rng, bits, depth - 1)
    if op in ("/", "%") and (y == 0 or (x == lo and y == -1)):
        # Only generate defined, non-trapping programs here. Traps have fixtures.
        b, y, pb = "3", 3, 3
    precedence = 1 if op in ("+", "-") else 2
    if pa < precedence:
        a = f"({a})"
    if pb <= precedence:  # equal precedence groups to the left
        b = f"({b})"
    return f"{a} {op} {b}", calculate(x, op, y, bits), precedence


def printer(kind):
    # Observe every decimal digit, including MIN, without embedding an expected
    # literal in the program or trusting only the low eight bits of exit status.
    digits = "\n".join(f'    when d == {i} then stdout.write("{i}"); end' for i in range(10))
    return f"""routine digits(n of {kind}) returns void
    when n / 10 != 0 then digits(n / 10); end
    vary d of {kind} = n % 10;
    when d < 0 then d = -d; end
{digits}
end
routine emit(n of {kind}) returns void
    when n < 0 then stdout.write("-"); end
    digits(n);
    stdout.write("\\n");
end"""


def arithmetic(name, rng, bits):
    kind = f"i{bits}"
    lines = ["unit arith;", "access stdout.write;", printer(kind), "entry main returns i32"]
    expected = []
    relations = [("<", operator.lt), ("<=", operator.le), (">", operator.gt),
                 (">=", operator.ge), ("==", operator.eq), ("!=", operator.ne)]
    for i, (op, compare) in enumerate(relations):
        left, x, _ = expression(rng, bits, 4)
        right, y, _ = expression(rng, bits, 4)
        lines.extend([f"    bind a{i} of {kind} = {left};",
                      f"    bind b{i} of {kind} = {right};",
                      f"    emit(a{i}); emit(b{i});",
                      f"    when a{i} {op} b{i} then emit(1); otherwise emit(0); end"])
        expected.extend((x, y, int(compare(x, y))))
    lines.extend(["    give 0;", "end"])
    return Case(name, "\n".join(lines) + "\n",
                stdout="".join(f"{value}\n" for value in expected).encode())


def loops(name, rng):
    initial = rng.randrange(-(1 << 63), 1 << 63)
    multiplier = rng.randrange(-100000, 100001)
    count = rng.randrange(1, 301)
    modulus = rng.randrange(2, 20)
    state = initial
    trace = bytearray()
    for i in range(count):
        state = signed(state * multiplier + (i if i % modulus else -i), 64)
        trace.append(45 if state < 0 else 43)
    source = f"""unit recurrence;
access stdout.write;
access stderr.write;
{printer("i64")}
routine advance(a of i64, b of i64, c of i64) returns i64
    give a * b + c;
end
entry main returns i32
    vary x of i64 = {initial};
    vary i of i64 = 0;
    while i < {count} do
        when i % {modulus} == 0 then
            bind delta of i64 = -i;
            x = advance(x, {multiplier}, delta);
        otherwise
            bind delta of i64 = i;
            x = advance(x, {multiplier}, delta);
        end
        when x < 0 then stderr.write("-"); otherwise stderr.write("+"); end
        i = i + 1;
    end
    emit(x);
    give {count};
end
"""
    return Case(name, source, stdout=f"{state}\n".encode(), stderr=bytes(trace),
                status=count & 255)


def buffers(name, rng):
    data = rng.randbytes(rng.randrange(32, 257))
    buf = bytearray(data[:4])
    ops = ["bytes.push_slice(b, text.slice(s, 0, 4));"]
    for _ in range(32):
        alias = rng.choice(("b", "copy"))
        action = rng.choice(("byte", "slice", "word", "patch"))
        if action == "slice":
            start, end = sorted(rng.choices(range(len(data)+1), k=2))
            buf.extend(data[start:end])
            ops.append(f"bytes.push_slice({alias}, text.slice(s, {start}, {end}));")
        elif action == "byte":
            value = rng.randrange(256)
            buf.append(value)
            ops.append(f"bytes.push_u8({alias}, {value});")
        else:
            value = rng.getrandbits(32)
            word = value.to_bytes(4, "little")
            if action == "word":
                buf.extend(word)
                ops.append(f"bytes.push_u32_le({alias}, {value});")
            else:
                pos = rng.randrange(len(buf) - 3)
                buf[pos:pos+4] = word
                ops.append(f"bytes.patch_u32_le({alias}, {pos}, {value});")
    index = rng.randrange(len(buf))
    body = "\n    ".join(ops)
    source = f"""unit binary;
access stdin.read;
access stdout.write;
access stderr.write;
entry main returns i32
    bind s of text = stdin.read_all({len(data)});
    bind b of bytes = bytes.alloc({len(buf)});
    bind copy of bytes = b;
    {body}
    bind saved of text = bytes.freeze(copy);
    stdout.write(saved);
    stderr.write(text.slice(s, 0, 16));
    give bytes.byte_at(b, {index});
end
"""
    return Case(name, source, stdin=data, stdout=bytes(buf), stderr=data[:16], status=buf[index])


def malformed(name, rng):
    # Insert one known bad byte at a byte column calculated before lexing.
    prefix = [b"unit invalid;", b"entry main returns i32"]
    prefix.extend([b"// stray ! @ in a comment"] * rng.randrange(10))
    line = b"\t" * rng.randrange(8) + b"give " + b"1 + " * rng.randrange(10)
    bad = rng.choice([b"@", b"?", b"!", b"\0", b"\x7f", b"&", b"|", b"\x0b"])
    newline = rng.choice((b"\r", b"\n", b"\r\n"))
    source = newline.join(prefix + [line + bad + b" 0;", b"end"])
    error = f"{len(prefix)+1}:{len(line)+1}: error: unexpected character\n"
    return Case(name, source, reject=error.encode())


def generated(seed, iterations):
    # Independent streams make earlier cases stable if a family is extended.
    for i in range(iterations):
        for family, builder, args in (("i32", arithmetic, (32,)), ("i64", arithmetic, (64,)),
                                      ("loops", loops, ()), ("buffers", buffers, ()),
                                      ("malformed", malformed, ())):
            name = f"random-{family}-{i:04d}"
            yield builder(name, Random(f"{seed}/{name}"), *args)
