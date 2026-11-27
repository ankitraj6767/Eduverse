#!/usr/bin/env python3
"""Check committed API Java file sizes and tracked worktree presence offline.

The restored learning-completion controller must exist in HEAD. General
committed deletions require an explicitly provided already-local baseline.
This does not inspect source contents, compile, or prove implementation.
"""
import argparse
import os
from pathlib import Path
import re
import stat
import subprocess
import sys

SOURCE = b"apps/api/src/main/java"
REQUIRED = {SOURCE + b"/com/eduverse/SchoolLearningCompletion.java"}
OBJECT_ID = re.compile(r"(?:[0-9a-f]{40}|[0-9a-f]{64})\Z")


class InvalidTree(Exception):
    pass


def git(repo, *args):
    # Never contact Git promisor remotes for a missing local object.
    env = dict(PATH=os.defpath, LC_ALL="C", HOME="/nonexistent",
               GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null",
               GIT_NO_LAZY_FETCH="1", GIT_NO_REPLACE_OBJECTS="1",
               GIT_TERMINAL_PROMPT="0", GIT_OPTIONAL_LOCKS="0")
    try:
        return subprocess.run(
            ["git", "-c", "protocol.allow=never", "-C", os.fspath(repo), *args],
            env=env, check=True, capture_output=True, timeout=20,
        ).stdout
    except (OSError, subprocess.SubprocessError) as err:
        raise InvalidTree("required local Git metadata unavailable") from err


def entries(repo, tree):
    listing = git(repo, "ls-tree", "-r", "-z", "-l", "--full-tree", tree, "--", os.fsdecode(SOURCE))
    found = {}
    if listing and not listing.endswith(b"\0"):
        raise InvalidTree("invalid Git tree listing")
    for item in listing.split(b"\0")[:-1]:
        meta, sep, name = item.partition(b"\t")
        if not sep or not name.startswith(SOURCE + b"/"):
            raise InvalidTree("unexpected Git tree path")
        if not name.endswith(b".java"):
            continue
        fields = meta.split()
        parts = name.split(b"/")
        if len(fields) != 4 or name in found or any(part in (b"", b".", b"..") for part in parts):
            raise InvalidTree("invalid Git Java tree entry")
        mode, kind, _, length = fields
        found[name] = (mode in (b"100644", b"100755") and kind == b"blob", length)
    if not found:
        raise InvalidTree("Git tree has no tracked API Java sources")
    return found


def local_stat(repo, path, directory=False):
    # Anchored directory descriptors and no-follow opens avoid both ordinary
    # symlinks and a concurrent parent swap. No source file contents are read.
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    fd = os.open(repo, flags)
    try:
        parts = path.split(b"/")
        for part in parts if directory else parts[:-1]:
            child = os.open(part, flags, dir_fd=fd)
            os.close(fd)
            fd = child
        metadata = os.fstat(fd) if directory else os.stat(parts[-1], dir_fd=fd, follow_symlinks=False)
        if not directory and not stat.S_ISREG(metadata.st_mode):
            raise InvalidTree("worktree source is not a regular file")
        return metadata
    except NotADirectoryError as err:
        raise InvalidTree("worktree source parent is not a real directory") from err
    finally:
        os.close(fd)


def check(repo, baseline):
    if git(repo, "rev-parse", "--show-prefix") != b"\n":
        raise InvalidTree("explicit repository root required")
    local_stat(repo, SOURCE, directory=True)
    head = entries(repo, "HEAD")
    expected = REQUIRED | (set(entries(repo, baseline)) if baseline else set())
    issues = [(p, "missing from committed HEAD") for p in expected - set(head)]
    for p, (regular, length) in head.items():
        if not regular or not length.isdigit():
            issues.append((p, "committed source is not an available regular blob"))
        elif int(length) == 0:
            issues.append((p, "committed Java source has zero bytes"))
        try:
            if local_stat(repo, p).st_size == 0:
                issues.append((p, "worktree Java source has zero bytes"))
        except OSError:
            issues.append((p, "worktree Java source missing or inaccessible"))
        except InvalidTree as err:
            issues.append((p, str(err)))
    return sorted(issues)


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--repo", type=Path, default=Path.cwd(), help="exact local repository root (default: cwd)")
    args.add_argument("--baseline", help="optional already-local, full baseline commit/tree object ID; reject tracked Java deletions")
    opts = args.parse_args()
    if opts.baseline and not OBJECT_ID.fullmatch(opts.baseline):
        args.error("--baseline must be a full lowercase Git object ID")
    try:
        issues = check(opts.repo.resolve(strict=True), opts.baseline)
    except (InvalidTree, OSError) as err:
        why = str(err) if isinstance(err, InvalidTree) else "required API Java worktree root missing or inaccessible"
        print(f"API source integrity: {why}", file=sys.stderr)
        return 1
    for name, problem in issues:
        print(f"API source integrity: {problem}: {ascii(os.fsdecode(name))}", file=sys.stderr)
    if issues:
        return 1
    print("API source integrity: tracked Java sources present and nonempty")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
