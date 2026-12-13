#!/usr/bin/env python3
"""Select the newest installed stable Xcode 26.x on a GitHub macOS runner."""
from pathlib import Path
import os
import re
import sys

pattern = re.compile(r"^Xcode_(26(?:\.\d+)*)\.app$")
applications = Path(os.environ.get("XCODE_APPS_PATH", "/Applications"))
candidates: dict[tuple[int, ...], Path] = {}
for app in applications.glob("Xcode_26*.app"):
    try:
        resolved = app.resolve(strict=True)
    except OSError:
        continue
    match = pattern.match(resolved.name)
    if match and (resolved / "Contents/Developer/usr/bin/xcodebuild").is_file():
        version = tuple(int(component) for component in match.group(1).split("."))
        candidates[version] = resolved

if not candidates:
    print(f"No installed stable Xcode 26.x was found under {applications}", file=sys.stderr)
    sys.exit(1)

version = max(candidates)
path = candidates[version]
print(f"Xcode {'.'.join(map(str, version))}: {path}", file=sys.stderr)
print(path)
