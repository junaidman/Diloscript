"""Exercise real Linux allocation and I/O failures without modifying dilocc0."""

from model import Case


def limits():
    simple = "unit t; entry main returns i32 give 0; end\n"
    # Quality check: one error prefix per message. No source location for I/O.
    for fault in ("read", "mmap"):
        yield Case(f"compiler-{fault}-failure", simple, compiler_fault=fault,
                   reject=f"io error: {fault} failed\n".encode())

    # The program must keep both arenas alive. Touch every page of the input
    # and output, fill the exact capacity, then check both views byte for byte.
    mib = 1 << 20
    page = 4096
    data = bytes(range(256)) * 4096
    program = """unit arenas;
access stdin.read;
access stdout.write;
access stderr.write;
entry main returns i32
    bind buf of bytes = bytes.alloc(4194272);
    bytes.push_u8(buf, 33);
    stdout.write("ready");
    bind s of text = stdin.read_all(1048576);
    bytes.push_slice(buf, s);
    bytes.push_slice(buf, s);
    bytes.push_slice(buf, s);
    bytes.push_slice(buf, text.slice(s, 0, 1048543));
    bytes.patch_u32_le(buf, 4194268, 3735928559);
    bind frozen of text = bytes.freeze(buf);
    stdout.write(frozen);
    stderr.write(s);
    give 0;
end
"""
    # One writable ELF page plus the 4 MiB bytes and 1 MiB stdin mappings.
    # One marker byte, then the repeated input up to capacity. Replace the last word.
    expected = b"!" + (data * 4)[:4194272 - 1 - 4] + (3735928559).to_bytes(4, "little")
    yield Case("both-arenas-exact", program, stdin=data, runtime_data_limit=5 * mib + page,
               stdout=b"ready" + expected, stderr=data)
    yield Case("stdin-mmap-denied", program, stdin=data, status=1,
               runtime_data_limit=4 * mib + page, stdout=b"ready")
    yield Case("bytes-mmap-denied", program, stdin=data, status=1,
               runtime_data_limit=3 * mib + page)
