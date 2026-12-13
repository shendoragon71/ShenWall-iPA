#!/usr/bin/env python3
"""Validate the bundle identifier or the structure of an unsigned iOS IPA.

This does not sign files and cannot establish whether any certificate, profile,
installation service or iOS version will accept the app.
"""
import argparse
from pathlib import Path, PurePosixPath
import plistlib
import re
import sys
from typing import Optional
import zipfile


def validate_bundle_id(value: str) -> None:
    if not isinstance(value, str) or len(value) > 255 or not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", value, flags=re.ASCII):
        raise ValueError("Bundle ID must contain at least two dot-separated ASCII alphanumeric/hyphen components, e.g. com.example.shenwall")


def validate_ipa(path: Path, expected_bundle_id: Optional[str] = None) -> dict:
    if expected_bundle_id is not None:
        validate_bundle_id(expected_bundle_id)
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        if len(names) != len(set(names)):
            raise ValueError("IPA contains duplicate paths")
        bad = archive.testzip()
        if bad:
            raise ValueError(f"IPA failed CRC check: {bad}")
        info_names = [n for n in names if len(PurePosixPath(n).parts) == 3
                      and PurePosixPath(n).parts[0] == "Payload"
                      and PurePosixPath(n).parts[1].endswith(".app")
                      and PurePosixPath(n).parts[2] == "Info.plist"]
        if len(info_names) != 1:
            raise ValueError("IPA must contain exactly one top-level Payload/*.app/Info.plist")
        info_path = PurePosixPath(info_names[0])
        app = str(info_path.parent) + "/"
        payload_roots = {PurePosixPath(n).parts[1] for n in names
                         if len(PurePosixPath(n).parts) >= 2 and PurePosixPath(n).parts[0] == "Payload"
                         and PurePosixPath(n).parts[1].endswith(".app")}
        if len(payload_roots) != 1:
            raise ValueError("IPA must contain exactly one top-level app")
        for name in names:
            if not name.startswith(app):
                continue
            parts = PurePosixPath(name).parts
            if "_CodeSignature" in parts or parts[-1] == "embedded.mobileprovision" or parts[-1].endswith(".xcent"):
                raise ValueError(f"IPA contains a signing artifact: {name}")
        info = plistlib.loads(archive.read(str(info_path)))
        if not isinstance(info, dict):
            raise ValueError("Info.plist must be a dictionary")
        bundle_id = info.get("CFBundleIdentifier")
        validate_bundle_id(bundle_id)
        if expected_bundle_id and bundle_id != expected_bundle_id:
            raise ValueError(f"Bundle ID {bundle_id!r} does not match requested {expected_bundle_id!r}")
        executable = info.get("CFBundleExecutable")
        if not isinstance(executable, str) or not executable or "/" in executable or executable in {".", ".."}:
            raise ValueError("Invalid CFBundleExecutable")
        if app + executable not in names:
            raise ValueError("The app executable is missing")
        if info.get("CFBundlePackageType") != "APPL":
            raise ValueError("CFBundlePackageType is not APPL")
        platforms = info.get("CFBundleSupportedPlatforms")
        if platforms is not None and (not isinstance(platforms, list) or "iPhoneOS" not in platforms):
            raise ValueError("IPA is not marked as an iPhoneOS device build")
        return {"bundle_id": bundle_id, "executable": executable,
                "minimum_ios": info.get("MinimumOSVersion", "not specified")}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    bundle = commands.add_parser("bundle-id")
    bundle.add_argument("value")
    ipa = commands.add_parser("ipa")
    ipa.add_argument("path", type=Path)
    ipa.add_argument("--bundle-id", help="Expected app bundle identifier")
    args = parser.parse_args()
    try:
        if args.command == "bundle-id":
            validate_bundle_id(args.value)
            print(f"Bundle ID OK: {args.value}")
        else:
            result = validate_ipa(args.path, args.bundle_id)
            print(f"Unsigned IPA structure OK: {result['bundle_id']} / {result['executable']} / iOS {result['minimum_ios']}+")
            print("Certificate/profile compatibility and runtime behavior must still be tested separately.")
        return 0
    except (OSError, ValueError, KeyError, zipfile.BadZipFile, plistlib.InvalidFileException) as exc:
        print(f"Validation failed: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
