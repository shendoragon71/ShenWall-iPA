#!/usr/bin/env python3
"""Select an installed iOS iPhone simulator from `simctl list devices --json`."""
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    data = json.load(stream)
for runtime in sorted(data["devices"], reverse=True):
    if ".iOS-" not in runtime:
        continue
    for device in data["devices"][runtime]:
        if device.get("isAvailable") and device["name"].startswith("iPhone"):
            print(f"::notice::Simulator: {device['name']} ({runtime})", file=sys.stderr)
            print(device["udid"])
            raise SystemExit(0)
raise SystemExit("No available iPhone simulator")
