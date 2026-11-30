#!/usr/bin/env python3
"""Check a trusted, minimal local image-inspect projection; never starts Docker."""
import json
import re
import sys

SCHEMA = "eduverse.image-runtime-metadata/v1"
LIMIT = 4096
DIGEST = re.compile(r"sha256:[a-f0-9]{64}")
PLATFORMS = {"linux/amd64", "linux/arm64"}
RECIPES = {
    "api": ("10001:10001", "/opt/eduverse"),
    "web": ("1000:1000", "/app"),
}
FIELDS = {"format", "imageId", "os", "architecture", "user", "workingDir", "volumes"}


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError()
        result[key] = value
    return result


def invalid_number(_):
    raise ValueError()


def main(argv, stream):
    # The caller supplies the trusted ID from this platform's earlier build,
    # not an unbound tag or the registry manifest digest.
    if len(argv) != 3:
        return False
    component, platform, image_id = argv
    if component not in RECIPES or platform not in PLATFORMS or not DIGEST.fullmatch(image_id):
        return False
    try:
        raw = stream.read(LIMIT + 1)
        if not 1 <= len(raw) <= LIMIT:
            return False
        row = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_object,
                         parse_constant=invalid_number)
    except (OSError, UnicodeError, ValueError, RecursionError):
        return False
    if not isinstance(row, dict) or set(row) != FIELDS:
        return False
    uid_gid, work_dir = RECIPES[component]
    return (row["format"] == SCHEMA and row["imageId"] == image_id
            and row["os"] == "linux" and row["architecture"] == platform.split("/")[1]
            and row["user"] == uid_gid and row["workingDir"] == work_dir
            and (row["volumes"] is None or row["volumes"] == {}))


if __name__ == "__main__":
    if main(sys.argv[1:], sys.stdin.buffer):
        print("Reviewed image metadata matches; no container execution verified.")
    else:
        print("Reviewed image metadata refused.", file=sys.stderr)
        raise SystemExit(1)
