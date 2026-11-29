#!/usr/bin/env python3
"""Validate only non-secret selectors for an isolated acceptance owner audit.

The signed client receipt is not audit evidence. Run the independent read-only DB
audit against the same stack, using the expected signers from the mint phase.
Capture this command's stdout privately; never upload or display it.
"""
import datetime as dt
import json
import os
from pathlib import Path
import re
import stat
import sys

KEYS = {
    "format", "school", "caseId", "learner", "sourceYear", "sourceClass",
    "sourceTerm", "card", "reportVersion", "exam", "markVersion",
    "guardianSubject", "publisherSubject", "schoolToday", "timeZone",
}
EXPECTED = {
    "format": "eduverse.active-report-boundary/v1",
    "school": "ab100000-0000-4000-8000-000000000001",
    "sourceYear": "ae010000-0000-4000-8001-000000000001",
    "sourceClass": "ae010000-0000-4000-8002-000000000001",
    "timeZone": "Asia/Kolkata",
}
MARKER = {"format": "eduverse.active-report-attempt/v1"}
UUID = re.compile(r"[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}", re.ASCII)
DAY = re.compile(r"20[0-9]{2}-[0-9]{2}-[0-9]{2}", re.ASCII)
WORKSPACE = re.compile(r"/tmp/edu-auth-check\.[a-zA-Z0-9]{6}", re.ASCII)
NIL = "00000000-0000-0000-0000-000000000000"
ORDER = ("school", "caseId", "learner", "sourceYear", "sourceClass", "sourceTerm",
         "card", "reportVersion", "exam", "markVersion", "guardianSubject",
         "publisherSubject", "schoolToday", "timeZone")


def no_duplicate_members(pairs):
    obj = {}
    for key, val in pairs:
        if key in obj:
            raise ValueError("duplicate selector")
        obj[key] = val
    return obj


def exact_id(value):
    return type(value) is str and UUID.fullmatch(value) and value != NIL


def read_file(directory, name, limit):
    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    with os.fdopen(fd, "rb") as inp:
        meta = os.fstat(inp.fileno())
        if not stat.S_ISREG(meta.st_mode) or stat.S_IMODE(meta.st_mode) != 0o600 or meta.st_uid != os.geteuid() or meta.st_nlink != 1:
            raise ValueError("not a private fixture record")
        if not 2 <= meta.st_size <= limit:
            raise ValueError("fixture size")
        body = inp.read(limit + 1)
        after = os.fstat(inp.fileno())
        if len(body) != meta.st_size or meta.st_mtime_ns != after.st_mtime_ns or meta.st_ctime_ns != after.st_ctime_ns:
            raise ValueError("fixture changed mid-read")
        if not body.endswith(b"\n") or body.count(b"\n") != 1 or b"\r" in body:
            raise ValueError("not a single JSON line")
        return json.loads(body.decode("utf-8"), object_pairs_hook=no_duplicate_members), meta


def validate(workspace, term, school_day, guardian, publisher):
    if not WORKSPACE.fullmatch(workspace) or Path(workspace).parent != Path("/tmp") or os.geteuid() == 0:
        raise ValueError("not a private runner")
    if len({term, guardian, publisher}) != 3 or not all(map(exact_id, (term, guardian, publisher))):
        raise ValueError("invalid expected independent actors or term")
    if not DAY.fullmatch(school_day) or dt.date.fromisoformat(school_day).isoformat() != school_day:
        raise ValueError("invalid school day")

    directory = os.open(workspace, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        meta = os.fstat(directory)
        if meta.st_uid != os.geteuid() or stat.S_IMODE(meta.st_mode) != 0o700:
            raise ValueError("workspace is not private")
        mark, start = read_file(directory, "active-report-started.json", 128)
        result, end = read_file(directory, "active-report-boundary.json", 2048)
        if mark != MARKER or start.st_ino == end.st_ino or end.st_mtime_ns < start.st_mtime_ns:
            raise ValueError("invalid one-shot phase ordering")
    finally:
        os.close(directory)

    if type(result) is not dict or set(result) != KEYS or any(result[k] != v for k, v in EXPECTED.items()):
        raise ValueError("incorrect boundary shape or original placement")
    if (result["sourceTerm"], result["guardianSubject"], result["publisherSubject"], result["schoolToday"]) != (
        term, guardian, publisher, school_day
    ):
        raise ValueError("boundary does not match reviewed input")
    for key in ("reportVersion", "markVersion"):
        if type(result[key]) is not int or result[key] != 1:
            raise ValueError("not the first exact release")
    ids = [result[k] for k in ORDER if k not in {"reportVersion", "markVersion", "schoolToday", "timeZone"}]
    if not all(map(exact_id, ids)) or len(set(ids)) != len(ids):
        raise ValueError("invalid synthetic identity")
    return tuple(str(result[key]) for key in ORDER)


if __name__ == "__main__":
    try:
        if len(sys.argv) != 6:
            raise ValueError("expected fixed runner arguments")
        fields = validate(*sys.argv[1:])
    except (OSError, ValueError, TypeError, RecursionError):
        sys.exit("Active report fixture selectors unavailable.")
    print("\n".join(fields))
