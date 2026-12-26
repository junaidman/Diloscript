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
