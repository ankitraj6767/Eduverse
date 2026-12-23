"""One-use exact admission enrollment fixture candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/admission-enrollment-fixture-candidate.yml"
MANIFEST = ".github/qa/admission-enrollment-fixture-candidate.json"
PINS = {
    "apps/web/lib/reviewed-admission-enrollment.ts": ("0000000000000000000000000000000000000000", "aeb8cf55cac15027300cc1d858c2ec3120da8dd1"),
    "apps/web/app/workspace/[schoolId]/admissions/actions.ts": ("df2d2d0a2f2b133b54513f71f8b8cfb4650d2978", "eaca124a2a93eb48df803e6d7f4aac7f73550c0d"),
    "apps/web/lib/admission-enrollment-check.ts": ("45b45371a714288b0fb1a8e0c3fa7241d7dd4819", "cd9f18574b76d07e69526861923e3644906f9b6f"),
    "apps/web/test/admission-update-recovery.test.ts": ("cb0d9b059f8f2502528d46a8bcd3be0dd8ed2462", "3ae86c2a631375e0dffbffcd466aeb25f49eecfa"),
    "apps/web/test/admission-enrollment-check.test.ts": ("1d6323a3bc5d1c3fb98dcc2f783e4aef6d4f99a9", "4355678a369c8fb845ea1a283493a8724fa285f5"),
    "apps/web/e2e/admission-placement-fixture.mjs": ("dec0fda9beaa642233b386074a49b9b24adfed63", "77ec2a7f6b94b2ff7839d54f02b9568626cdb09a"),
    "apps/web/e2e/admission-placement.spec.ts": ("5bc5127ec4e7312af0244cd91085a469b117ac6e", "b09e318f1ec5bf27497b04ecf1598b32364ba3c8"),
}
RETAINED = {
    ".github/workflows/candidate-validation.yml": "258ee9cce26bcefac84c99204b95e3a1ebec1e5b",
    "scripts/qa/candidate_validation.py": "36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30",
    "apps/api/src/main/java/com/eduverse/AdmissionEnrollments.java": "45e7810c6146f392a67c3949c5d3be8ac07d6aac",
    "contracts/openapi/admission-enrollment.yaml": "a9c3945579ccabee974be386fa775018bc3338b7",
    "apps/web/e2e/fixture.mjs": "9a6a5a3533d5c1db491083fc42b9c59d9e0a6cfe",
    "apps/web/package-lock.json": "51535a3376f4187ed718784512eb5eb2185b8383",
    "apps/web/package.json": "9eb017b3b13672246e1de00edd82debee86a65c5",
    "apps/web/playwright.config.ts": "c37df3b7421a1265802e8152a4365217ca93ff1d",
    "apps/web/playwright.guardian-transport-delivery.config.ts": "727b6bbac0865ecc7a625c97006663b06442a328",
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact admission enrollment fixture paths")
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
    delta = changes(root, parent, head)
    need(set(delta) == {MANIFEST} and delta[MANIFEST][0] == "A", "not one-use manifest addition")
    value = manifest_value(git(root, "show", head + ":" + MANIFEST))
    need(value["base"] == parent, "wrong control parent")
    return value


# The only protected browser fixture and its ordinary recovery spec. Prove
# the exact forward AND inverse bytes, independently of caller-selected SHA.
LITERAL = {
    "apps/web/e2e/admission-placement-fixture.mjs": (
        ("        if (enrollmentScenario && !enrollmentRecorded) json(404, {});\n        else json(200, contradictoryEnrollment ? {...receipt,studentNumber:'FIX-CONTRADICTORY-OTHER'} : receipt);".encode("ascii"), "        if (path.search) { json(404, {}); return true; }\n        response.setHeader('X-Eduverse-Enrollment-Scope','current-v1');\n        if (enrollmentScenario && !enrollmentRecorded) {\n          response.writeHead(404,{'Content-Type':'application/problem+json','Cache-Control':'no-store'});\n          response.end(JSON.stringify({type:'about:blank',title:'Not Found',status:404,instance:admission+'/enrollment'}));\n        } else json(200, contradictoryEnrollment ? {...receipt,studentNumber:'FIX-CONTRADICTORY-OTHER'} : receipt);".encode("ascii")),
    ),
    "apps/web/e2e/admission-placement.spec.ts": (
        ("form.getByText('Student enrolled.',{exact:true})".encode("ascii"), "form.getByText('An enrollment is recorded for this case and student number.',{exact:true})".encode("ascii")),
        ("expect(written.enrollment).toBe(before.enrollment);".encode("ascii"), "expect(written.enrollment).toBe(before.enrollment+1); // Explicit marked absence before the single PUT.".encode("ascii")),
    ),
}


def literal_expected(path, before):
    need(0 < len(before) <= 512 * 1024, "unexpected literal source size")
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
    # Exact before and after blobs for all seven changed paths. This is not
    # a generic protected fixture allowlist; any drift needs another review.
    need(changes(root, parent, value["candidate"]) == {p: ("A" if b[0] == "0" * 40 else "M", *b) for p, b in PINS.items()},
         "candidate does not contain the exact reviewed seven changes")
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
            print("Verified exact seven reviewed admission enrollment changes; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Admission enrollment fixture candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
