#!/usr/bin/env python3
"""Create tiny, transparent PNG and .passthm fixtures for local parser tests."""
import binascii
from pathlib import Path
import struct
import stat
import sys
import zipfile
import zlib

OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)


def chunk(kind: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", binascii.crc32(kind + data) & 0xFFFFFFFF)


def transparent_png() -> bytes:
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(b"\x00\x00\x00\x00\x00"))
        + chunk(b"IEND", b"")
    )


png = transparent_png()
(OUT / "poster.png").write_bytes(png)
files = {}
letters = {"0": "+", "1": "", "2": "ABC", "3": "DEF", "4": "GHI", "5": "JKL", "6": "MNO", "7": "PQRS", "8": "TUV", "9": "WXYZ"}
for digit, subtext in letters.items():
    suffix = f"-{subtext}" if subtext else ""
    files[f"Cowabunga/TelephonyUI-10/en-{digit}{suffix}--white.png"] = png
files["Nugget/TelephonyUI-9/ru-2-А Б В Г--white-bold.png"] = png

with zipfile.ZipFile(OUT / "complete.passthm", "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for name, data in files.items():
        archive.writestr(name, data)

with zipfile.ZipFile(OUT / "missing-nine.passthm", "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for name, data in files.items():
        if "-9-" not in name:
            archive.writestr(name, data)

with zipfile.ZipFile(OUT / "traversal.passthm", "w", compression=zipfile.ZIP_DEFLATED) as archive:
    archive.writestr("../escape.png", png)

with zipfile.ZipFile(OUT / "bad-png.passthm", "w", compression=zipfile.ZIP_DEFLATED) as archive:
    archive.writestr("TelephonyUI-10/en-5-JKL--white.png", b"not a PNG")

with zipfile.ZipFile(OUT / "symlink.passthm", "w") as archive:
    info = zipfile.ZipInfo("TelephonyUI-10/en-3-DEF--white.png")
    info.create_system = 3
    info.external_attr = (stat.S_IFLNK | 0o777) << 16
    archive.writestr(info, "../../outside.png")

(OUT / "broken.passthm").write_bytes(b"not a zip archive")
print(f"Created passcode theme fixtures in {OUT}")
