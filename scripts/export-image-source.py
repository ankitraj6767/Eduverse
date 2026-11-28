#!/usr/bin/env python3
"""Freeze API and web Docker source contexts from an explicit local Git commit."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import unicodedata

# A reviewed checkout must not get a cache file from the offline planner.
sys.dont_write_bytecode = True
from image_build_plan import PLATFORMS, plan_for

ROOTS = ("apps/api", "apps/web")
REQUIRED = {f"{root}/{name}" for root in ROOTS for name in (".dockerignore", "Dockerfile")}
REQUIRED |= {"apps/api/pom.xml", "apps/web/package.json", "apps/web/package-lock.json"}
OBJECT_ID = re.compile(r"(?:[0-9a-f]{40}|[0-9a-f]{64})\Z")
MAX_BYTES = 64 * 1024 * 1024
MAX_FILES = 10_000


class Refused(ValueError):
    pass


def git(repo, *args, payload=None):
    # Use only existing local objects; neither worktree content nor Git filters.
    env = dict(PATH=os.defpath, LC_ALL="C", HOME="/nonexistent",
               GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null",
               GIT_NO_LAZY_FETCH="1", GIT_NO_REPLACE_OBJECTS="1",
               GIT_TERMINAL_PROMPT="0", GIT_OPTIONAL_LOCKS="0")
    try:
        return subprocess.run(
            ["git", "-c", "protocol.allow=never", "-C", os.fspath(repo), *args],
            input=payload, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            timeout=30, check=True,
        ).stdout
    except (OSError, subprocess.SubprocessError) as exc:
        raise Refused("required local Git objects unavailable") from exc


def reviewed_tree(repo, commit):
    if git(repo, "rev-parse", "--show-prefix") != b"\n":
        raise Refused("the repository path must be its checkout root")
    if git(repo, "rev-parse", "--verify", f"{commit}^{{commit}}").decode().strip() != commit:
        raise Refused("the full object ID must identify the reviewed commit itself")
    listing = git(repo, "ls-tree", "-r", "-z", "-l", "--full-tree", commit, "--", *ROOTS)
    if not listing.endswith(b"\0"):
        raise Refused("no complete Git build-context listing")
    rows = listing[:-1].split(b"\0")
    if len(rows) > MAX_FILES:
        raise Refused("Git context exceeds the bounded file count")
    seen, names = {}, set()
    result, total = [], 0
    for row in rows:
        attributes, sep, raw = row.partition(b"\t")
        if not sep or len(attributes.split()) != 4:
            raise Refused("invalid Git context entry")
        mode, kind, oid, size = (value.decode("ascii") for value in attributes.split())
        rel = raw.decode("utf-8")
        parts = rel.split("/")
        if (not any(rel.startswith(root + "/") for root in ROOTS)
                or any(p.casefold() in {"", ".", "..", ".git"} for p in parts)
                or "\\" in rel or any(ord(c) < 32 or ord(c) == 127 for c in rel)
                or rel in names):
            raise Refused("invalid or duplicate Git context path")
        for i in range(1, len(parts) + 1):
            prefix = "/".join(parts[:i])
            folded = unicodedata.normalize("NFC", prefix).casefold()
            if seen.setdefault(folded, prefix) != prefix:
                raise Refused("Git context contains a case or Unicode path collision")
        if kind != "blob" or mode not in {"100644", "100755"}:
            raise Refused("Git context contains a non-regular file, symlink or submodule")
        if not OBJECT_ID.fullmatch(oid) or not size.isascii() or not size.isdigit():
            raise Refused("invalid Git blob metadata")
        size = int(size)
        total += size
        if total > MAX_BYTES:
            raise Refused("Git context exceeds the bounded source size")
        names.add(rel)
        result.append((rel, mode, oid, size))
    if not REQUIRED <= names:
        raise Refused("a required image build input is missing in the reviewed tree")
    return result


def exact_files(repo, listing):
    request = "".join(oid + "\n" for _, _, oid, _ in listing).encode()
    stream = git(repo, "cat-file", "--batch", payload=request)
    pos = 0
    for rel, mode, oid, size in listing:
        expected = f"{oid} blob {size}\n".encode()
        if not stream.startswith(expected, pos):
            raise Refused("Git object type or byte count did not match the reviewed tree")
        pos += len(expected)
        end = pos + size
        data = stream[pos:end]
        if len(data) != size or stream[end:end+1] != b"\n":
            raise Refused("Git object stream was incomplete")
        fmt = "sha1" if len(oid) == 40 else "sha256"
        if hashlib.new(fmt, f"blob {size}\0".encode() + data).hexdigest() != oid:
            raise Refused("Git blob hash did not match the reviewed tree")
        pos = end + 1
        yield rel, mode, oid, data
    if pos != len(stream):
        raise Refused("unexpected trailing Git object data")


def receipt_for(commit, blobs):
    manifest = []
    for rel, mode, oid, data in blobs:
        manifest.append(dict(path=rel, git_blob=oid, mode=mode, size=len(data),
                             sha256=hashlib.sha256(data).hexdigest()))
    receipt = dict(commit=commit, files=manifest, scope="reviewed-git-image-source-only")
    source = (json.dumps(receipt, ensure_ascii=True, indent=2, sort_keys=True) + "\n").encode()
    lines = [f"{hashlib.sha256(source).hexdigest()}  SOURCE.json\n"]
    lines += [f"{x['sha256']}  {x['path']}\n" for x in manifest]
    return source, "".join(lines).encode("utf-8")


def inspect_output(output, blobs, source, sums):
    files = {"SOURCE.json": (source, None), "SHA256SUMS": (sums, None)}
    directories = set()
    for rel, mode, _, data in blobs:
        files[rel] = (data, int(mode[-3:], 8))
        directories.update(p.as_posix() for p in Path(rel).parents if p != Path("."))
    if not output.is_dir() or output.is_symlink():
        raise Refused("expected a real exported context directory")
    if output.stat().st_mode & 0o022:
        raise Refused("exported context directory must not be group- or world-writable")
    for path in output.rglob("*"):
        rel = path.relative_to(output).as_posix()
        if path.is_symlink():
            raise Refused("exported context contains a symlink")
        if rel in directories and path.is_dir():
            if path.stat().st_mode & 0o022:
                raise Refused("exported context directory must not be group- or world-writable")
            directories.remove(rel)
            continue
        if rel not in files or not path.is_file():
            raise Refused("unexpected path in the exported context")
        data, mode = files.pop(rel)
        meta = path.stat()
        if meta.st_nlink != 1 or meta.st_mode & 0o022:
            raise Refused("exported file must not be hardlinked or group- or world-writable")
        if (meta.st_size != len(data) or (mode is not None and meta.st_mode & 0o7777 != mode)
                or path.read_bytes() != data):
            raise Refused("exported path does not match the reviewed bytes or mode")
    if files or directories:
        raise Refused("reviewed paths are missing from the exported context")


def export(repo, commit, output, verify_only):
    if output.is_relative_to(repo):
        raise Refused("use an output directory outside the checkout")
    # Fully verify the Git data before creating a destination.
    blobs = list(exact_files(repo, reviewed_tree(repo, commit)))
    source, sums = receipt_for(commit, blobs)
    if not verify_only:
        old_umask = os.umask(0o077)
        try:
            output.mkdir(mode=0o700)
            for rel, mode, _, data in blobs:
                path = output / rel
                path.parent.mkdir(parents=True, exist_ok=True)
                with path.open("xb") as handle:
                    handle.write(data)
                    os.fchmod(handle.fileno(), int(mode[-3:], 8))
            (output / "SOURCE.json").write_bytes(source)
            (output / "SHA256SUMS").write_bytes(sums)
        finally:
            os.umask(old_umask)
    inspect_output(output, blobs, source, sums)
    return blobs, source


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path.cwd(), help="local checkout root")
    parser.add_argument("--commit", required=True, help="full approved local Git commit object ID")
    parser.add_argument("--output", type=Path, required=True, help="new private directory outside checkout")
    parser.add_argument("--verify", action="store_true", help="verify an existing export without writing")
    parser.add_argument("--plan-for", choices=PLATFORMS,
                        help="emit an offline image input plan for this platform (requires --verify)")
    args = parser.parse_args()
    if not OBJECT_ID.fullmatch(args.commit):
        parser.error("--commit must be a full lowercase Git object ID")
    if args.plan_for and not args.verify:
        parser.error("--plan-for requires --verify")
    try:
        repo = args.repo.resolve(strict=True)
        if args.output.name in {"", ".", ".."}:
            raise Refused("use a new named output directory")
        output = args.output.parent.resolve(strict=True) / args.output.name
        blobs, source = export(repo, args.commit, output, args.verify)
    except (OSError, UnicodeError, Refused) as exc:
        why = str(exc) if isinstance(exc, Refused) else "cannot read inputs or create new output"
        print(f"Image source export refused: {why}", file=sys.stderr)
        return 1
    if args.plan_for:
        plan = plan_for(args.plan_for, args.commit, source, blobs)
        print(json.dumps(plan, indent=2, sort_keys=True))
        return 1 if plan["blockers"] else 0
    action = "Verified" if args.verify else "Exported and verified"
    print(f"{action} reviewed API and web Git source contexts. No image was built, signed or published.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
