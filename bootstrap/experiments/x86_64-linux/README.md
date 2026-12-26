# Hex seed experiment

A 338-byte Linux x86-64 executable that reads hexadecimal pairs from standard input and writes the resulting bytes to standard output. It is a first experiment in bootstrapping, not a Diloscript compiler. The final bootstrap target has not been selected.

- `hex0.hex`: the full ELF in hexadecimal.
- `hex0.elf`: the corresponding machine-code executable.
- `hex0.listing.txt`: instruction bytes and their explanations, indexed from the start of the ELF.
- `test.sh`: optional shell-based checks; no compiler or assembler is needed.

The ELF has a single read/execute load segment and a non-executable stack. There is no interpreter or dynamic library. The code uses Linux read, write and exit system calls. It handles uppercase and lowercase hex, ignores ASCII space, tab, CR and LF, and exits with 2 on invalid input or an incomplete pair. It exits with 1 on a failed read or write (an interrupted system call is not retried). Output is written as it is decoded; an error may leave partial output. This deliberately uses one-byte reads and writes, so it is not intended as a general-purpose fast decoder.

## Run

On Linux x86-64:

```sh
chmod +x hex0.elf
printf '48 65 6c 6c 6f 0a' | ./hex0.elf
sh test.sh
```

The first command sets the executable bit if necessary. The output is `Hello`; the test script should report 10/10 checks passed. The seed has been tested on Linux x86-64, not Android or ARM64.

The seed can recreate its own executable from its hex representation:

```sh
./hex0.elf < hex0.hex > rebuilt.elf
cmp hex0.elf rebuilt.elf
```

SHA-256 of the executable:

```text
ebbab098d0bbeee65c2af20b0d486f315b00c77e22458fdc488eb3742af24ae3
```

The experiment proves that we can start from a small native executable and recover bytes without a compiler toolchain. It does not prove that Diloscript can compile itself. The next step is to agree on the initial instruction set and design a tiny symbolic instruction encoder or an intentionally limited compiler stage that this seed can materialise.

## Annotated hex (second seed)

The original decoder accepts only hex and whitespace. `hex0c` adds line comments, allowing the instruction bytes and explanations to live in the same source file. A `#` starts a comment; CR, LF or EOF ends it. A comment does not discard a pending nibble. Other input rules and exit codes are unchanged. Read and write retry `EINTR`; other I/O errors still return 1. A failure can leave previously decoded bytes in the output.

- `hex0c.hex` is the plain representation used by the first seed.
- `hex0c.hexsrc` is the annotated representation of the same 477-byte executable.
- `hello.hexsrc` is a small stand-alone ELF program used to check that the second seed can produce a different runnable file.

On Linux x86-64, from this directory:

```sh
chmod +x hex0.elf
./hex0.elf < hex0c.hex > hex0c.elf
chmod +x hex0c.elf
./hex0c.elf < hex0c.hexsrc > rebuilt.elf
cmp hex0c.elf rebuilt.elf
./hex0c.elf < hello.hexsrc > hello.elf
chmod +x hello.elf
./hello.elf
sh test-hex0c.sh
```

Expected output from `hello.elf`: `Hello from Diloscript bootstrap!`

Expected SHA-256 sums:

```text
40028616e6a6ea6e249152aaab8024eb1d20d60ab61d293b4d6102de48dc50cb  hex0c.elf
90471e1980d1b24eabc3a51cf5c2bd65185c0485006e6a50ee24cb3ec4c0d2f5  hello.elf
```

The second test script covers 23 cases, including the byte range, comments, invalid input, I/O failures, self-reproduction and execution of the separate ELF. The committed source and executable seed are enough to reproduce these programs; no assembler or compiler is required. The output ELF files are build artifacts and are not committed. Neither seed understands the Diloscript grammar or resolves symbolic labels yet.
