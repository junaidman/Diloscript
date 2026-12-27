# Source-processing design proposal

Status: **bootstrap primitives implemented** — `while ... do ... end`, `text.len`, `text.byte_at`, `text.slice`, `access stdin.read;` (`stdin.read_all`), `access stderr.write;` (`stderr.write`), and opaque bounded `bytes` buffers (`alloc`, `len`, `cap`, `byte_at`, `push_u8`, `push_u32_le`, `push_slice`, `patch_u32_le`, irreversible `freeze`) are implemented in `dilocc0` (see [bootstrap/dilocc0/README.md](../bootstrap/dilocc0/README.md)). General ownership, freeing/reusing buffers, and static borrow checking remain future work.

This note defines the minimum reusable primitives needed to write a Diloscript lexer and parser in Diloscript, without compiler-specific magic intrinsics or unapproved grammar changes.

## Current baseline

With `void` routines, immutable `text` (`(ptr, len)`), `text` equality/inequality, and `stdout.write(<text_expr>)`, `dilocc0` can pass, store, compare, return and print immutable string slices. It cannot yet read source code from stdin, inspect individual bytes, slice a source buffer into token lexemes, iterate over input, or emit variable-length output bytes.

## Proposed minimum primitives

### 1. Input reading (`access stdin.read;`)

- Capability: unit-level `access stdin.read;`.
- API shape (pending buffer/error syntax approval):
  - `stdin.read(dst, max_bytes)` -> reads up to `max_bytes` into a caller-owned mutable byte buffer, retrying `EINTR` internally and returning a status carrying either `bytes_read` (`0` = EOF) or an explicit read error.
  - Hard cap: caller supplies `max_bytes`, bounded by both `dst` capacity and an explicit runtime limit (e.g., 65,536 bytes per read or per buffer in stage 1).
- Alternative: `stdin.read_all(max_bytes)` allocating and returning an owned buffer. Prefer caller-supplied `dst` so memory limits are explicit at the call site and buffers can be reused.

### 2. Byte inspection and zero-copy slicing on immutable views

- `text.len(s)` (or `len(s)`) -> returns `i64` byte length of `s` (non-negative).
- `text.byte_at(s, i)` -> bounds-checked byte read at `0 <= i < len(s)`, returning `i32` (`0`..`255`) or failing deterministically on out-of-bounds (trap vs fallible return type is an open decision below).
- `text.slice(s, start, end)` -> returns an immutable `text` view `(ptr + start, end - start)` with zero allocation and zero copying, enforcing `0 <= start <= end <= len(s)`.
- Ownership & lifetime: a `slice` borrows the backing storage of `s`. It must not outlive an owned mutable buffer that is dropped or mutated (see §4). Slices of static string literals remain valid for the entire process.
- UTF-8 note: lexing and bootstrap emission operate on bytes (`0`..`255`). A separate `utf8.validate(s)` check can be added later without coupling byte indexing to code-point decoding.

### 3. Iteration

`grammar/diloscript.ebnf` currently has no loop syntax.

- Option A (recommended): add a single minimal loop construct to the grammar:
  ```text
  Loop = "while", Expression, "do", Body, "end" ;
  ```
  Condition must be `bool`; lowers directly to `cmp`/`jz`/`jmp` with no heap or frame growth.
- Option B: avoid grammar changes and use tail recursion over `(src, pos)`. Today `dilocc0` allocates a fixed 512-byte frame (plus 16-byte arg slots) per call, so scanning a 64 KiB file without tail-call elimination would exhaust megabytes of stack. Adding tail-call elimination plus CPS-style state threading makes the compiler harder to audit than one `while` construct.

### 4. Owned mutable byte buffers

Needed for: stdin input, unescaped string literals, token arrays (or structured records later), emitted machine-code bytes, data section bytes, and ELF output.

