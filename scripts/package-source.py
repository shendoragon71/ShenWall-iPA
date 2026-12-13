#!/usr/bin/env python3
"""Package the complete ShenWall source project, without local build products."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import os
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "ShenWall-project.zip").resolve()
ENTRIES = [
    "README.md", ".gitignore", "codemagic.yaml", "ShenWall-hotdog.zip",
    ".github", "ShenWall.xcodeproj", "ShenWall", "Tests", "ThirdParty", "scripts",
]
EXCLUDED = {".DS_Store", ".git", "xcuserdata", "DerivedData", "build", "__pycache__"}
OUTPUT.parent.mkdir(parents=True, exist_ok=True)

with tempfile.NamedTemporaryFile(dir=OUTPUT.parent, prefix=".shenwall-source-", suffix=".zip", delete=False) as temporary:
    temporary_path = Path(temporary.name)
try:
    with ZipFile(temporary_path, "w", compression=ZIP_DEFLATED) as archive:
        for entry in ENTRIES:
            path = ROOT / entry
            if not path.exists():
                raise FileNotFoundError(path)
            candidates = [path] if path.is_file() else sorted(path.rglob("*"))
            for file in candidates:
                relative = file.relative_to(ROOT)
                if (not file.is_file() or file.is_symlink() or
                    any(part in EXCLUDED for part in relative.parts) or
                    file.suffix == ".xcuserstate" or file.resolve() == OUTPUT):
                    continue
                archive.write(file, arcname=str(Path("ShenWall-project") / relative))
    os.replace(temporary_path, OUTPUT)
except BaseException:
    temporary_path.unlink(missing_ok=True)
    raise
print(f"Source archive: {OUTPUT}")
