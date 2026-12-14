#!/bin/sh
set -eu
ROOT=$(CDPATH= cd "$(dirname "$0")/../.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
python3 "$ROOT/Tests/PasscodeThemes/create_fixtures.py" "$TMP/fixtures"
swiftc \
  "$ROOT/ShenWall/TendiesZipExtractor.swift" \
  "$ROOT/ShenWall/PasscodeThemesCore.swift" \
  "$ROOT/ShenWall/PasscodeThemeInstaller.swift" \
  "$ROOT/ShenWall/PasscodeThemeCreator.swift" \
  "$ROOT/Tests/PasscodeThemes/main.swift" \
  -framework Compression \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  -o "$TMP/passthm-tests"
"$TMP/passthm-tests" "$TMP/fixtures"
