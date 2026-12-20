#!/usr/bin/env python3
"""Print an xcodebuild destination for an Apple TV simulator that is installed here.

Simulator names and OS versions differ between Xcode installs (and CI runner images), so a
destination written down by name stops matching sooner or later. This picks the first
Apple TV of the newest installed tvOS runtime.
"""

import json
import os
import re
import subprocess

FALLBACK = "platform=tvOS Simulator,name=Apple TV"


def main() -> str:
    # Same default as the justfile: real Xcode, without needing `sudo xcode-select`.
    env = dict(os.environ)
    env.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
    try:
        listing = json.loads(
            subprocess.run(
                ["xcrun", "simctl", "list", "devices", "available", "--json"],
                check=True,
                capture_output=True,
                text=True,
                env=env,
            ).stdout
        )
    except (OSError, subprocess.CalledProcessError, ValueError):
        return FALLBACK

    runtimes = []
    for runtime, devices in listing.get("devices", {}).items():
        version = re.search(r"tvOS-(\d+)-(\d+)", runtime)
        if version and devices:
            runtimes.append(((int(version[1]), int(version[2])), devices))
    if not runtimes:
        return FALLBACK

    _, devices = max(runtimes, key=lambda runtime: runtime[0])
    return f"id={devices[0]['udid']}"


if __name__ == "__main__":
    print(main())
