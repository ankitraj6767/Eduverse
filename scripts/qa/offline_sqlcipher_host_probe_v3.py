"""One-use synthetic Linux host-only qualification guard."""
import argparse
import filecmp
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

BASE = 'e79b65ee7ed548a833b587f5c4478efa41c9ad43'
CANDIDATE = '4d617c2b79d6d6fd63c2a92cbbb83dc77cf3e2c1'
TREE = 'c8970471581ddfcf594604c170f0f8ba6b3f09a0'
MANIFEST = '.github/qa/offline-sqlcipher-host-probe-v3.json'
CONTROL_PATHS = [".github/workflows/offline-sqlcipher-host-probe-v3.yml","scripts/qa/offline_sqlcipher_host_probe_v3.py"]
PINS = {"qa/offline_sqlcipher_host_probe/README.md":"ea72c22e7033bea4fa99f41b83b484f07a1a3a12","qa/offline_sqlcipher_host_probe/bin/probe.dart":"e1d573ff8655a1fa430797ded3b98ce9dfe34d98","qa/offline_sqlcipher_host_probe/pubspec.lock":"516d116b860df35253d0951fa3937765a3533af5","qa/offline_sqlcipher_host_probe/pubspec.yaml":"32d8c392372b1066ee6f95a9c0bfb6426af7ec46"}
MANIFEST_BYTES = "{\"version\":1,\"base\":\"e79b65ee7ed548a833b587f5c4478efa41c9ad43\",\"candidate\":\"4d617c2b79d6d6fd63c2a92cbbb83dc77cf3e2c1\",\"tree\":\"c8970471581ddfcf594604c170f0f8ba6b3f09a0\",\"paths\":[\"qa/offline_sqlcipher_host_probe/README.md\",\"qa/offline_sqlcipher_host_probe/bin/probe.dart\",\"qa/offline_sqlcipher_host_probe/pubspec.lock\",\"qa/offline_sqlcipher_host_probe/pubspec.yaml\"],\"lockSha256\":\"7eb7abb2a3b16099e122adea869a5586185b0b46e3c0a012fb36e6b1de3c3c51\",\"nativeSha256\":\"c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f\",\"provenanceRun\":51625643375,\"provenanceJob\":159572095986}\n".encode("ascii")


def require(condition):
    if not condition:
        raise ValueError("literal guard rejected")


def git(root, *args):
    return subprocess.check_output(
        ["/usr/bin/git", "-C", str(root), *args],
        stderr=subprocess.DEVNULL,
        env={"PATH": "/usr/bin:/bin", "LANG": "C", "GIT_CONFIG_NOSYSTEM": "1",
             "GIT_CONFIG_GLOBAL": "/dev/null"},
    )


def revision(root, ref):
    return git(root, "rev-parse", "--verify", ref).decode("ascii").strip()


def additions(root, parent, child):
    raw = git(root, "diff-tree", "--no-commit-id", "--name-status", "-r",
              "--no-renames", "-z", parent, child)
    parts = raw.decode("utf-8").split("\x00")
    require(parts[-1] == "")
    pairs = list(zip(parts[0:-1:2], parts[1:-1:2]))
    require(len(parts) == 2 * len(pairs) + 1)
    require(all(status == "A" for status, _ in pairs))
    return sorted(path for _, path in pairs)


def single_parent(root, child, parent):
    require(git(root, "rev-list", "--parents", "-n", "1", child).decode("ascii")
            .strip().split() == [child, parent])


