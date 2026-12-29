#!/usr/bin/env python3
"""Generate source and its expected DLA1 records together, without parsing."""
import argparse
from pathlib import Path
import platform
import random
import struct
import tempfile

from check import build_ast, execute, Failure, same

KEYWORDS = "unit access routine entry of returns bind vary give when then otherwise while do end not true false".split()
PUNCT = "; . , ( ) = == != < <= > >= + - * / %".split()
LEVELS = (("==", "!="), ("<", "<=", ">", ">="), ("+", "-"), ("*", "/", "%"))
TRIVIA = (b" ", b"\t", b"\n", b"\r", b"\r\n", b" // note\r\n",
          b" // \xc3\xa9\n", b"\n\t ")


class Fixture:
    """The generator records token intervals as it emits each grammar rule."""

    def __init__(self, rng):
        self.rng = rng
        self.source = bytearray()
        self.tokens = []
        self.pool = bytearray()
        self.nodes = []
        self.line = self.col = 1

    def append(self, data):
        self.source.extend(data)
        # CRLF counts as one line break; columns measure bytes.
        lines = data.replace(b"\r\n", b"\n").replace(b"\r", b"\n").split(b"\n")
        if len(lines) > 1:
            self.line += len(lines) - 1
            self.col = 1 + len(lines[-1])
        else:
            self.col += len(data)

    def token(self, spelling, decoded=None):
        raw = spelling.encode("utf-8")
        self.append(self.rng.choice(TRIVIA))
        aux = low = high = 0
        if decoded is not None:
            kind, low, high = 4, len(self.pool), len(decoded)
            self.pool.extend(decoded)
        elif spelling in KEYWORDS:
            kind, aux = 2, KEYWORDS.index(spelling)
        elif spelling in PUNCT:
            kind = PUNCT.index(spelling) + 5
        elif spelling.isdecimal():
            n = int(spelling)
            kind, low, high = 3, n & 0xffffffff, n >> 32
        else:
            kind = 1
        self.tokens.append((kind, self.line, self.col, len(self.source),
                            len(raw), aux, low, high))
        self.append(raw)

    def start(self):
        return len(self.tokens), len(self.nodes)

    def end(self, kind, start):
        first, base = start
        self.nodes.append((kind, first, len(self.tokens), base))

    def name(self, spelling):
        start = self.start()
        self.token(spelling)
        self.end(9, start)

    def path(self):
        start = self.start()
        self.token(self.rng.choice(("alpha", "_x", "Root", "x42", "z" * 48)))
        if self.rng.randrange(3) == 0:
            self.token(".")
            self.token("member")
        self.end(8, start)

    def typ(self, depth=0):
        start = self.start()
        self.path()
        if depth < 2 and self.rng.randrange(4) == 0:
            self.token("<")
            self.typ(depth + 1)
            if self.rng.randrange(2):
                self.token(",")
                self.typ(depth + 1)
            self.token(">")
        self.end(7, start)

    def text(self):
        start = self.start()
        raw, decoded = self.rng.choice((
            ('""', b""), ('"a\\n\\t"', b"a\n\t"),
            ('"café"', b"caf\xc3\xa9"), ('"\\\\\\\""', b'\\"'),
            ('"// not a comment"', b"// not a comment"), ('"\\r"', b"\r"),
        ))
        self.token(raw, decoded)
        self.end(21, start)

    def call(self, depth):
        start = self.start()
        self.path()
        self.args(depth)
        self.end(18, start)

    def args(self, depth):
        self.token("(")
        for i in range(self.rng.randrange(3) if depth < 3 else 0):
            if i:
                self.token(",")
            self.expr(depth + 1)
        self.token(")")

    def primary(self, depth):
        start = self.start()
        choice = self.rng.randrange(7 if depth < 3 else 5)
        if choice == 0:
            self.token(self.rng.choice(("0", "00012", "2147483648", "9223372036854775808")))
            self.end(20, start)
        elif choice == 1:
            self.text()
        elif choice in (2, 3):
            self.token("true" if choice == 2 else "false")
            self.end(22 if choice == 2 else 23, start)
        elif choice == 4:
            self.path()
        elif choice == 5:
            self.token("(")
            self.expr(depth + 1)
            self.token(")")
            self.end(19, start)
        else:
            self.call(depth)

    def unary(self, depth):
        start = self.start()
        if depth < 3 and self.rng.randrange(4) == 0:
            op = self.rng.choice(("-", "not"))
            self.token(op)
            self.unary(depth + 1)
            self.end(24 if op == "-" else 25, start)
        else:
            self.primary(depth)

    def expr(self, depth=0, level=0):
        if level == len(LEVELS):
            self.unary(depth)
            return
        start = self.start()
        self.expr(depth, level + 1)
        # Reductions are left-associated; the original subtree start
        # remains the same for every operator at this precedence level.
        count = self.rng.randrange(3) if depth < 1 and self.rng.randrange(3) == 0 else 0
        for _ in range(count):
            op = self.rng.choice(LEVELS[level])
            self.token(op)
            self.expr(depth, level + 1)
            self.end(32 + PUNCT.index(op) + 5, start)

    def block(self, depth=0):
        start = self.start()
        for _ in range(self.rng.randrange(5 if depth < 2 else 3)):
            self.statement(depth)
        self.end(10, start)

    def statement(self, depth):
        start = self.start()
        choice = self.rng.randrange(7 if depth < 2 else 5)
        if choice < 2:
            self.token("bind" if choice == 0 else "vary")
            self.name("local")
            self.token("of")
            self.typ()
            self.token("=")
            self.expr()
            self.token(";")
            self.end(11 + choice, start)
        elif choice == 2:
            self.name("local")
            self.token("=")
            self.expr()
            self.token(";")
            self.end(13, start)
        elif choice == 3:
            self.token("give")
            if self.rng.randrange(2):
                self.expr()
            self.token(";")
            self.end(14, start)
        elif choice == 4:
            self.call(0)
            self.token(";")
            self.end(17, start)
        elif choice == 5:
            self.token("when")
            self.expr()
            self.token("then")
            self.block(depth + 1)
            if self.rng.randrange(2):
                self.token("otherwise")
                self.block(depth + 1)
            self.token("end")
            self.end(15, start)
        else:
            self.token("while")
            self.expr()
            self.token("do")
            self.block(depth + 1)
            self.token("end")
            self.end(16, start)

    def declaration(self, entry, index):
        start = self.start()
        self.token("entry" if entry else "routine")
        self.name("main" if entry else f"fn{index}")
        if not entry:
            self.token("(")
            for i in range(self.rng.randrange(4)):
                if i:
                    self.token(",")
                param = self.start()
                self.name(f"p{i}")
                self.token("of")
                self.typ()
                self.end(6, param)
            self.token(")")
        self.token("returns")
        self.typ()
        self.block()
        self.token("end")
        self.end(5 if entry else 4, start)

    def program(self):
        root = self.start()
        start = self.start()
        self.token("unit")
        self.path()
        self.token(";")
        self.end(2, start)
        for _ in range(self.rng.randrange(4)):
            start = self.start()
            self.token("access")
            self.path()
            if self.rng.randrange(2):
                self.token("(")
                self.text()
                self.token(")")
            self.token(";")
            self.end(3, start)
        routines = self.rng.randrange(4)
        for i in range(routines):
            self.declaration(False, i)
        if not routines or self.rng.randrange(2):
            self.declaration(True, 0)
        self.end(1, root)
        self.append(self.rng.choice(TRIVIA))
        self.tokens.append((0, self.line, self.col, len(self.source), 0, 0, 0, 0))

    def expected(self):
        pack = struct.pack
        token_stream = (pack("<4sIII", b"DLT1", 1, len(self.tokens), len(self.pool))
                        + b"".join(pack("<8I", *t) for t in self.tokens) + self.pool)
        nodes = b"".join(pack("<4I", *n) for n in self.nodes)
        tree = (pack("<4sIII", b"DLA1", 1, len(self.nodes), len(self.source))
                + nodes + token_stream + self.source)
        return bytes(tree), bytes(token_stream + self.source)


