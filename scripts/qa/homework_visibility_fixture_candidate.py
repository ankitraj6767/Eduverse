"""One-use exact homework visibility fixture candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/homework-visibility-fixture-candidate.yml"
MANIFEST = ".github/qa/homework-visibility-fixture-candidate.json"
PINS = {
    "apps/web/e2e/fixture.mjs": ("b9300b67e09621918504b7413ea003283c4201f5", "94a53a41c3f86f4874c8fc3f440b1a36d2cb9a5f"),
}
RETAINED = {
    "apps/web/package.json": "9eb017b3b13672246e1de00edd82debee86a65c5",
    "apps/web/package-lock.json": "51535a3376f4187ed718784512eb5eb2185b8383",
    "apps/web/playwright.config.ts": "c37df3b7421a1265802e8152a4365217ca93ff1d",
    "apps/web/playwright.guardian-transport-delivery.config.ts": "727b6bbac0865ecc7a625c97006663b06442a328",
    "apps/web/test/homework-review.test.ts": "5757fe7368eb2fc847b15be7f7e71d01dc5f625e",
    "apps/web/lib/homework-review-api.ts": "f72d2e998bfe78551673157704cc8b76d9ed3b34",
    "apps/web/lib/homework-item-wire.ts": "2778dc1c724370c5b1fc6101f4cf3cf314c35247",
    ".github/workflows/clients.yml": "e89ff7db57c0c2859a7890dbcf52d846edd80c0b",
    ".github/workflows/api.yml": "4d00f9b7e6099d32706d1c1a2be09a7635fa97b1",
    ".github/workflows/live-acceptance.yml": "39596a1a3667d84422a2c791b61813bf87f95ba8",
    "scripts/qa/candidate_validation.py": "36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30",
    "apps/api/src/main/java/com/eduverse/HomeworkFeedbacks.java": "793c90036a185ce2f33549168773f6a045b4d735",
    "contracts/openapi/school-directory.yaml": "0a6cde98657b54afbce1603466873ae25ceeaee0",
    ".github/qa/candidate-validation.json": "6bf0e0745947da88793145bb8c1e6382d4557114",
    ".github/workflows/candidate-validation.yml": "258ee9cce26bcefac84c99204b95e3a1ebec1e5b",
    "scripts/qa/test_candidate_validation.py": "355179661bef556c6dee57cf521d11d1b6cb1237",
    ".github/workflows/staff-helpdesk-note-observation-fixture-candidate.yml": "3bcbac98ae97c751b129bbe7dc450333ad2934ad",
    "scripts/qa/staff_helpdesk_note_observation_fixture_candidate.py": "9a46bcd35876e72ab2d506d244eb4eb94c9ad4f1",
    "scripts/qa/test_staff_helpdesk_note_observation_fixture_candidate.py": "a910647076a322926ef09a9ccd35b035c0ca7cb7"
}
ACTUAL = "a6f8bcdf976cb5c96c95e767dc52615ab2476547"
ACTUAL_TREE = "fe4370c1c1cdc46aca37c8e79dd22091c98523fe"
CONTROL_PATHS = {".github/workflows/homework-visibility-fixture-candidate.yml", "scripts/qa/homework_visibility_fixture_candidate.py", "scripts/qa/test_homework_visibility_fixture_candidate.py"}
DRAFT_ONLY = False  # Scoped synthetic direct-main control only; not a signed witness.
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact homework visibility fixture paths")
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


def installed_control(root, commit):
    _, actual = headers(root, commit)
    need(actual == ACTUAL and oid(root, actual + "^{tree}") == ACTUAL_TREE, "wrong frozen actual")
    delta = changes(root, actual, commit)
    need(set(delta) == CONTROL_PATHS and all(v[0] == "A" for v in delta.values()), "wrong installed A3 control")
    need(not git(root, "ls-tree", "-z", actual, "--", MANIFEST) and
         not git(root, "ls-tree", "-z", commit, "--", MANIFEST), "manifest already exists")
    retained(root, actual)
    retained(root, commit)


def control(root, head):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == head, "wrong control commit")
    _, parent = headers(root, head)
    installed_control(root, parent)
    delta = changes(root, parent, head)
    need(set(delta) == {MANIFEST} and delta[MANIFEST][0] == "A", "not one-use manifest addition")
    value = manifest_value(git(root, "show", head + ":" + MANIFEST))
    need(value["base"] == parent, "wrong control parent")
    return value


# Exact two header-only central fixture literal replacements.
# Prove forward and inverse bytes, independently of caller-selected SHA.
LITERAL = {"apps/web/e2e/fixture.mjs": tuple((a.encode("utf-8"), b.encode("utf-8")) for a,b in [["    if (request.method === 'GET' && !publication) return current ? json(200, current) : json(404, {});","    if (request.method === 'GET' && !publication) return current ? json(200, current, { 'Cache-Control': 'no-store' }) : json(404, {});"],["      reviewGrades.set(key, changed);\n      return json(200, changed);\n    }\n    if (body.submissionRevision !== answer.revision)","      reviewGrades.set(key, changed);\n      return json(200, changed, { 'Cache-Control': 'no-store' });\n    }\n    if (body.submissionRevision !== answer.revision)"]])}

def literal_expected(path, before):
    need(0 < len(before) <= 2 * 1024 * 1024, "unexpected literal source size")
    expected = before
    for original, replacement in LITERAL[path]:
        need(expected.count(original) == 1 and replacement not in expected,
             "literal replacement is not unique")
        expected = expected.replace(original, replacement)
    inverse = expected
    for original, replacement in reversed(LITERAL[path]):
        need(inverse.count(replacement) == 1, "literal inverse not unique")
        inverse = inverse.replace(replacement, original)
    need(inverse == before, "literal inverse changed other bytes")
    return expected


def verify_literals(root, base, head):
    for path in LITERAL:
        before = git(root, "show", base + ":" + path)
        after = git(root, "show", head + ":" + path)
        need(after == literal_expected(path, before), "fixture or spec changed beyond reviewed literal")


def retained(root, commit):
    for path, pin in RETAINED.items():
        expected = ("100644 blob " + pin + "\t" + path).encode("ascii") + b"\0"
        need(git(root, "ls-tree", "-z", commit, "--", path) == expected,
             "retained gate, native marker or browser input changed")


def candidate(root, value):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == value["candidate"], "wrong candidate commit")
    tree, parent = headers(root, value["candidate"])
    need(tree == value["tree"] and parent == value["base"], "wrong candidate tree or parent")
    installed_control(root, parent)
    # Exact single modified fixture path; any drift requires another review.
    need(changes(root, parent, value["candidate"]) == {p: ("A" if b[0] == "0" * 40 else "M", *b) for p, b in PINS.items()},
         "candidate does not contain the exact reviewed combined modification")
    retained(root, parent)
    retained(root, value["candidate"])
    verify_literals(root, parent, value["candidate"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("manifest", "verify"))
    parser.add_argument("--control", required=True, type=Path)
    parser.add_argument("--candidate", type=Path)
    args = parser.parse_args()
    try:
        need(not DRAFT_ONLY, "draft control cannot qualify")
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
            print("Verified exact reviewed homework visibility fixture modifications and wiring; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Homework visibility fixture candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
