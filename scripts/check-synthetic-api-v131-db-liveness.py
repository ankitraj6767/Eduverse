#!/usr/bin/env python3
"""Offline assertions for the one-shot current V131 synthetic API/DB startup proof."""
import json
from pathlib import Path
import re
import sys

def require(ok):
    if not ok:
        raise ValueError("invalid observation")

def unique(pairs):
    result = {}
    for name, value in pairs:
        require(name not in result)
        result[name] = value
    return result

def limited(path, n=65536):
    with Path(path).open("rb") as file:
        raw = file.read(n+1)
    require(0 < len(raw) <= n)
    return raw

def health(raw):
    # The unchanged anonymous aggregate health route exposes only its status.
    head, sep, tail = raw.rpartition(b"\n")
    require(sep == b"\n" and tail == b"200" and len(head) <= 1024)
    require(json.loads(head, object_pairs_hook=unique) == {"status": "UP"})

def migrations(names, history):
    prefix = "apps/api/src/main/resources/db/migration/"
    expected = {}
    for path in names.decode("ascii").splitlines():
        match = re.fullmatch(re.escape(prefix)+r"(V([1-9][0-9]*)__[-a-z0-9_]+\.sql)", path)
        require(match is not None)
        filename, revision = match.groups()
        require(revision not in expected)
        expected[revision] = filename
    require(len(expected) == 109 and min(map(int, expected)) == 1 and max(map(int, expected)) == 131)
    reviewed = b"".join(
        f"{v}\t{expected[v]}\ttrue\n".encode("ascii") for v in sorted(expected, key=int)
    )
    require(history == reviewed)

def topology(role, cid, expected_image, peer, raw):
    def hex_id(value): return isinstance(value, str) and re.fullmatch(r"[0-9a-f]{64}", value)
    require(hex_id(cid))
    require(re.fullmatch(r"sha256:[0-9a-f]{64}", expected_image) is not None)
    obj = json.loads(raw, object_pairs_hook=unique)
    require(isinstance(obj,dict) and set(obj) == {
        "id","image","network","publishAll","bindings","privileged","readonly","user",
        "entrypoint","capDrop","securityOpt","logDriver","tmpfs","mounts"
    })
    require(obj["id"] == cid and obj["image"] == expected_image and obj["privileged"] is False)
    require(obj["readonly"] is True and obj["publishAll"] is False and obj["bindings"] in ({}, None))
    require(obj["capDrop"] == ["ALL"] and obj["securityOpt"] == ["no-new-privileges"] and obj["logDriver"] == "none")
    expected_tmpfs = {
        "db": {"/tmp", "/var/lib/postgresql/data", "/var/run/postgresql"},
        "api": {"/tmp"},
    }
    require(role in expected_tmpfs and isinstance(obj["tmpfs"], dict))
    require(set(obj["tmpfs"]) == expected_tmpfs[role])
    require(all(isinstance(value, str) and {"noexec", "nodev", "nosuid"} <= set(value.split(","))
                for value in obj["tmpfs"].values()))
    mounts = obj["mounts"]
    require(isinstance(mounts, list) or mounts is None)
    destinations = set()
    binds = set()
    for item in mounts or []:
        require(isinstance(item, dict))
        target = item.get("Destination")
        require(isinstance(target, str) and target not in destinations)
        destinations.add(target)
        if item.get("Type") == "tmpfs":
            require(target in expected_tmpfs[role])
        else:
            require(role == "db" and item.get("Type") == "bind" and item.get("RW") is False
                    and target == "/docker-entrypoint-initdb.d/01-role.sh")
            binds.add(target)
    require(binds == ({"/docker-entrypoint-initdb.d/01-role.sh"} if role == "db" else set()))
    if role == "db":
        require(peer == "-" and obj["network"] == "none" and obj["user"] == "999:999")
        require(obj["entrypoint"] == ["docker-entrypoint.sh"])
    elif role == "api":
        require(hex_id(peer) and peer != cid and obj["network"] == "container:"+peer)
        require(obj["user"] == "10001:10001" and obj["entrypoint"] == ["java","-jar","/opt/eduverse/school-api.jar"])
    else:
        raise ValueError("unknown role")

def main(args):
    mode, *argv = args
    if mode == "health":
        (path,) = argv
        health(limited(path, 1028))
    elif mode == "migrations":
        a, b = argv
        migrations(limited(a), limited(b))
    elif mode == "topology":
        role, cid, image, peer, path = argv
        topology(role, cid, image, peer, limited(path, 4096))
    else:
        raise ValueError("unknown mode")

if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (OSError, ValueError, TypeError, KeyError, RecursionError):
        sys.exit("Synthetic liveness observation refused.")
