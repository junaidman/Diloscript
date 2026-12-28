"""Byte-exact expectations shared by hand-written, generated and replayed cases."""

from dataclasses import KW_ONLY, dataclass
from typing import Literal


@dataclass(frozen=True)
class Case:
    name: str
    source: str | bytes
    _: KW_ONLY
    stdin: bytes = b""
    stdout: bytes = b""
    stderr: bytes = b""
    status: int = 0
    # None means compile successfully. Otherwise require empty compiler stdout.
    reject: bytes | None = None
    compiler_fault: Literal["read", "mmap"] | None = None
    expected_image_size: int | None = None
    runtime_data_limit: int | None = None

    def program(self) -> bytes:
        return self.source.encode() if isinstance(self.source, str) else self.source
