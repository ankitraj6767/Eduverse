#!/usr/bin/env python3
"""Check or freeze four pinned public fonts for a disposable signed PDF fixture."""
import argparse
import hashlib
import os
from pathlib import Path
import re
import stat
import sys


# Debian trixie fonts-noto-core 20201225-2: signed Debian archive custody reviewed separately.
PINNED = {
    "NotoSans-Bold.ttf": (515752, "e83493c945848ecd4a9ad0f6d19164541a0d3e23a9c952304a00a46e00272ac5"),
    "NotoSans-Regular.ttf": (512672, "89c3c497f618fdaa0b2d1e98fef93582f28c71debd2c4a8cdf41f190ced2909d"),
    "NotoSansDevanagari-Bold.ttf": (237660, "77ad688cfe1dc55185bf4edb4db3c614202c65dd23a1463ad0e23fc52bcc9a5c"),
    "NotoSansDevanagari-Regular.ttf": (229336, "79a470365ccb210fa3c7d8d8ff2e005ef9d983cfd067f735a0caf7e15070ca9f"),
}


class Refused(ValueError):
    pass


def directory(value):
    path = Path(value)
    if path.anchor != "/" or str(path) != value or ".." in path.parts:
        raise Refused("expected a canonical absolute non-symlink directory")
    flags = getattr(os, "O_PATH", os.O_RDONLY) | os.O_DIRECTORY | os.O_CLOEXEC | os.O_NOFOLLOW
    fd = os.open("/", flags)
    try:
        for part in path.parts[1:]:
            next_fd = os.open(part, flags, dir_fd=fd)
            os.close(fd)
            fd = next_fd
    except BaseException:
        os.close(fd)
        raise
    return fd


def check_bytes(name, data):
    size, digest = PINNED[name]
    if len(data) != size or hashlib.sha256(data).hexdigest() != digest:
        raise Refused("pinned report font byte count or digest did not match")


def load_faces(value):
    fd = directory(value)
    files = {}
    try:
        if os.fstat(fd).st_mode & 0o022:
            raise Refused("pinned report fonts need a protected source directory")
        for name, (size, _) in PINNED.items():
            font = os.open(name, os.O_RDONLY | os.O_CLOEXEC | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
            with os.fdopen(font, "rb") as handle:
                info = os.fstat(handle.fileno())
                if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1
                        or info.st_mode & 0o022 or info.st_size != size):
                    raise Refused("expected a protected regular pinned report font")
                files[name] = handle.read(size + 1)
                check_bytes(name, files[name])
    finally:
        os.close(fd)
    return files


def write_private_copy(value, faces):
    path = Path(value)
    if path.parent != Path("/tmp") or not re.fullmatch(r"edu-auth-check\.[A-Za-z0-9]{6}", path.name):
        raise Refused("copy requires the synthetic launcher's fresh private workspace")
    if faces.keys() != PINNED.keys():
        raise Refused("copy requires all four reviewed fonts")
    fd = directory(value)
    try:
        info = os.fstat(fd)
        if info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700:
            raise Refused("copy requires the current user's mode-0700 synthetic workspace")
        os.mkdir("report-fonts", 0o700, dir_fd=fd)
        target = os.open("report-fonts", os.O_DIRECTORY | os.O_CLOEXEC | os.O_NOFOLLOW, dir_fd=fd)
        try:
            for name, data in faces.items():
                check_bytes(name, data)
                font = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC, 0o400,
                               dir_fd=target)
                with os.fdopen(font, "wb") as handle:
                    os.fchmod(handle.fileno(), 0o400)
                    handle.write(data)
        finally:
            os.close(target)
    finally:
        os.close(fd)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_directory")
    parser.add_argument("--copy-into-synthetic-workspace")
    args = parser.parse_args()
    try:
        faces = load_faces(args.source_directory)
        if args.copy_into_synthetic_workspace is not None:
            write_private_copy(args.copy_into_synthetic_workspace, faces)
    except (Refused, OSError) as error:
        message = str(error) if isinstance(error, Refused) else "cannot inspect or freeze the pinned synthetic fonts"
        print(f"Synthetic report fonts refused: {message}.", file=sys.stderr)
        return 1
    print("Four synthetic report fonts verified offline. No report or service ran.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
