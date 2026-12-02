#!/usr/bin/env python3
"""Validate existing QP source caches against the planner-owned CMake pins.

No source is acquired or rewritten. Empty caches are valid: online CMake may
populate them, while offline CMake must use installed libraries or fail with
FETCHCONTENT_FULLY_DISCONNECTED enabled. Each existing cache must be a clean
checkout at the exact declared revision in either mode.
"""
import argparse
from pathlib import Path
import re
import subprocess
import sys


def validate(declaration: Path, cache: Path) -> None:
    content = declaration.read_text()
    for name in ("wolf_blasfeo", "wolf_hpipm"):
        block = re.search(rf"FetchContent_Declare\(\s*{name}\b([^)]*)\)", content)
        revision = re.search(r"\bGIT_TAG\s+([0-9a-f]{40})\b", block[1]) if block else None
        if revision is None:
            raise ValueError(f"Cannot read the immutable {name} pin from {declaration}")
        source = cache / f"{name}-src"
        if not source.exists():
            continue
        if not (source / ".git").exists():
            raise ValueError(f"{source} exists but is not a Git checkout")
        actual = subprocess.check_output(["git", "-C", str(source), "rev-parse", "HEAD"], text=True).strip()
        if actual != revision[1]:
            raise ValueError(f"{source} is not at the planner's pinned revision {revision[1]}")
        dirty = subprocess.check_output(
            ["git", "-C", str(source), "status", "--porcelain", "--untracked-files=normal"], text=True
        ).strip()
        if dirty:
            raise ValueError(f"{source} contains local changes; preserve them and select another cache")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--declaration", type=Path, required=True)
    parser.add_argument("--cache", type=Path, required=True)
    arguments = parser.parse_args()
    try:
        validate(arguments.declaration, arguments.cache)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"wolf-setup: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