- Allocation model: explicit fixed-capacity arena/buffer with hard caller-supplied byte limit (no hidden unbounded growth, no mandatory tracing GC).
- Candidate operations (exact method/module syntax awaits grammar review):
  - `bytes.alloc(cap)` -> owned mutable buffer (`cap <= limit`), fails explicitly if `cap` exceeds limit or `mmap` fails.
  - `bytes.len(b)` / `bytes.cap(b)` -> current length and capacity (`i64`).
  - `bytes.push_u8(b, v)` -> appends low byte (or rejects values outside `0`..`255`) if `len < cap`.
  - `bytes.push_u32_le(b, v)` / `bytes.push_slice(b, view)` -> appends fixed-width little-endian words or copies bytes from a view.
  - `bytes.patch_u32_le(b, off, v)` -> bounds-checked in-place patch for relocations and ELF headers (`off + 4 <= len`).
  - `bytes.set_len(b, new_len)` -> allows truncation/reuse without reallocation (`0 <= new_len <= cap`).
  - `bytes.as_text(b)` -> read-only view `(ptr, len)` borrowed from `b`.
- Lifetime & aliasing:
  - A buffer is released deterministically at the end of its owning scope (or via `mmap`/`munmap` on Linux), OR in the initial single-shot compiler stage lives in a scoped arena dropped on scope exit.
  - While an immutable view borrows a mutable buffer, mutating or freeing that buffer must be rejected statically (ownership/borrow checking) or avoided by keeping the input buffer immutable after `stdin.read` finishes.
- Output: extend `stdout.write` / add `access stderr.write;` with `stderr.write(msg)` accepting the same `(ptr, len)` read-only view, so diagnostics go to stderr and emitted ELF bytes go to stdout with `EINTR` retry and partial-write loops.

## Error handling options

| Case | Option 1: trap with documented exit code (stage 1) | Option 2: fallible return type (`Result`/error union) |
| --- | --- | --- |
| Out-of-bounds `byte_at` / `slice` / `patch_u32_le` | Deterministic nonzero exit, no UB | Caller handles error explicitly |
| Buffer capacity / allocation failure | Deterministic nonzero exit | Caller reports diagnostic and exits cleanly |
| `stdin.read` / `stdout.write` / `stderr.write` I/O error | Exit `1` (matches `dilocc0`) | Caller formats contextual error |

Option 1 keeps stage-1 code small until sum/result types exist in the grammar; Option 2 is the cleaner long-term language contract once records/variants land.

## Illustrative lexer sketch (proposed, not implemented)

```text
unit mini_lex;
access stdin.read;
access stdout.write;
access stderr.write;

routine skip_ws(src of text, pos of i64) returns i64
    vary i of i64 = pos;
    while i < text.len(src) do
        bind b of i32 = text.byte_at(src, i);
        when b == 32 then
            i = i + 1;
        otherwise
            when b == 10 then
                i = i + 1;
            otherwise
                give i;
            end
        end
    end
    give i;
end
```

## Decisions needed before implementation

1. Loop syntax: approve `while <bool_expr> do <body> end` (and optionally `break`/`continue`), or specify an alternative.
2. Buffer/slice surface syntax: module-qualified calls (`text.len`, `text.byte_at`, `text.slice`, `bytes.alloc`, ...) vs free functions vs method syntax.
3. Error contract for stage 1: deterministic nonzero traps for bounds/capacity/IO errors vs waiting for `Result`-style types.
4. Ownership boundary for `bytes.as_text(b)` / `text.slice(s, a, b)`: allow a simple freeze-after-read rule in the first self-hosted compiler before full borrow checking, or require full borrow analysis first.
5. New capabilities: approve `access stdin.read;` and `access stderr.write;`, and confirm whether `bytes.alloc` requires a resource budget declaration or uses a runtime limit.
6. Also still open from earlier stages: signed overflow (`+`, `-`, `*`, unary `-`), `/` and `%` zero/overflow behavior, and lexical shadowing.
