#!/usr/bin/env python3
"""Select an installed stable Xcode 26.x, including Codemagic's active Xcode."""
from pathlib import Path
import os
import re
import subprocess
import sys

VERSION_PATTERN = re.compile(r"^Xcode\s+(\d+(?:\.\d+)*)\b", re.MULTILINE)
applications = Path(os.environ.get("XCODE_APPS_PATH", "/Applications"))

# Codemagic commonly exposes the selected Xcode as Xcode.app (or through
# DEVELOPER_DIR), rather than naming it Xcode_26.x.app as GitHub runners do.
developer_dirs: set[Path] = set()
for value in (os.environ.get("DEVELOPER_DIR"),):
    if value:
        developer_dirs.add(Path(value))
try:
    selected = subprocess.run(
        ["xcode-select", "-p"], check=True, capture_output=True, text=True
    ).stdout.strip()
    if selected:
        developer_dirs.add(Path(selected))
except (OSError, subprocess.CalledProcessError):
    pass

for app in applications.glob("*.app"):
    developer_dirs.add(app / "Contents/Developer")

candidates: dict[tuple[int, ...], Path] = {}
observed_versions: set[str] = set()
for developer_dir in developer_dirs:
    try:
        developer_dir = developer_dir.resolve(strict=True)
    except OSError:
        continue
    xcodebuild = developer_dir / "usr/bin/xcodebuild"
    if not xcodebuild.is_file():
        continue
    try:
        result = subprocess.run(
            [str(xcodebuild), "-version"],
            check=True,
            capture_output=True,
            text=True,
            env={**os.environ, "DEVELOPER_DIR": str(developer_dir)},
        )
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"Could not inspect Xcode at {developer_dir}: {error}", file=sys.stderr)
        continue
    match = VERSION_PATTERN.search(result.stdout)
    if not match:
        continue
    version_text = match.group(1)
    observed_versions.add(version_text)
    version = tuple(int(component) for component in version_text.split("."))
    if version[0] == 26:
        app_path = developer_dir.parents[1]
        candidates[version] = app_path

if not candidates:
    details = ", ".join(sorted(observed_versions)) or "none detected"
    print(
        f"No installed stable Xcode 26.x was found. Detected Xcode versions: {details}. "
        "Check the Codemagic Xcode image and DEVELOPER_DIR.",
        file=sys.stderr,
    )
    sys.exit(1)

version = max(candidates)
path = candidates[version]
print(f"Xcode {'.'.join(map(str, version))}: {path}", file=sys.stderr)
print(path)
