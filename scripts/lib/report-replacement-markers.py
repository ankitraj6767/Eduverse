#!/usr/bin/env python3
"""Private transport of exact nonsecret replacement selectors, never signer credentials."""
import datetime as dt
import hashlib
import json
import os
import re
import stat
import sys
from zoneinfo import ZoneInfo

ID = r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}"
HEX = r"[0-9a-f]{64}"
NIL = "00000000-0000-0000-0000-000000000000"
ORDER = ("school", "caseId", "learner", "sourceYear", "sourceClass", "sourceTerm",
         "card", "exam", "guardianSubject", "publisherSubject", "schoolToday")
PIN = {"format": "eduverse.active-report-boundary/v1", "timeZone": "Asia/Kolkata",
       "school": "ab100000-0000-4000-8000-000000000001",
       "sourceYear": "ae010000-0000-4000-8001-000000000001",
       "sourceClass": "ae010000-0000-4000-8002-000000000001",
       "sourceTerm": "ae0b0000-0000-4000-8001-000000000001"}
MASK = os.O_NOFOLLOW | os.O_NONBLOCK
READY = "report-replacement-owner-ready.json"
STARTED = "report-replacement-started.json"
FINISHED = "report-replacement-finished.json"


def matches(regex, value):
    return type(value) is str and re.fullmatch(regex, value) is not None


def fixed_bytes(value):
    return (json.dumps(value, ensure_ascii=False, separators=(",", ":")) + "\n").encode()


def read(directory, name, mode=0o600):
    fd = os.open(name, os.O_RDONLY | MASK, dir_fd=directory)
    with os.fdopen(fd, "rb") as source:
        old = os.fstat(source.fileno())
        if (not stat.S_ISREG(old.st_mode) or stat.S_IMODE(old.st_mode) != mode
                or old.st_uid != os.geteuid() or old.st_nlink != 1 or not 2 <= old.st_size <= 2048):
            raise ValueError()
        raw = source.read(2049)
        after = os.fstat(source.fileno())
        if len(raw) != old.st_size or (old.st_mtime_ns, old.st_ctime_ns) != (after.st_mtime_ns, after.st_ctime_ns):
            raise ValueError()
    value = json.loads(raw)
    if type(value) is not dict or fixed_bytes(value) != raw:
        raise ValueError()
    return value, hashlib.sha256(raw).hexdigest(), old.st_mtime_ns


def original(directory):
    start, _, started = read(directory, "active-report-started.json")
    body, sha, completed = read(directory, "active-report-boundary.json")
    if start != {"format": "eduverse.active-report-attempt/v1"} or completed < started:
        raise ValueError()
    if set(body) != set(ORDER) | set(PIN) | {"reportVersion", "markVersion"}:
        raise ValueError()
    if any(body[key] != val for key, val in PIN.items()):
        raise ValueError()
    if any(type(body[key]) is not int or body[key] != 1 for key in ("reportVersion", "markVersion")):
        raise ValueError()
    ids = [body[key] for key in ORDER[:-1]]
    if not all(matches(ID, value) and value != NIL for value in ids) or len(set(ids)) != len(ids):
        raise ValueError()
    if body["schoolToday"] != dt.datetime.now(ZoneInfo(PIN["timeZone"])).date().isoformat():
        raise ValueError()
    return body, sha, completed


def require_absent(directory, names):
    for name in names:
        try:
            os.stat(name, dir_fd=directory, follow_symlinks=False)
        except FileNotFoundError:
            continue
        raise ValueError()


def main(argv):
    if len(argv) != 2 or os.geteuid() == 0 or not matches(r"/tmp/edu-auth-check\.[A-Za-z0-9]{6}", argv[1]):
        raise ValueError()
    operation, path = argv
    directory = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(directory)
        if stat.S_IMODE(info.st_mode) != 0o700 or info.st_uid != os.geteuid():
            raise ValueError()
        body, sha, recorded = original(directory)
        if operation == "before":
            require_absent(directory, (READY, STARTED, FINISHED))
            print(*(body[key] for key in ORDER), sha, sep="\n")
        elif operation == "arm":
            require_absent(directory, (READY, STARTED, FINISHED))
            raw = sys.stdin.buffer.read(132)
            if not re.fullmatch(rb"[0-9a-f]{64}\n[0-9a-f]{64}\n", raw):
                raise ValueError()
            submitted_sha, anchor = raw.decode().splitlines()
            if submitted_sha != sha:
                raise ValueError()
            value = {"format": "eduverse.report-replacement-owner-ready/v1", "boundarySha256": sha, "anchor": anchor}
            fd = os.open(READY, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o400, dir_fd=directory)
            with os.fdopen(fd, "wb") as output:
                output.write(fixed_bytes(value))
        elif operation == "after":
            ready, _, approved = read(directory, READY, 0o400)
            start, _, started = read(directory, STARTED)
            done, _, ended = read(directory, FINISHED)
            wanted = sys.stdin.buffer.read(132)
            if not re.fullmatch(rb"[0-9a-f]{64}\n[0-9a-f]{64}\n", wanted):
                raise ValueError()
            submitted_sha, anchor = wanted.decode().splitlines()
            expected = {"format": "eduverse.report-replacement-owner-ready/v1", "boundarySha256": sha, "anchor": anchor}
            template = done.get("replacementTemplate")
            if submitted_sha != sha or ready != expected or not recorded <= approved <= started <= ended:
                raise ValueError()
            if start != {"format": "eduverse.report-replacement-started/v1", "boundarySha256": sha}:
                raise ValueError()
            if (done != {"format": "eduverse.report-replacement-finished/v1", "boundarySha256": sha,
                         "anchor": anchor, "replacementTemplate": template}
                    or not matches(ID, template) or template == NIL or template in body.values()):
                raise ValueError()
            print(template)
        else:
            raise ValueError()
    finally:
        os.close(directory)


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (OSError, ValueError, TypeError, KeyError, RecursionError):
        sys.exit("Exact private report replacement selectors unavailable.")