def verify(control, source):
    head = revision(control, "HEAD")
    installed = revision(control, "HEAD^")
    single_parent(control, head, installed)
    single_parent(control, installed, BASE)
    require(additions(control, BASE, installed) == CONTROL_PATHS)
    require(additions(control, installed, head) == [MANIFEST])
    require(git(control, "show", f"{head}:{MANIFEST}") == MANIFEST_BYTES)
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
    require(event["before"] == installed and event["after"] == head)
    require(event["ref"] == "refs/heads/main")
    require(event["repository"]["full_name"] == "ankitraj6767/Eduverse")
    require(all(event[key] is False for key in ("created", "deleted", "forced")))
    require(os.environ.get("GITHUB_RUN_ATTEMPT") == "1")
    require(revision(source, "HEAD") == CANDIDATE)
    require(revision(source, "HEAD^{tree}") == TREE)
    single_parent(source, CANDIDATE, BASE)
    require(additions(source, BASE, CANDIDATE) == sorted(PINS))
    for path, pin in PINS.items():
        row = git(source, "ls-tree", CANDIDATE, "--", path).decode("ascii")
        require(row == f"100644 blob {pin}\t{path}\n")
        file = source / path
        require(file.is_file() and not file.is_symlink())
        require(git(source, "hash-object", "--no-filters", path).decode("ascii").strip() == pin)
    require(not git(control, "status", "--porcelain", "--untracked-files=all"))
    require(not git(source, "status", "--porcelain", "--untracked-files=all"))


def check_bundle(output, runtime):
    # Exact Dart 3.14 Linux busyBoxStyle CLI layout. The launcher is copied
    # from the independently hash-verified SDK, while libdartaotprobe.so is
    # the fresh compiler output. The sole other native asset must match the
    # verified signed public release, byte for byte.
    bundle = output / "bundle"
    for directory in (output, bundle, bundle / "bin", bundle / "lib"):
        require(directory.is_dir() and not directory.is_symlink())
    require({p.name for p in output.iterdir()} == {"bundle"})
    require({p.name for p in bundle.iterdir()} == {"bin", "lib"})
    print("BUNDLE_STAGE layout SUCCESS")
    executable = bundle / "bin" / "probe"
    require(list((bundle / "bin").iterdir()) == [executable])
    for file in (executable, runtime):
        require(file.is_file() and not file.is_symlink() and os.access(file, os.X_OK))
        require(0 < file.stat().st_size <= 64 * 1024 * 1024)
    require(executable.stat().st_size == runtime.stat().st_size)
    require(filecmp.cmp(executable, runtime, shallow=False))
    print("BUNDLE_STAGE launcher SUCCESS")
    libraries = list((bundle / "lib").iterdir())
    require(len(libraries) == 2 and all(p.is_file() and not p.is_symlink() for p in libraries))
    snapshot = bundle / "lib" / "libdartaotprobe.so"
    require(snapshot in libraries and 64 <= snapshot.stat().st_size <= 64 * 1024 * 1024)
    with snapshot.open("rb") as stream:
        header = stream.read(64)
    require(len(header) == 64 and header[:7] == b"\x7fELF\x02\x01\x01")
    require(header[16:20] == b"\x03\x00\x3e\x00")
    print("BUNDLE_STAGE snapshot SUCCESS")
    library = next(p for p in libraries if p != snapshot)
    require(0 < library.stat().st_size <= 12000000)
    require(hashlib.sha256(library.read_bytes()).hexdigest() ==
            "c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f")
    print("BUNDLE exact SDK launcher, fresh ELF64 x86-64 AOT snapshot and singleton native asset SHA256 verified.")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="mode", required=True)
    verify_cmd = sub.add_parser("verify")
    verify_cmd.add_argument("--control", type=Path, required=True)
    verify_cmd.add_argument("--candidate", type=Path, required=True)
    bundle_cmd = sub.add_parser("bundle")
    bundle_cmd.add_argument("--output", type=Path, required=True)
    bundle_cmd.add_argument("--runtime", type=Path, required=True)
    args = parser.parse_args()
    if args.mode == "verify":
        verify(args.control, args.candidate)
        print("Literal host-only QA candidate and trigger verified.")
    else:
        check_bundle(args.output, args.runtime)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError, KeyError):
        sys.exit("Host-only guard failed; no qualification claim.")
