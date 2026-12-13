#!/usr/bin/env python3
"""Generate ZIP fixtures; does not read or modify device wallpaper data."""
import io
from pathlib import Path
import stat
import struct
import sys
import zipfile

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)

class NonSeekable(io.RawIOBase):
    def __init__(self):
        self.data = bytearray()
    def writable(self):
        return True
    def seekable(self):
        return False
    def write(self, data):
        self.data.extend(data)
        return len(data)

with zipfile.ZipFile(out / "normal.zip", "w") as z:
    z.writestr("empty-folder/", b"", compress_type=zipfile.ZIP_DEFLATED)
    z.writestr("descriptors/sample/marker", b"stored", compress_type=zipfile.ZIP_STORED)
    z.writestr("descriptors/sample/versions/item", b"deflated contents" * 50, compress_type=zipfile.ZIP_DEFLATED)
    z.writestr("descriptors/sample/empty", b"", compress_type=zipfile.ZIP_DEFLATED)

# Bit 3 data descriptor, with ZIP signatures embedded in the stored content.
stream = NonSeekable()
with zipfile.ZipFile(stream, "w", compression=zipfile.ZIP_STORED) as z:
    z.writestr("data.bin", b"startPK\x03\x04middlePK\x01\x02end")
(out / "descriptor.zip").write_bytes(stream.data)

with zipfile.ZipFile(out / "traversal.zip", "w") as z:
    z.writestr("../escape.txt", b"bad")
with zipfile.ZipFile(out / "absolute.zip", "w") as z:
    z.writestr("/escape.txt", b"bad")
with zipfile.ZipFile(out / "duplicate.zip", "w") as z:
    z.writestr("File.txt", b"first")
    z.writestr("file.txt", b"second")
with zipfile.ZipFile(out / "symlink.zip", "w") as z:
    item = zipfile.ZipInfo("link")
    item.create_system = 3
    item.external_attr = (stat.S_IFLNK | 0o777) << 16
    z.writestr(item, "outside")

normal = bytearray((out / "normal.zip").read_bytes())
central = normal.find(b"PK\x01\x02")
assert central >= 0
# Corrupt the CRC of the stored file, not the directory entry.
central = normal.find(b"PK\x01\x02", central + 4)
assert central >= 0
corrupt_crc = bytearray(normal)
struct.pack_into("<I", corrupt_crc, central + 16, 0x12345678)
(out / "corrupt-crc.zip").write_bytes(corrupt_crc)
unsupported = bytearray(normal)
struct.pack_into("<H", unsupported, central + 10, 99)
(out / "unsupported.zip").write_bytes(unsupported)
zip64 = bytearray(normal)
struct.pack_into("<I", zip64, central + 24, 0xFFFFFFFF)
(out / "zip64.zip").write_bytes(zip64)
(out / "truncated.zip").write_bytes(normal[:-12])

with zipfile.ZipFile(out / "valid.tendies", "w", compression=zipfile.ZIP_DEFLATED) as z:
    z.writestr("descriptors/sample/com.apple.posterkit.provider.descriptor.identifier", "12345")
    z.writestr("descriptors/sample/versions/item", "payload")
with zipfile.ZipFile(out / "different.tendies", "w", compression=zipfile.ZIP_DEFLATED) as z:
    z.writestr("descriptors/sample/com.apple.posterkit.provider.descriptor.identifier", "54321")
    z.writestr("descriptors/sample/versions/item", "different payload")
with zipfile.ZipFile(out / "no-versions.tendies", "w") as z:
    z.writestr("descriptors/sample/com.apple.posterkit.provider.descriptor.identifier", "12345")
