#!/usr/bin/env python3
"""Compare supplied staging metadata to one local Git commit; never connect to a DB."""

import hashlib
import os
import re
import subprocess
import sys

PREFIX = b"apps/api/src/main/resources/db/migration/"
NAME = re.compile(re.escape(PREFIX) + rb"(V([1-9][0-9]{0,8})__[-a-z0-9_]{1,120}\.sql)")
OID = re.compile(rb"[0-9a-f]{40}|[0-9a-f]{64}")
MAX_ROWS = 1024
MAX_HISTORY = 192 * 1024
MAX_LISTING = 320 * 1024


def git(repo, *args):
    env = {
        "PATH": os.defpath,
        "LC_ALL": "C",
        "HOME": "/nonexistent",
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": "/dev/null",
        "GIT_NO_LAZY_FETCH": "1",
        "GIT_ALLOW_PROTOCOL": "",
        "GIT_NO_REPLACE_OBJECTS": "1",
        "GIT_OPTIONAL_LOCKS": "0",
        "GIT_TERMINAL_PROMPT": "0",
    }
    return subprocess.run(
        ["git", "-c", "protocol.allow=never", "-C", repo, *args],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        env=env,
        check=True,
        timeout=15,
    ).stdout


def committed_inventory(repo, commit):
    if not OID.fullmatch(commit.encode("ascii")):
        raise ValueError()
    if (git(repo, "rev-parse", "--show-prefix") != b"\n"
            or git(repo, "rev-parse", "--verify", "--end-of-options", commit + "^{commit}")
            != commit.encode("ascii") + b"\n"):
        raise ValueError()

    listing = git(
        repo, "ls-tree", "-rz", "--full-tree", commit, "--", PREFIX.decode("ascii")
    )
    if not 0 < len(listing) <= MAX_LISTING or not listing.endswith(b"\0"):
        raise ValueError()
    rows = listing[:-1].split(b"\0")
    if len(rows) > MAX_ROWS:
        raise ValueError()

    expected = {}
    for entry in rows:
        header, sep, filename = entry.partition(b"\t")
        attrs = header.split(b" ")
        match = NAME.fullmatch(filename)
        if (not sep or len(attrs) != 3 or attrs[:2] != [b"100644", b"blob"]
                or len(attrs[2]) != len(commit) or not OID.fullmatch(attrs[2]) or not match):
            raise ValueError()
        script, version = match.groups()
        rank_key = int(version)
        if rank_key in expected:
            raise ValueError()
        expected[rank_key] = (version, script, entry)

    ordered = [expected[version] for version in sorted(expected)]
    history = b"".join(version + b"\t" + script + b"\ttrue\n" for version, script, _ in ordered)
    # Hash the canonical source listing, including each committed migration's
    # mode, blob ID and path; this is not a checksum of files in the database.
    source_inventory = hashlib.sha256(
        b"\0".join(entry for _, _, entry in ordered) + b"\0"
    ).hexdigest()
    return len(ordered), history, source_inventory


def check(repo, argv, data):
    if len(argv) != 2 or argv[0] != "--commit":
        raise ValueError()
    count, expected, inventory = committed_inventory(repo, argv[1])
    supplied = data.read(MAX_HISTORY + 1)
    if not 0 < len(supplied) <= MAX_HISTORY or supplied != expected:
        raise ValueError()
    return count, inventory


if __name__ == "__main__":
    try:
        count, digest = check(os.getcwd(), sys.argv[1:], sys.stdin.buffer)
    except (OSError, UnicodeError, ValueError, subprocess.SubprocessError):
        sys.exit("Offline staging migration metadata refused.")
    print(f"Staging migration metadata matches: {count} rows; source inventory SHA-256 {digest}.")
    print("No database connection or Flyway validation was performed.")
