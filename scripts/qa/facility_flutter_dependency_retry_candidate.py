"""One-use exact corrected facility Flutter dependency retry verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/facility-flutter-dependency-retry-candidate.yml"
MANIFEST = ".github/qa/facility-flutter-dependency-retry-candidate.json"
PINS = {
    "apps/mobile/lib/features/workspace/data/school_directory.dart": ("4450d6bb8ac983adcca669f518d6938026c90007", "d485113303e270f4964f941d0398aa4ef79ac63b"),
    "apps/mobile/lib/features/workspace/data/school_facilities.dart": ("ec795457db3d57115de2c5728718b994ea9740c5", "860648e96cb1074fe40254a36761e9dc32d76875"),
    "apps/mobile/lib/features/workspace/presentation/school_facilities_view.dart": ("db04f3061336e643ed81e2e974167a05dd98b792", "612551cb9a913af156d1d9984d8f0a881cd1791c"),
    "apps/mobile/pubspec.lock": ("dd2ce9acc1a272c5b47e00cfc1dd781f365847d2", "f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57"),
    "apps/mobile/pubspec.yaml": ("2452246bc1686f5fff0906dad5adaccdbb9c218b", "abae1c342e05c9e14c8f65eaa7736f1086dbcf39"),
    "apps/mobile/test/school_facilities_test.dart": ("b6801a0b25258c89e3d482144287c08990ab9d24", "0eaa60130849e694a5ddeed7e5610406aff1d972"),
}
# Preserve the first immutable reviewed controls and their exact failed-attempt
# manifest. The prior job result is separately recorded by Actions; this guard
# proves its review inputs remain unchanged, not an inferred test outcome.
RETAINED = {
    ".github/qa/facility-flutter-dependency-candidate.json": "b60bd1ddbd4be72b24bee3eaaf73f5c396394112",
    ".github/workflows/facility-flutter-dependency-candidate.yml": "5744215e2a0de46cf0b01464c89ac5ea84c04c62",
    "docs/FACILITY_FLUTTER_DEPENDENCY_CANDIDATE_GATE.md": "b229b7f8bc8ff62573b4bcc192f22d4942229754",
    "scripts/qa/facility_flutter_dependency_candidate.py": "e74c1ecb172112d7d23cc52db213bc8ef97d6172",
    "scripts/qa/test_facility_flutter_dependency_candidate.py": "628f90808d90f3b4c2618dccc8af78f894a04794",
}

HEX = re.compile(r"[0-9a-f]{40}\Z")


class Refused(ValueError):
    pass


def need(ok, reason):
    if not ok:
        raise Refused(reason)


def sha(value):
    return type(value) is str and HEX.fullmatch(value) is not None and value != "0" * 40


def unique(pairs):
    result = {}
    for key, value in pairs:
        need(key not in result, "duplicate field")
        result[key] = value
    return result


def bad_number(_):
    raise Refused("invalid number")


def parse(raw, limit):
    need(0 < len(raw) <= limit, "invalid JSON size")
    return json.loads(raw.decode("utf-8"), object_pairs_hook=unique, parse_constant=bad_number)


def manifest_value(raw):
    value = parse(raw, 8192)
    need(type(value) is dict and value.keys() == {"version", "base", "candidate", "tree", "paths"}, "unexpected manifest fields")
    need(type(value["version"]) is int and value["version"] == 1, "invalid manifest version")
    need(all(sha(value[key]) for key in ("base", "candidate", "tree")) and value["base"] != value["candidate"], "invalid identity")
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact facility Flutter dependency paths")
    return value


def git(root, *args):
    # No inherited repository selectors, hooks, system/global config or replacement objects.
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(GIT_NO_REPLACE_OBJECTS="1", GIT_CONFIG_NOSYSTEM="1",
               GIT_CONFIG_GLOBAL="/dev/null", GIT_TERMINAL_PROMPT="0", LC_ALL="C")
    try:
        return subprocess.run(["/usr/bin/git", "-C", str(root), "-c", "core.hooksPath=/dev/null", *args],
                              env=env, check=True, capture_output=True, timeout=30).stdout
    except (subprocess.SubprocessError, OSError):
        raise Refused("local Git verification failed") from None


def oid(root, reference):
    value = git(root, "rev-parse", "--verify", reference).decode("ascii").strip()
    need(sha(value), "invalid local Git identity")
    return value


def check_root(root, *, detached):
    need(not root.is_symlink() and root.resolve().is_dir(), "invalid checkout directory")
    need(git(root, "rev-parse", "--show-toplevel").decode().strip() == str(root.resolve()), "wrong checkout root")
    origin = git(root, "config", "--local", "--get", "remote.origin.url").decode().strip()
    need(origin in (ORIGIN, ORIGIN + ".git"), "wrong repository")
    names = git(root, "config", "--local", "--name-only", "--list").decode().lower().splitlines()
    need(not any(n.startswith(("credential.", "include.", "includeif.", "url.", "filter.")) or
                 n == "core.sshcommand" or (n.startswith("http.") and n.endswith(".extraheader"))
                 for n in names), "checkout retains credential or rewrite configuration")
    need(not git(root, "status", "--porcelain=v1", "--untracked-files=all"), "checkout is not clean")
    if detached:
        need(not git(root, "branch", "--show-current").strip(), "checkout not detached")


def headers(root, commit):
    need(sha(commit), "invalid commit")
    raw = git(root, "cat-file", "commit", commit).split(b"\n\n", 1)[0].splitlines()
    trees = [line[5:].decode("ascii") for line in raw if line.startswith(b"tree ")]
    parents = [line[7:].decode("ascii") for line in raw if line.startswith(b"parent ")]
    need(len(trees) == len(parents) == 1 and sha(trees[0]) and sha(parents[0]), "not one-parent commit")
    need(git(root, "cat-file", "-t", parents[0]).strip() == b"commit", "parent object absent")
    return trees[0], parents[0]


def changes(root, base, head):
    raw = git(root, "diff-tree", "-r", "--no-commit-id", "--no-renames", "--no-abbrev", "--raw", "-z", base, head)
    need(0 < len(raw) <= 32768 and raw.endswith(b"\0"), "invalid change list")
    fields = raw[:-1].split(b"\0")
    need(len(fields) % 2 == 0 and 1 <= len(fields) // 2 <= 6, "unexpected change count")
    result = {}
    for i in range(0, len(fields), 2):
        old, new, before, after, status = fields[i].decode("ascii").split(" ")
        path = fields[i + 1].decode("ascii")
        need(path not in result and new == "100644" and sha(after) and status in ("A", "M"), "unexpected path/mode")
        need((status == "A" and old == ":000000" and before == "0" * 40) or
             (status == "M" and old == ":100644" and sha(before)), "invalid original mode")
        result[path] = (status, before, after)
    return result


def context(env):
    head = env.get("GITHUB_SHA")
    need(env.get("GITHUB_ACTIONS") == "true" and env.get("RUNNER_ENVIRONMENT") == "github-hosted"
         and env.get("GITHUB_EVENT_NAME") == "push" and env.get("GITHUB_REPOSITORY") == REPO
         and env.get("GITHUB_REF") == "refs/heads/main"
         and env.get("GITHUB_WORKFLOW_REF") == REPO + "/" + WORKFLOW + "@refs/heads/main"
         and env.get("GITHUB_WORKFLOW_SHA") == head and sha(head)
         and env.get("GITHUB_RUN_ATTEMPT") == "1", "unexpected hosted event")
    return head


def event_payload(raw, base, head):
    value = parse(raw, 4 * 1024 * 1024)
    need(type(value) is dict and value.get("before") == base and value.get("after") == head
         and value.get("ref") == "refs/heads/main"
         and all(value.get(k) is False for k in ("forced", "created", "deleted"))
         and type(value.get("repository")) is dict and value["repository"].get("full_name") == REPO,
         "unexpected push payload")


def retained_inputs(root, base):
    for path, expected in RETAINED.items():
        entry = git(root, "ls-tree", "-z", base, "--", path)
        need(entry == ("100644 blob " + expected + "\t" + path + "\0").encode("ascii"),
             "prior qualification input changed")


def control(root, head):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == head, "wrong control commit")
    _, parent = headers(root, head)
    need(set(changes(root, parent, head)) == {MANIFEST}, "not manifest-only push")
    value = manifest_value(git(root, "show", head + ":" + MANIFEST))
    need(value["base"] == parent, "wrong control parent")
    retained_inputs(root, parent)
    return value


PUBSPEC = "apps/mobile/pubspec.yaml"
LOCK = "apps/mobile/pubspec.lock"
YAML_BEFORE = b"  flutter:\n    sdk: flutter\n  dio: 5.11.1\n"
YAML_AFTER = b"  flutter:\n    sdk: flutter\n  crypto: 3.0.8\n  dio: 5.11.1\n"
LOCK_BEFORE = (
    b"  crypto:\n    dependency: transitive\n    description:\n"
    b"      name: crypto\n"
    b"      sha256: e3626ae6270383c9e3a549f34c9e4cd26c09ae6a9adaab2bf4737a00340efdc4\n"
    b'      url: "https://pub.dev"\n'
    b'    source: hosted\n    version: "3.0.8"\n'
)
LOCK_AFTER = LOCK_BEFORE.replace(b"dependency: transitive", b'dependency: "direct main"')
CONFIG = {PUBSPEC: (YAML_BEFORE, YAML_AFTER), LOCK: (LOCK_BEFORE, LOCK_AFTER)}


def config_expected(path, before):
    need(path in CONFIG and 0 < len(before) <= 512 * 1024, "unexpected dependency file")
    old, new = CONFIG[path]
    need(before.count(old) == 1, "dependency replacement is not unique")
    return before.replace(old, new)


def verify_configs(root, base, head):
    # Independently prove the direct dependency insertion and classification
    # change; the exact previously locked version, registry and archive hash
    # remain unchanged, as do all other dependency bytes.
    for path in CONFIG:
        before = git(root, "show", base + ":" + path)
        after = git(root, "show", head + ":" + path)
        need(after == config_expected(path, before), "dependency file changed beyond reviewed promotion")


def candidate(root, value):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == value["candidate"], "wrong candidate commit")
    tree, parent = headers(root, value["candidate"])
    need(tree == value["tree"] and parent == value["base"], "wrong candidate tree or parent")
    # Exact before and after blobs for all six modified paths. This is not
    # a generic dependency allowlist; any drift needs another review.
    need(changes(root, parent, value["candidate"]) == {p: ("M", *b) for p, b in PINS.items()},
         "candidate does not contain the exact reviewed six modifications")
    retained_inputs(root, parent)
    verify_configs(root, parent, value["candidate"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("manifest", "verify"))
    parser.add_argument("--control", required=True, type=Path)
    parser.add_argument("--candidate", type=Path)
    args = parser.parse_args()
    try:
        head = context(os.environ)
        value = control(args.control, head)
        event_file = os.environ.get("GITHUB_EVENT_PATH")
        need(bool(event_file), "absent event metadata")
        with Path(event_file).open("rb") as event:
            event_payload(event.read(4 * 1024 * 1024 + 1), value["base"], head)
        if args.mode == "manifest":
            need(args.candidate is None, "unexpected second checkout")
            print("candidate=" + value["candidate"])
        else:
            need(args.candidate is not None and args.candidate.resolve() != args.control.resolve(), "separate candidate checkout required")
            candidate(args.candidate, value)
            print("Verified exact six corrected facility Flutter changes and unchanged prior qualification inputs; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Facility Flutter dependency retry verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