def run_cases(ast, args):
    total_nodes = total_tokens = 0
    kinds = set()
    for case in range(args.iterations):
        fixture = Fixture(random.Random(args.seed + case))
        fixture.program()
        expected, paired = fixture.expected()
        source = bytes(fixture.source)
        try:
            for label, data, want in (("source", source, expected),
                                      ("paired", paired, expected),
                                      ("verify", expected, b"")):
                status, out, err = execute(ast, data, args.timeout)
                if status or err:
                    raise Failure(f"{label}: exit {status}, {err[:200]!r}")
                same(label, out, want)
        except Failure as exc:
            args.failures.mkdir(parents=True, exist_ok=True)
            path = Path(tempfile.mkdtemp(prefix=f"shape-{args.seed+case}-",
                                         dir=args.failures))
            (path / "source.dilo").write_bytes(source)
            (path / "expected.dla").write_bytes(expected)
            (path / "reason.txt").write_text(str(exc) + "\n")
            raise Failure(f"seed {args.seed+case}: {exc}; artifacts: {path}") from None
        total_nodes += len(fixture.nodes)
        total_tokens += len(fixture.tokens)
        kinds.update(x[0] for x in fixture.nodes)
    print(f"{args.iterations} generated programs, {3*args.iterations} native checks, "
          f"{total_nodes} exact node records, {total_tokens} token records; "
          f"{len(kinds)} distinct node kinds")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=62026)
    parser.add_argument("--iterations", type=int, default=256)
    parser.add_argument("--timeout", type=float, default=3)
    parser.add_argument("--failures", type=Path,
                        default=Path(__file__).resolve().parent / "failures")
    args = parser.parse_args()
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        parser.error("native Linux x86-64 required")
    if args.timeout <= 0 or args.iterations <= 0:
        parser.error("timeout and iterations must be positive")
    with tempfile.TemporaryDirectory(prefix="dilo-ast-shapes-") as tmp:
        run_cases(build_ast(Path(tmp), args.timeout), args)


if __name__ == "__main__":
    main()
