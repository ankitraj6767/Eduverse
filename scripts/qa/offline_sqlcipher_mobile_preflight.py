"""One-use QA-only mobile SQLCipher target provenance guard."""
import argparse
import json
import os
import re
from pathlib import Path
import subprocess
import sys

BASE = '4406281f4efb3b25492cfeb62036b410b35e5b32'
BASE_TREE = '7352ad9ae49c2796b06f58cc778e2232b364789e'
CANDIDATE = 'd453ded91f30bdbff2875c3269388f317eeafbda'
TREE = '446d7feb7d75c4773f4ba094b37735f72356d3c6'
REPO = 'ankitraj6767/Eduverse'
ORIGIN = 'https://github.com/' + REPO
WORKFLOW = '.github/workflows/offline-sqlcipher-mobile-preflight.yml'
MANIFEST = '.github/qa/offline-sqlcipher-mobile-preflight.json'
CONTROL_PATHS = [".github/workflows/offline-sqlcipher-mobile-preflight.yml","scripts/qa/offline_sqlcipher_mobile_preflight.py"]
PINS = {"qa/offline_sqlcipher_mobile_preflight/README.md":"6b79585de50c96b29b612111b87d123330dad589","qa/offline_sqlcipher_mobile_preflight/verify_target_artifacts.py":"2cc10c57282478beef2412424f5f1dc79a2b7ebe"}
PRODUCT = {"apps/mobile/pubspec.yaml":"abae1c342e05c9e14c8f65eaa7736f1086dbcf39","apps/mobile/pubspec.lock":"f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57"}
MANIFEST_BYTES = "{\"version\":1,\"base\":\"4406281f4efb3b25492cfeb62036b410b35e5b32\",\"baseTree\":\"7352ad9ae49c2796b06f58cc778e2232b364789e\",\"candidate\":\"d453ded91f30bdbff2875c3269388f317eeafbda\",\"tree\":\"446d7feb7d75c4773f4ba094b37735f72356d3c6\",\"paths\":[\"qa/offline_sqlcipher_mobile_preflight/README.md\",\"qa/offline_sqlcipher_mobile_preflight/verify_target_artifacts.py\"],\"productPins\":{\"apps/mobile/pubspec.yaml\":\"abae1c342e05c9e14c8f65eaa7736f1086dbcf39\",\"apps/mobile/pubspec.lock\":\"f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57\"},\"release\":\"sqlite3-3.9.4\",\"upstreamSource\":\"953a51ba35a0144b47ca9715f5f3b8e4ea68ebd3\",\"artifacts\":{\"libsqlcipher4.arm.android.so\":\"05a19f280abf1826efde2a2bf137ff96fc4d580a8ae069e2e6b6bad30ec9b020\",\"libsqlcipher4.arm64.android.so\":\"3bf44cf74b12b0fca8d03db67b8c9f1698cdc88f0459cc4543837669888fe44e\",\"libsqlcipher4.x64.android.so\":\"a0754b0ea73603beb5361c90c4b91e5386cfec2244506e4da3c9a707b14dec12\",\"libsqlcipher4.arm64.ios.dylib\":\"e5946fbb87eef722357928c488814e27f495f2d1ac2811e6763dae5f8a190652\"},\"cliSha256\":\"09e70fd99387e52be0194131aafbac111d3404970ccc0a936f77654bba5f691e\",\"scope\":\"provenance and disposable dependency inputs only\"}\n".encode("ascii")


def require(condition):
    if not condition:
        raise ValueError("target literal guard rejected")


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result)
        result[key] = value
    return result


def git(root, *args):
    return subprocess.check_output(
        ["/usr/bin/git", "-C", str(root), "-c", "core.hooksPath=/dev/null", *args],
        stderr=subprocess.DEVNULL,
        env={"PATH": "/usr/bin:/bin", "LANG": "C", "GIT_CONFIG_NOSYSTEM": "1",
             "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_NO_REPLACE_OBJECTS": "1",
             "GIT_TERMINAL_PROMPT": "0"}, timeout=20)


def revision(root, ref):
    value = git(root, "rev-parse", "--verify", ref).decode("ascii").strip()
    require(re.fullmatch(r"[0-9a-f]{40}", value) is not None and value != "0" * 40)
    return value


