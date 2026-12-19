#!/usr/bin/env python3
"""Fail when line coverage of a target drops below its floor.

Usage: coverage_check.py <path to .xcresult>

The floors are a ratchet, not a goal: they sit a little under what the unit tests
reach today, so a change that leaves a lot of new code untested fails the build.
Raise them when coverage has grown; never lower one to get a change through.
"""

import json
import subprocess
import sys

# target name in the coverage report -> minimum line coverage, in percent
FLOORS = {
    "BigImmich.app": 50.0,
    "libImmichAPI.a": 90.0,
}


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2

    report = json.loads(
        subprocess.run(
            ["xcrun", "xccov", "view", "--report", "--json", sys.argv[1]],
            check=True,
            capture_output=True,
            text=True,
        ).stdout
    )
    measured = {target["name"]: target["lineCoverage"] * 100 for target in report["targets"]}

    failed = False
    for name, floor in FLOORS.items():
        if name not in measured:
            print(f"FAIL  {name}: not in the coverage report")
            failed = True
            continue
        coverage = measured[name]
        verdict = "ok  " if coverage >= floor else "FAIL"
        print(f"{verdict}  {name}: {coverage:.1f}% (floor {floor:.0f}%)")
        failed = failed or coverage < floor

    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
