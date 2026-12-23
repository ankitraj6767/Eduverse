"""One-case signed student lifecycle candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/signed-student-lifecycle-candidate.yml"
MANIFEST = ".github/qa/signed-student-lifecycle-candidate.json"
PINS = {
    "apps/api/src/test/java/com/eduverse/SignedStudentLifecycleTest.java": "215a860db764230ef26cfdd9998547e600836417",
    "scripts/qa/run-signed-student-lifecycle.py": "642197d9fbb2ed1b3218af019c74ca5adda538f0",
    "docs/SIGNED_STUDENT_LIFECYCLE_SCOPE.md": "34412c5142c0af08f05b5c8671f0507f22904655",
}
LEGACY_PINS = {
    "apps/api/src/main/java/com/eduverse/PublicAdmissionForms.java": "04c9c8cbebec12326346555eddf81b8ac61a316b",
    "apps/api/src/main/java/com/eduverse/AdmissionCases.java": "b104149ab5aab89c0c15822e30f3b23a1e48225d",
    "apps/api/src/main/java/com/eduverse/AdmissionEnrollments.java": "9f750cdb8c5eb38bf1a87163f8abb2625aca9f0a",
    "apps/api/src/main/java/com/eduverse/Academics.java": "954d40ad1c8f2ca52606464abb63bebe641a517e",
    "apps/api/src/main/java/com/eduverse/Attendance.java": "1ecdd860ca4ef25faf6312bb521ada4434e8cbf1",
    "apps/api/src/main/java/com/eduverse/Homework.java": "8eaf319f46ba273b2d232c1471d6c3dbacd35ab5",
    "apps/api/src/main/java/com/eduverse/HomeworkSubmissions.java": "38ea60409fad351e8915730a173872d37bd926fb",
    "apps/api/src/main/java/com/eduverse/ExamCalendars.java": "14166adf38d33005c4a638ecc45e2fbb840cba17",
    "apps/api/src/main/java/com/eduverse/ExamMarks.java": "08a54efd5cdfaa5c3002291c1e4f83764e72d2ca",
    "apps/api/src/main/java/com/eduverse/ReportCardReleases.java": "225d0c6d52ea18d63deff1068306edde6c719b6a",
    "apps/api/src/main/java/com/eduverse/ReportCardTemplates.java": "38e92e54c11df4584ab3bfaf2e5a22760b8acf26",
    "apps/api/src/test/java/com/eduverse/AdmissionPlacementExamReleaseTest.java": "f6ef23beded7c010fbd90f4277003cf9659f61fe",
    "apps/web/qa-admission-invoice-bridge-live/lineage.test.mjs": "b98d2495f51d1ef0fb57c905211c822c4c894d9d",
    "apps/web/qa-admission-invoice-continuity-live/historical.test.mjs": "5efda483f3c70f6dab64fa2ceec19c2bb206129d",
    "apps/web/qa-admission-homework-continuity-live/retained-source.test.mjs": "be6e9857c4a875bf07e13e2564e0e2a88a311908",
    "apps/web/qa-admission-exam-report-continuity-live/retained-source.test.mjs": "a23cd0f774acea765a2d2e5fe3b41f16e4abe23a",
    "infra/postgres/live-admission-invoice-bridge.sql": "acecee55b72975cf0bb8986b03bf8157a21bcca5",
    "infra/postgres/live-admission-invoice-continuity.sql": "6d4b230e45d667607fb997e82b65e42920311ff8",
    "infra/postgres/live-admission-homework-continuity.sql": "1c3c40e30eda2aa882cc113ff64db2f5e016b6d5",
    "infra/postgres/live-admission-exam-report-continuity.sql": "5cfe240fca7ae99ed40c3d1b8232b3c6639ef012",
    "scripts/qa/run-signed-school-profiles.py": "002d9af4f7e7470497266e86fdb5c5bdbafa41ee",
    "infra/postgres/01-role.sh": "7057d4cd9ae045bd2fc90935f2c947faa53406ff",
    "scripts/qa/run-signed-combined-scope.py": "5c3ce89484c48d019a851f90ceeb452be36ca0f8",
    "scripts/test-live.sh": "09ea12c5e9cde53bcc1bd54e8f893fb4eddfdcdf",
    "apps/api/pom.xml": "d8e1de38ed01777631a28f1752934518df3f47a7",
    "apps/api/src/main/java/com/eduverse/Guardians.java": "4350fff10d9e7be5c865b91bc617158763b6e358",
    "apps/api/src/main/java/com/eduverse/StudentAccounts.java": "19501615d101bdb907a2fa83f4c8eb076ba9d7a6",
    "apps/api/src/main/java/com/eduverse/ReportCardDrafts.java": "5b1cdafac234271982fa1a01101aa3ea6597c024",
    "apps/api/src/main/java/com/eduverse/SchoolInvitations.java": "1be2df055a292eb9b7c82ab0210eec8bf66075f7",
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact student lifecycle paths")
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
    need(len(fields) % 2 == 0 and 1 <= len(fields) // 2 <= 3, "unexpected change count")
    result = {}
    for i in range(0, len(fields), 2):
        old, new, before, after, status = fields[i].decode("ascii").split(" ")
        path = fields[i + 1].decode("ascii")
        need(path not in result and new == "100644" and sha(after) and status in ("A", "M"), "unexpected path/mode")
        need((status == "A" and old == ":000000" and before == "0" * 40) or
             (status == "M" and old == ":100644" and sha(before)), "invalid original mode")
        result[path] = (status, after)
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


def retained_inputs(root, reference):
    for path, pin in LEGACY_PINS.items():
        row = git(root, "ls-tree", reference, "--", path).decode("ascii").strip()
        need(row in ("100644 blob " + pin + "\t" + path,
                     "100755 blob " + pin + "\t" + path),
             "retained signed test or fixture drift")



def candidate(root, value):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == value["candidate"], "wrong candidate commit")
    tree, parent = headers(root, value["candidate"])
    need(tree == value["tree"] and parent == value["base"], "wrong candidate tree or parent")
    # Exact reviewed three blobs; not a generic protected paths allowlist.
    need(changes(root, parent, value["candidate"]) == {p: ("A", b) for p, b in PINS.items()},
         "candidate does not contain the exact reviewed three additions")
    retained_inputs(root, parent)
    retained_inputs(root, value["candidate"])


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
            print("Verified exact three signed student lifecycle additions; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Signed student lifecycle candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