def additions(root, parent, child):
    raw = git(root, "diff-tree", "--no-commit-id", "--raw", "--no-abbrev", "-r",
              "--no-renames", "-z", parent, child)
    require(0 < len(raw) <= 32768 and raw.endswith(b"\0"))
    parts = raw[:-1].split(b"\0")
    require(len(parts) % 2 == 0 and 1 <= len(parts) // 2 <= 2)
    paths = {}
    for i in range(0, len(parts), 2):
        old, new, before, after, status = parts[i].decode("ascii").split(" ")
        path = parts[i + 1].decode("ascii")
        require(path not in paths and old == ":000000" and new == "100644"
                and before == "0" * 40 and status == "A"
                and re.fullmatch(r"[0-9a-f]{40}", after) and after != "0" * 40)
        paths[path] = after
    return sorted(paths)


def single_parent(root, child, parent):
    require(git(root, "rev-list", "--parents", "-n", "1", child).decode("ascii")
            .strip().split() == [child, parent])


def exact_blob(root, commit, path, pin, worktree=False):
    require(git(root, "ls-tree", commit, "--", path).decode("ascii")
            == f"100644 blob {pin}\t{path}\n")
    if worktree:
        file = root / path
        require(file.is_file() and not file.is_symlink()
                and file.resolve(strict=True) == file)
        require(git(root, "hash-object", "--no-filters", path).decode("ascii").strip() == pin)


def check_root(root):
    require(root.is_absolute() and root.is_dir() and root.resolve(strict=True) == root)
    gitdir = root / ".git"
    require(gitdir.is_dir() and not gitdir.is_symlink() and gitdir.resolve(strict=True) == gitdir)
    require(git(root, "rev-parse", "--show-toplevel").decode().strip() == str(root))
    origin = git(root, "config", "--local", "--get-all", "remote.origin.url").decode().splitlines()
    require(origin in ([ORIGIN], [ORIGIN + ".git"]))
    names = git(root, "config", "--local", "--name-only", "--list").decode().lower().splitlines()
    require(not any(name.startswith(("credential.", "include.", "includeif.", "url.",
                                     "filter.", "extensions."))
                    or name in ("core.sshcommand", "core.worktree", "core.hookspath",
                                "core.alternaterefscommand", "core.alternaterefsprefixes",
                                "remote.origin.pushurl", "http.extraheader")
                    or (name.startswith("http.") and name.endswith(".extraheader"))
                    for name in names))
    require(not git(root, "for-each-ref", "--format=%(refname)", "refs/replace/"))
    for path in ("info/grafts", "objects/info/alternates", "objects/info/http-alternates"):
        require(not os.path.lexists(gitdir / path))
    require(not git(root, "branch", "--show-current").strip())
    require(not git(root, "status", "--porcelain=v1", "--untracked-files=all"))


def verify_context(head):
    require(os.environ.get("GITHUB_ACTIONS") == "true")
    require(os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted")
    require(os.environ.get("RUNNER_OS") == "Linux" and os.environ.get("RUNNER_ARCH") == "X64")
    require(sys.platform == "linux" and os.uname().machine == "x86_64" and os.getuid() != 0)
    require(os.environ.get("GITHUB_WORKFLOW_REF") == REPO + "/" + WORKFLOW + "@refs/heads/main")
    require(os.environ.get("GITHUB_WORKFLOW_SHA") == head)
    require(os.environ.get("GITHUB_SHA") == head)
    require(os.environ.get("GITHUB_RUN_ATTEMPT") == "1")
    require(os.environ.get("GITHUB_EVENT_NAME") == "push")
    require(os.environ.get("GITHUB_REPOSITORY") == REPO)
    require(os.environ.get("GITHUB_REF") == "refs/heads/main")


def verify(control, source):
    workspace = Path(os.environ["GITHUB_WORKSPACE"])
    require(control == workspace / "control" and source == workspace / "candidate")
    for root in (control, source):
        check_root(root)
    require(control != source and control not in source.parents and source not in control.parents)
    head = revision(control, "HEAD")
    verify_context(head)
    installed = revision(control, "HEAD^")
    single_parent(control, head, installed)
    single_parent(control, installed, BASE)
    require(revision(control, BASE + "^{tree}") == BASE_TREE)
    require(additions(control, BASE, installed) == CONTROL_PATHS)
    require(additions(control, installed, head) == [MANIFEST])
    require(git(control, "show", f"{head}:{MANIFEST}") == MANIFEST_BYTES)
    require((control / MANIFEST).read_bytes() == MANIFEST_BYTES)
    for path in (*CONTROL_PATHS, MANIFEST):
        pin = revision(control, f"{head}:{path}")
        exact_blob(control, head, path, pin, worktree=True)
    for path in (*PINS, *CONTROL_PATHS, MANIFEST):
        require(not git(control, "ls-tree", BASE, "--", path))
    event_path = Path(os.environ["GITHUB_EVENT_PATH"])
    require(0 < event_path.stat().st_size <= 4 * 1024 * 1024)
    with event_path.open("rb") as stream:
        raw = stream.read(4 * 1024 * 1024 + 1)
    require(0 < len(raw) <= 4 * 1024 * 1024)
    event = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_object)
    require(event["before"] == installed and event["after"] == head)
    require(event["ref"] == "refs/heads/main")
    require(event["repository"]["full_name"] == "ankitraj6767/Eduverse")
    require(all(event[key] is False for key in ("created", "deleted", "forced")))
    require(revision(source, "HEAD") == CANDIDATE)
    require(revision(source, "HEAD^{tree}") == TREE)
    require(revision(source, BASE + "^{tree}") == BASE_TREE)
    single_parent(source, CANDIDATE, BASE)
    require(additions(source, BASE, CANDIDATE) == sorted(PINS))
    for path, pin in PRODUCT.items():
        exact_blob(control, BASE, path, pin)
        exact_blob(control, head, path, pin, worktree=True)
    for path, pin in (PINS | PRODUCT).items():
        exact_blob(source, CANDIDATE, path, pin, worktree=True)
    print("TARGET_FROZEN_SOURCE_AND_PRODUCT_INPUTS VERIFIED")


if __name__ == "__main__":
    try:
        parser = argparse.ArgumentParser()
        parser.add_argument("--control", required=True, type=Path)
        parser.add_argument("--candidate", required=True, type=Path)
        args = parser.parse_args()
        verify(args.control, args.candidate)
    except Exception:
        sys.exit("Target literal guard rejected; no qualification claim.")
