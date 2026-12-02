#!/usr/bin/env python3
"""Preserve source identity and license notices when discarding builder sources."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess


def files_below(root, *, exclude_builds=True):
    """Exclude Git internals and generated build trees, never upstream licenses."""
    for directory, children, names in os.walk(root):
        excluded = {".git"}
        if exclude_builds:
            excluded.update({"__pycache__", "build", "install", "log", ".cache"})
        children[:] = sorted(child for child in children if child not in excluded)
        for child in children:
            path = Path(directory) / child
            if path.is_symlink():
                yield path
        children[:] = [child for child in children if not (Path(directory) / child).is_symlink()]
        for name in sorted(names):
            yield Path(directory) / name


def content_digest(root):
    """Hash the actual copied setup context, including uncommitted file content."""
    digest = hashlib.sha256()
    for path in files_below(root, exclude_builds=False):
        digest.update(path.relative_to(root).as_posix().encode() + b"\0")
        kind = "symlink" if path.is_symlink() else "file"
        digest.update(f"{kind}:{stat.S_IMODE(path.lstat().st_mode):o}\0".encode())
        # A symlink's identity is its target, not a file outside this context.
        data = os.readlink(path).encode() if path.is_symlink() else path.read_bytes()
        digest.update(hashlib.sha256(data).digest())
    return digest.hexdigest()


def copy_notices(root, destination):
    for path in files_below(root):
        name = path.name.upper()
        in_license_directory = any(part.lower() in {"licenses", "licences"} for part in path.relative_to(root).parts[:-1])
        if not (in_license_directory or name.startswith(("LICENSE", "LICENCE", "COPYING", "NOTICE", "COPYRIGHT"))
                or name in {"EPL-V10.TXT", "GPL3.TXT"}):
            continue
        if not path.is_file() or not path.resolve().is_relative_to(root.resolve()):
            continue
        target = destination / path.relative_to(root)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, target)


def git(source, *arguments):
    return subprocess.check_output(["git", "-C", str(source), *arguments], text=True).strip()


def collect(workspace, setup, output, *, numerical_source=None, qp_source=None, notices_only=False):
    source = workspace / "src/wolf"
    output.mkdir(parents=True, exist_ok=True)
    # This describes the built input. wolf/.gitmodules and its gitlinks remain
    # authoritative; no installation command consumes this record as a lockfile.
    if not notices_only:
        metadata = {
            "wolf_revision": git(source, "rev-parse", "HEAD"),
            "recursive_gitlinks": git(source, "submodule", "status", "--recursive").splitlines(),
            "setup_context_sha256": content_digest(setup),
        }
        (output / "source-revisions.json").write_text(json.dumps(metadata, indent=2) + "\n")
    roots = {
        "wolf": source,
        "wolf-setup": setup,
        "numerical": numerical_source or workspace / ".cache/wolf/numerical/sources",
        "qp": qp_source or workspace / ".cache/wolf/qp",
    }
    for name, root in roots.items():
        copy_notices(root, output / "licenses" / name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workspace", type=Path, required=True)
    parser.add_argument("--setup", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--numerical-source", type=Path, help="Numerical source root when a consumer uses a different build cache")
    parser.add_argument("--qp-source", type=Path, help="QP source root when a consumer uses a different build cache")
    parser.add_argument("--notices-only", action="store_true", help="Collect licenses without Git access or another source-identity record")
    args = parser.parse_args()
    for root in (args.workspace / "src/wolf", args.setup, args.numerical_source, args.qp_source):
        if root is not None and not root.is_dir():
            parser.error(f"Missing source directory: {root}")
    collect(args.workspace, args.setup, args.output, numerical_source=args.numerical_source,
            qp_source=args.qp_source, notices_only=args.notices_only)


if __name__ == "__main__":
    main()
