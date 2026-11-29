#!/usr/bin/env python3
"""Restricted selector handoffs for the disposable signed retention test.

An acknowledged selector is not proof. Only a separate protected DB audit can
confirm retention and exact linkage after the one original registrar operation.
"""
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import stat
import sys
from zoneinfo import ZoneInfo

HERE = Path(__file__).resolve().parent
BASE = runpy.run_path(str(HERE / "active-admission-report-boundary.py"))
YEAR = "ae0c0000-0000-4000-8001-000000000001"
CLASS = "ae0c0000-0000-4000-8002-000000000001"
READY = "active-report-promotion-ready.json"
STARTED = "active-report-promotion-started.json"
RESULT = "active-report-promotion-result.json"
KEYS = {"format","activeBoundarySha256","studentId","sourceYearId","targetYearId",
        "targetClassId","promotedAt","registrarSubject"}
STAMP = re.compile(
    r"(?P<whole>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2})"
    r"(?:\.(?P<fraction>[0-9]{1,6}))?(?P<zone>Z|[+-][0-9]{2}:[0-9]{2})",
    re.ASCII,
)


def exact_file(d, name, mode, limit):
    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=d)
    with os.fdopen(fd, "rb") as f:
        a = os.fstat(f.fileno())
        if not stat.S_ISREG(a.st_mode) or a.st_uid != os.geteuid() or a.st_nlink != 1 or stat.S_IMODE(a.st_mode) != mode:
            raise ValueError("insecure retention evidence")
        if not 2 <= a.st_size <= limit:
            raise ValueError("retention file too large")
        data = f.read(limit + 1)
        after = os.fstat(f.fileno())
        if (len(data) != a.st_size or data.count(b"\n") != 1 or not data.endswith(b"\n")
            or a.st_mtime_ns != after.st_mtime_ns or a.st_ctime_ns != after.st_ctime_ns):
            raise ValueError("retention evidence changed")
        return data, a


def decode(data):
    return json.loads(data, object_pairs_hook=BASE["no_duplicate_members"])


def absence(d, path):
    try:
        os.stat(path, dir_fd=d, follow_symlinks=False)
    except FileNotFoundError:
        return
    raise ValueError("a retention attempt already exists")


def process(action, workspace, term, school_day, guardian, publisher, registrar):
    original = BASE["validate"](workspace, term, school_day, guardian, publisher)
    if not BASE["exact_id"](registrar) or registrar in original:
        raise ValueError("invalid independent registrar")

    d = os.open(workspace, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        meta = os.fstat(d)
        if meta.st_uid != os.geteuid() or stat.S_IMODE(meta.st_mode) != 0o700:
            raise ValueError("workspace")
        boundary, start = exact_file(d, "active-report-boundary.json", 0o600, 2048)
        current = decode(boundary)
        if tuple(str(current[k]) for k in BASE["ORDER"]) != original or current["format"] != BASE["EXPECTED"]["format"]:
            raise ValueError("active-report selection changed")
        digest = hashlib.sha256(boundary).hexdigest()
        handoff = {"format":"eduverse.active-report-promotion-ready/v1", "activeBoundarySha256":digest,
                   "targetYear":YEAR, "targetClass":CLASS}
        if action == "prepare":
            absence(d, STARTED)
            absence(d, RESULT)
            flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW
            fd = os.open(READY, flags, 0o400, dir_fd=d)
            with os.fdopen(fd, "wb") as target:
                encoded = (json.dumps(handoff, separators=(",", ":")) + "\n").encode("ascii")
                target.write(encoded)
                target.flush()
                os.fsync(target.fileno())
            return ()
        if action != "inspect":
            raise ValueError("unknown action")
        ready, marked = exact_file(d, READY, 0o400, 512)
        attempted, attempted_meta = exact_file(d, STARTED, 0o600, 128)
        completed, done = exact_file(d, RESULT, 0o600, 2048)
        if not start.st_mtime_ns <= marked.st_mtime_ns <= attempted_meta.st_mtime_ns <= done.st_mtime_ns:
            raise ValueError("phase out of order")
        if decode(ready) != handoff or decode(attempted) != {"format":"eduverse.active-report-promotion-attempt/v1"}:
            raise ValueError("wrong handoff or attempt")
        r = decode(completed)
        if type(r) is not dict or set(r) != KEYS:
            raise ValueError("unsupported returned selectors")
        binds = {"format":"eduverse.active-report-promotion-result/v1","activeBoundarySha256":digest,
                 "studentId":current["learner"],"sourceYearId":current["sourceYear"],
                 "targetYearId":YEAR,"targetClassId":CLASS,"registrarSubject":registrar}
        if any(r[k] != v for k,v in binds.items()):
            raise ValueError("wrong original applicant, class or actor")
        instant = r["promotedAt"]
        stamp = STAMP.fullmatch(instant) if type(instant) is str else None
        if stamp is None or stamp["zone"] == "-00:00":
            raise ValueError("noncanonical precise promotion timestamp")
        # Ubuntu 22.04's Python 3.10 accepts only 3 or 6 fractional digits.
        # Normalize the local parse copy without changing the owner-audit value.
        zone = "+00:00" if stamp["zone"] == "Z" else stamp["zone"]
        fraction = stamp["fraction"]
        parseable = stamp["whole"] + ("." + fraction.ljust(6, "0") if fraction else "") + zone
        if dt.datetime.fromisoformat(parseable).astimezone(ZoneInfo("Asia/Kolkata")).date().isoformat() != school_day:
            raise ValueError("wrong school-local promotion date")
        return instant, registrar
    finally:
        os.close(d)


if __name__ == "__main__":
    try:
        if len(sys.argv) != 8:
            raise ValueError("wrong argument count")
        items = process(*sys.argv[1:])
    except (OSError, ValueError, KeyError, TypeError, OverflowError, RecursionError):
        sys.exit("Retention fixture selector handoff failed.")
    if items:
        print("\n".join(items))
