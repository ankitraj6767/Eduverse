"""One-use synthetic Linux host-only qualification guard."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

BASE = '76f9e917573670cd36f10e1ea169206485c94ddc'
CANDIDATE = 'a1fccbb756f57edeea33dc09347cee52c45c874b'
TREE = 'd273542ee23df94d861f0494c0792f990063869a'
MANIFEST = '.github/qa/offline-sqlcipher-host-probe-v2.json'
CONTROL_PATHS = [".github/workflows/offline-sqlcipher-host-probe-v2.yml","scripts/qa/offline_sqlcipher_host_probe_v2.py"]
PINS = {"qa/offline_sqlcipher_host_probe/README.md":"7e74bc61fd9b40c77037b6cc81009fb976fe9cbe","qa/offline_sqlcipher_host_probe/bin/probe.dart":"7dd5d94a9ba18a0f941a5d1c5b132904fdd3b216","qa/offline_sqlcipher_host_probe/pubspec.lock":"516d116b860df35253d0951fa3937765a3533af5","qa/offline_sqlcipher_host_probe/pubspec.yaml":"32d8c392372b1066ee6f95a9c0bfb6426af7ec46"}
MANIFEST_BYTES = "{\"version\":1,\"base\":\"76f9e917573670cd36f10e1ea169206485c94ddc\",\"candidate\":\"a1fccbb756f57edeea33dc09347cee52c45c874b\",\"tree\":\"d273542ee23df94d861f0494c0792f990063869a\",\"paths\":[\"qa/offline_sqlcipher_host_probe/README.md\",\"qa/offline_sqlcipher_host_probe/bin/probe.dart\",\"qa/offline_sqlcipher_host_probe/pubspec.lock\",\"qa/offline_sqlcipher_host_probe/pubspec.yaml\"],\"lockSha256\":\"7eb7abb2a3b16099e122adea869a5586185b0b46e3c0a012fb36e6b1de3c3c51\",\"nativeSha256\":\"c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f\",\"provenanceRun\":51625643375,\"provenanceJob\":159572095986}\n".encode("ascii")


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


def check_bundle(output):
    # Dart 3.14 official CLI layout. No additional binary, symlink or other
    # resource is accepted. The native asset's filename may be renamed by
    # Dart's bundler; bytes must equal the independently attested release.
    bundle = output / "bundle"
    for directory in (output, bundle, bundle / "bin", bundle / "lib"):
        require(directory.is_dir() and not directory.is_symlink())
    require({p.name for p in output.iterdir()} == {"bundle"})
    require({p.name for p in bundle.iterdir()} == {"bin", "lib"})
    executable = bundle / "bin" / "probe"
    require(list((bundle / "bin").iterdir()) == [executable])
    require(executable.is_file() and not executable.is_symlink() and os.access(executable, os.X_OK))
    libraries = list((bundle / "lib").iterdir())
    require(len(libraries) == 1 and libraries[0].is_file() and not libraries[0].is_symlink())
    library = libraries[0]
    require(0 < library.stat().st_size <= 12000000)
    require(hashlib.sha256(library.read_bytes()).hexdigest() ==
            "c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f")
    print("BUNDLE exact singleton native asset SHA256 verified against signed public release.")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="mode", required=True)
    verify_cmd = sub.add_parser("verify")
    verify_cmd.add_argument("--control", type=Path, required=True)
    verify_cmd.add_argument("--candidate", type=Path, required=True)
    bundle_cmd = sub.add_parser("bundle")
    bundle_cmd.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.mode == "verify":
        verify(args.control, args.candidate)
        print("Literal host-only QA candidate and trigger verified.")
    else:
        check_bundle(args.output)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError, KeyError):
        sys.exit("Host-only guard failed; no qualification claim.")
