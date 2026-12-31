#!/usr/bin/env python3
"""Verify hash-locked Mac mini speed-gate files have not drifted.

The Mac mini speed gate (ios/scripts/perf-gate.py) refuses to run (exit 3)
if any file in LOCKED changes hash relative to its mini-local gate.lock.
Checking these hashes in CI lint catches accidental edits (like a lint-only
tweak to a locked script) before merge.
"""

from __future__ import annotations

import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

LOCKED_SHA256: dict[str, str] = {
    "ios/BestWishes/BestWishes/PerfTrace.swift": "deb557bc182ae2cfaad8be46f5b1fea161b024929339b3e2d0d92ebf4223a987",
    "ios/BestWishes/BestWishesUITests/BurstTapUITests.swift": "580d3c74d97f0f161d35eea00c9b1697f3f5cc742b2936ab5e79117769216ca6",
    "ios/BestWishes/BestWishesUITests/FirstTapColdUITests.swift": "bc5f7627226b0589bf9eff63c75674210f1d99b3c53554b3e1620085b744d56e",
    "ios/BestWishes/BestWishesUITests/PerfDriveUITests.swift": "0d9810e2732f0835db1c47d2742be91ad4a3685251e2b6fa65f8bcdd74ade70c",
    "ios/perf/baseline.json": "77e94f8ddda8ecb4c888b70361d06263a3a1a8e858d57a39aebb57ea54ab826a",
    "ios/scripts/make-perf-board.swift": "2f5b73761d1ff46bc60bb3f0ba7e09da478bbf279e8eb0996b04e548bf331018",
    "ios/scripts/perf-gate.py": "52604bcb82a440c484f1e9cff2df115f23121802b7c63547155602690ae53bcc",
    "ios/scripts/perf-gate.sh": "f79ec934d882d726a914caceb912cf27fc1ddd8a9309441bcfb2fc810e171c17",
    "ios/scripts/perf-report.py": "6fa04aeff2d8302bb7b91fcf981701c01a99b054bd7d733c35915a1c828adf27",
    "ios/scripts/perf-sim.sh": "597cd4549d2313e74b06755d0aead16d42467bf79d7650e731710b351976aabb",
}


def sha256_file(path: Path) -> str:
    if not path.is_file():
        return "missing"
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    mismatches: list[str] = []
    for rel, expected in sorted(LOCKED_SHA256.items()):
        actual = sha256_file(ROOT / rel)
        if actual != expected:
            mismatches.append(f"  {rel}: actual={actual} != locked={expected}")
    if mismatches:
        print(
            "FAIL: hash-locked speed-gate file(s) changed (this breaks Mac mini perf-gate.sh with exit 3):",
            file=sys.stderr,
        )
        for line in mismatches:
            print(line, file=sys.stderr)
        print(
            "Revert the edit, or if intentional, re-lock on the Mac mini and update scripts/check_perfgate_lock.py.",
            file=sys.stderr,
        )
        return 1
    print(f"perf-gate hash lock OK ({len(LOCKED_SHA256)} locked files unchanged)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
