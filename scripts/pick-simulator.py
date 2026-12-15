#!/usr/bin/env python3
"""Prints the UDID of the newest available simulator whose name starts with the first argument
(default "iPhone"), reading `simctl list -j` on stdin."""
import json
import re
import sys

prefix = sys.argv[1] if len(sys.argv) > 1 else "iPhone"
devices = json.load(sys.stdin)["devices"]
best = None
for runtime, entries in devices.items():
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not match:
        continue
    version = (int(match.group(1)), int(match.group(2)))
    for device in entries:
        if device.get("isAvailable") and device["name"].startswith(prefix):
            key = (version, device["name"])
            if best is None or key > best[0]:
                best = (key, device["udid"])
if best is None:
    sys.exit(f"No available {prefix} simulator found")
print(best[1])
