"""One-use exact split exam roster fixture candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/exam-roster-fixture-candidate.yml"
MANIFEST = ".github/qa/exam-roster-fixture-candidate.json"
PINS = {
    "apps/web/app/workspace/[schoolId]/exam-marks/actions.ts": ("8942536ffa078376e8f2529a1d5b3f9c35096675", "d9fa8114b0be12d931b2c55aea7aa37d8944da33"),
    "apps/web/app/workspace/[schoolId]/exam-marks/forms.tsx": ("2f323f273cda4d468d5bb4960e73e38eb509df61", "d01c2d5bb6be0ad1ca8d89f35324fc401891483c"),
    "apps/web/app/workspace/[schoolId]/exam-marks/page.tsx": ("051ac8b7ecd4f1449ce9ea125ba4cd7015504b06", "8b720557c861a0a377129eea6ec6b10e5aec5a32"),
    "apps/web/e2e/fixture.mjs": ("12d62682462b0a6ed72a5900c03c9752d4626b29", "e31ae1336ec9c87c6332ba36c3bc64a085027447"),
    "apps/web/lib/exam-mark-api.ts": ("e1a6dd2a5b55f3b7723e1fb2e1a4457778f1e35f", "66b42e243adf9859f4fb4d4beda0978636a9f894"),
    "apps/web/lib/exam-mark-contracts.ts": ("4a5b4f486a6034ce74657781de9dc153c34d47b1", "ce6eb13523a38d3a96acafa66a110441f80124a0"),
    "apps/web/lib/exam-mark-decision-check.ts": ("f1d0acb463d16828b982bee2c7a2015e97c08074", "0919d34187bcfb77ed9487cfeaac9e2a4a303fa8"),
    "apps/web/test/exam-mark-decision-check.test.ts": ("c2c49d01f679f9b373000382449d51b76105e0ff", "9f4991526add70f988b79829cbf1d31064ec63d5"),
    "apps/web/test/exam-mark-maximum-integrity.test.ts": ("eafd0a9bf9c82b526cb287cca2c329809d5c8fbd", "a089a4a31ccbbc966869a7e4efa3ae4996fae675"),
    "apps/web/test/exam-marks.test.ts": ("2d782f4b1868583099a0298beca3672af59bf588", "d4150a71d57f33fa784c2ca78c56b76e18158314"),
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact split exam fixture paths")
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
    need(len(fields) % 2 == 0 and 1 <= len(fields) // 2 <= 10, "unexpected change count")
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


def control(root, head):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == head, "wrong control commit")
    _, parent = headers(root, head)
    need(set(changes(root, parent, head)) == {MANIFEST}, "not manifest-only push")
    value = manifest_value(git(root, "show", head + ":" + MANIFEST))
    need(value["base"] == parent, "wrong control parent")
    return value


FIXTURE = "apps/web/e2e/fixture.mjs"
ROUTE_BEFORE = b"(mark-roster|mark-policy|students"
ROUTE_AFTER = b"(mark-roster-mode|mark-roster|mark-policy|students"
BRANCH_BEFORE = b"    if (kind === 'mark-roster' && request.method === 'GET')\n"
BRANCH_AFTER = (
    b"    if (kind === 'mark-roster-mode' && request.method === 'GET') {\n"
    b"      response.setHeader('Cache-Control','no-store');\n"
    b"      return json(200,{schoolId:tenant,examId:exam,mode:'LEGACY',firstAvailable:false,recordedAvailable:false});\n"
    b"    }\n" + BRANCH_BEFORE
)


def fixture_expected(before):
    need(0 < len(before) <= 512 * 1024, "unexpected base fixture size")
    need(before.count(ROUTE_BEFORE) == before.count(BRANCH_BEFORE) == 1,
         "fixture replacement is not unique")
    return before.replace(ROUTE_BEFORE, ROUTE_AFTER).replace(BRANCH_BEFORE, BRANCH_AFTER)


def verify_fixture(root, base, head):
    # Independently prove the literal five-line route addition, not just a
    # blob identity: no other fixture bytes, tests or controls can change.
    before = git(root, "show", base + ":" + FIXTURE)
    after = git(root, "show", head + ":" + FIXTURE)
    need(after == fixture_expected(before), "fixture changed beyond the reviewed route")


def candidate(root, value):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == value["candidate"], "wrong candidate commit")
    tree, parent = headers(root, value["candidate"])
    need(tree == value["tree"] and parent == value["base"], "wrong candidate tree or parent")
    # Exact before and after blobs for all ten modified paths. This is not
    # a generic protected fixture allowlist; any drift needs another review.
    need(changes(root, parent, value["candidate"]) == {p: ("M", *b) for p, b in PINS.items()},
         "candidate does not contain the exact reviewed ten modifications")
    verify_fixture(root, parent, value["candidate"])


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
            print("Verified exact ten reviewed exam roster changes; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Exam roster fixture candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
