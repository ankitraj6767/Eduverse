"""Fail-closed guard for one same-repository, synthetic candidate checkout.

The trusted control checkout is a manifest-only main push. The candidate
must be a detached, one-parent sibling whose exact tree and paths match the
reviewed manifest. No network, Git ref changes, secret reads or test execution.
"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
MANIFEST = ".github/qa/candidate-validation.json"
SHA = re.compile(r"[0-9a-f]{40}\Z")
LIMIT = 16 * 1024
MAX_PATHS = 40
API_JAVA = re.compile(r"apps/api/src/(?:main|test)/java/com/eduverse/(?:[A-Za-z0-9_]+/)*[A-Za-z0-9_]+\.java\Z")
API_MIGRATION = re.compile(r"apps/api/src/main/resources/db/migration/V[1-9][0-9]*__[A-Za-z0-9_]+\.sql\Z")
API_CONTRACT = re.compile(r"contracts/openapi/[A-Za-z0-9_-]+\.yaml\Z")
FLUTTER_DART = re.compile(r"apps/mobile/(?:lib|test)/(?:[A-Za-z0-9_]+/)*[A-Za-z0-9_]+\.dart\Z")
# Keep ordinary source and actually collected tests separate from runner/config
# files. Only simple Next dynamic segments are eligible; not catch-all routes.
WEB_SEGMENT = r"(?:[A-Za-z0-9_-]+|\[[A-Za-z][A-Za-z0-9_]*\])"
WEB_APP = re.compile(r"apps/web/app/(?:" + WEB_SEGMENT + r"/)*[A-Za-z0-9_-]+\.tsx?\Z")
WEB_LIB = re.compile(r"apps/web/lib/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.tsx?\Z")
WEB_UNIT = re.compile(r"apps/web/test/[A-Za-z0-9_-]+\.test\.ts\Z")
WEB_E2E = re.compile(r"apps/web/e2e/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.spec\.tsx?\Z")
WEB_PROTECTED_SOURCE = frozenset(
    name + extension for name in ("config", "runner", "build", "setup", "package", "lock")
    for extension in (".ts", ".tsx")
)
DOCS = frozenset(("docs/IMPLEMENTATION_TRACKER.md", "docs/ACCEPTANCE_MATRIX.md", "docs/NEXT_MILESTONE.md"))


class CandidateError(ValueError):
    pass


def require(condition, message):
    if not condition:
        raise CandidateError(message)


def unique_fields(pairs):
    value = {}
    for key, item in pairs:
        require(key not in value, "duplicate manifest key")
        value[key] = item
    return value


def bad_number(_):
    raise CandidateError("invalid manifest number")


def is_sha(value):
    return type(value) is str and SHA.fullmatch(value) is not None


def app_path(lane, path):
    if type(path) is not str or len(path) > 240:
        return False
    if lane == "api":
        return bool(API_JAVA.fullmatch(path) or API_MIGRATION.fullmatch(path))
    if lane == "flutter":
        return bool(FLUTTER_DART.fullmatch(path))
    if lane == "web":
        return (path.rsplit("/", 1)[-1].lower() not in WEB_PROTECTED_SOURCE and
                bool(WEB_APP.fullmatch(path) or WEB_LIB.fullmatch(path)
                     or WEB_UNIT.fullmatch(path) or WEB_E2E.fullmatch(path)))
    return False


def allowed_path(lane, path):
    if app_path(lane, path):
        return True
    return type(path) is str and (path in DOCS or
           (lane == "api" and API_CONTRACT.fullmatch(path) is not None))


def parse_manifest(raw):
    require(0 < len(raw) <= LIMIT, "manifest size invalid")
    value = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_fields,
                       parse_constant=bad_number)
    require(type(value) is dict and value.keys() == {
        "version", "lane", "base", "candidate", "tree", "paths",
    }, "unexpected manifest fields")
    require(type(value["version"]) is int and value["version"] == 1,
            "unsupported manifest version")
    require(type(value["lane"]) is str and value["lane"] in ("api", "flutter", "web"),
            "unsupported candidate lane")
    require(all(is_sha(value[key]) for key in ("base", "candidate", "tree"))
            and value["base"] != value["candidate"], "invalid candidate identities")
    paths = value["paths"]
    require(type(paths) is list and 1 <= len(paths) <= MAX_PATHS
            and all(allowed_path(value["lane"], path) for path in paths),
            "candidate path not allowlisted")
    require(paths == sorted(set(paths)), "candidate paths must be unique and sorted")
    require(any(app_path(value["lane"], path) for path in paths),
            "candidate has no lane source or tests")
    return value


def git(root, *args):
    # Local commands only, pinned repository path and unambiguous full SHAs.
    # Do not honor replace objects or prompt for credentials.
    environment = dict(os.environ)
    for key in list(environment):
        if key.startswith("GIT_"):
            del environment[key]
    environment.update(GIT_NO_REPLACE_OBJECTS="1", GIT_CONFIG_NOSYSTEM="1",
                       GIT_CONFIG_GLOBAL="/dev/null", GIT_TERMINAL_PROMPT="0",
                       LC_ALL="C")
    try:
        return subprocess.run(
            ["git", "-C", str(root), *args], check=True, capture_output=True,
            env=environment, timeout=30,
        ).stdout
    except (subprocess.SubprocessError, OSError):
        raise CandidateError("local Git verification failed") from None


def check_root(root):
    expected = str(root.resolve()).encode()
    require(git(root, "rev-parse", "--show-toplevel").rstrip(b"\n") == expected,
            "unexpected checkout root")
    origin = git(root, "config", "--local", "--get", "remote.origin.url").decode().strip()
    require(origin in (ORIGIN, ORIGIN + ".git"), "unexpected checkout repository")
    require(not git(root, "status", "--porcelain", "--untracked-files=all"),
            "checkout is not clean")
    # Inspect option names only; never read values of credential-bearing config.
    names = git(root, "config", "--local", "--name-only", "--list").decode().splitlines()
    require(not any(name.lower().startswith("credential.") or
                    (name.lower().startswith("http.") and name.lower().endswith(".extraheader"))
                    or name.lower() == "core.sshcommand"
                    or name.lower().startswith(("include.", "includeif.")) for name in names),
            "checkout retains credential configuration")


def oid(root, ref):
    result = git(root, "rev-parse", "--verify", ref).decode().strip()
    require(is_sha(result), "unverified Git identity")
    return result


def commit_headers(root, sha):
    require(is_sha(sha), "invalid commit identity")
    raw = git(root, "cat-file", "commit", sha).split(b"\n\n", 1)[0]
    tree = [line[5:].decode("ascii") for line in raw.splitlines() if line.startswith(b"tree ")]
    parents = [line[7:].decode("ascii") for line in raw.splitlines() if line.startswith(b"parent ")]
    require(len(tree) == 1 and is_sha(tree[0]) and len(parents) == 1 and is_sha(parents[0]),
            "expected one-parent commit")
    return tree[0], parents[0]


def changed(root, base, head):
    require(is_sha(base) and is_sha(head), "invalid diff identities")
    data = git(root, "diff-tree", "-r", "--no-commit-id", "--no-renames",
               "--no-abbrev", "--raw", "-z", base, head)
    require(data.endswith(b"\0"), "empty or malformed change list")
    fields = data[:-1].split(b"\0")
    require(len(fields) % 2 == 0 and 1 <= len(fields) // 2 <= MAX_PATHS,
            "invalid change count")
    result = {}
    for offset in range(0, len(fields), 2):
        header = fields[offset].decode("ascii").split(" ")
        path = fields[offset + 1].decode("ascii")
        require(len(header) == 5 and header[0] in (":000000", ":100644")
                and header[1] == "100644" and is_sha(header[2]) and is_sha(header[3])
                and header[4] in ("A", "M") and path not in result,
                "unsupported path change or mode")
        require((header[4] == "A" and header[0] == ":000000" and header[2] == "0" * 40)
                or (header[4] == "M" and header[0] == ":100644"),
                "change mode mismatch")
        result[path] = header[4]
    return result


def check_event(environment):
    require(environment.get("GITHUB_ACTIONS") == "true"
            and environment.get("RUNNER_ENVIRONMENT") == "github-hosted"
            and environment.get("GITHUB_EVENT_NAME") == "push"
            and environment.get("GITHUB_REPOSITORY") == REPO
            and environment.get("GITHUB_REF") == "refs/heads/main"
            and environment.get("GITHUB_WORKFLOW_REF") ==
                REPO + "/.github/workflows/candidate-validation.yml@refs/heads/main"
            and is_sha(environment.get("GITHUB_SHA"))
            and environment.get("GITHUB_WORKFLOW_SHA") == environment.get("GITHUB_SHA"),
            "unexpected hosted candidate workflow context")
    return environment["GITHUB_SHA"]


def check_push_payload(raw, base, main_sha):
    require(0 < len(raw) <= 4 * 1024 * 1024, "push event size invalid")
    payload = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_fields,
                         parse_constant=bad_number)
    require(type(payload) is dict
            and payload.get("before") == base and payload.get("after") == main_sha
            and payload.get("ref") == "refs/heads/main"
            and all(payload.get(key) is False for key in ("forced", "created", "deleted"))
            and type(payload.get("repository")) is dict
            and payload["repository"].get("full_name") == REPO,
            "push event did not advance only the manifest commit")


def check_control(root, main_sha):
    check_root(root)
    require(oid(root, "HEAD") == main_sha, "control checkout is not manifest push")
    _, parent = commit_headers(root, main_sha)
    # Read the committed manifest, not a worktree file or user-selected URL.
    require(git(root, "cat-file", "-t", parent).strip() == b"commit",
            "control parent object unavailable")
    require(set(changed(root, parent, main_sha)) == {MANIFEST},
            "control push changed more than the manifest")
    manifest = parse_manifest(git(root, "show", main_sha + ":" + MANIFEST))
    require(manifest["base"] == parent, "manifest base is not push parent")
    return manifest


def check_candidate(root, manifest):
    check_root(root)
    require(oid(root, "HEAD") == manifest["candidate"], "checkout candidate SHA mismatch")
    require(not git(root, "branch", "--show-current").strip(), "candidate checkout is not detached")
    tree, parent = commit_headers(root, manifest["candidate"])
    require(tree == manifest["tree"] and parent == manifest["base"],
            "candidate tree or parent mismatch")
    require(git(root, "cat-file", "-t", parent).strip() == b"commit",
            "candidate parent object unavailable")
    paths = changed(root, parent, manifest["candidate"])
    require(sorted(paths) == manifest["paths"], "candidate changed-file inventory mismatch")
    require(all(allowed_path(manifest["lane"], path) for path in paths),
            "candidate changed protected files")
    require(all(not API_MIGRATION.fullmatch(path) or status == "A"
                for path, status in paths.items()), "candidate changed historical migration")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["manifest", "verify"])
    parser.add_argument("--control", type=Path, required=True)
    parser.add_argument("--candidate", type=Path)
    args = parser.parse_args()
    try:
        main_sha = check_event(os.environ)
        manifest = check_control(args.control, main_sha)
        event = os.environ.get("GITHUB_EVENT_PATH")
        require(bool(event), "push event metadata unavailable")
        with Path(event).open("rb") as stream:
            check_push_payload(stream.read(4 * 1024 * 1024 + 1), manifest["base"], main_sha)
        if args.mode == "manifest":
            require(args.candidate is None, "unexpected candidate checkout")
            # Strict values only; stdout becomes GitHub Actions step outputs.
            print("candidate=" + manifest["candidate"])
            print("lane=" + manifest["lane"])
        else:
            require(args.candidate is not None and args.candidate.resolve() != args.control.resolve(),
                    "separate candidate checkout required")
            check_candidate(args.candidate, manifest)
            print("Verified exact candidate SHA, parent, tree and changed paths.")
    except (CandidateError, ValueError, UnicodeError, OSError, RecursionError) as error:
        reason = str(error) if isinstance(error, CandidateError) else "unreadable or malformed input"
        print("Candidate validation refused: " + reason, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
