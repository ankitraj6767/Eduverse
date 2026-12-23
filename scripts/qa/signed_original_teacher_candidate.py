"""One-case signed original teacher candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/signed-original-teacher-candidate.yml"
MANIFEST = ".github/qa/signed-original-teacher-candidate.json"
PINS = {
    "apps/web/playwright.original-teacher-live.config.ts": "8764e25c9f0be7bf731975cbce73af7a2e765822",
    "apps/web/qa-original-teacher-browser-live/original-teacher.spec.ts": "ddf5b7dceccaeb30d431a651c153dd42152b78f5",
    "docs/SIGNED_ORIGINAL_TEACHER_BROWSER_SCOPE.md": "8a91af490ad439de8465cebafaf003ca18c24565",
    "infra/postgres/live-original-teacher-browser-owner.sql": "3fdd09a6630424fdf67f8c80df166da87e2d34b8",
    "infra/postgres/live-original-teacher-browser.sql": "906ae9e7d40b3507658b437a5f79e7451eda0417",
    "scripts/qa/run-signed-original-teacher-browser.sh": "cf9953fd1f6df2c619d48e1157fdf2bc14fddb11",
}
LEGACY_PINS = {
    ".github/workflows/candidate-validation.yml": ("100644", "258ee9cce26bcefac84c99204b95e3a1ebec1e5b"),
    ".github/workflows/signed-programs-candidate.yml": ("100644", "64d27759e059bcd8e58e772e9d87391c4b489cda"),
    "apps/api/pom.xml": ("100644", "d8e1de38ed01777631a28f1752934518df3f47a7"),
    "apps/api/src/main/java/com/eduverse/Academics.java": ("100644", "954d40ad1c8f2ca52606464abb63bebe641a517e"),
    "apps/api/src/main/java/com/eduverse/ApiErrors.java": ("100644", "fd4d646fc55eaeaae52f2ad92ddb2f9d9d73dd70"),
    "apps/api/src/main/java/com/eduverse/ApiSecurity.java": ("100644", "a45ae723a8694d3a2caeb991efee68e11a6b3197"),
    "apps/api/src/main/java/com/eduverse/ClassStaff.java": ("100644", "0a6684e9bd84d9291cc348b837b83dd0601a8b0f"),
    "apps/api/src/main/java/com/eduverse/Curriculum.java": ("100644", "be576469d08fc05a4c8cb3f98cd0fe2377f4c4b7"),
    "apps/api/src/main/java/com/eduverse/OwnTeacherDayTimetable.java": ("100644", "4abc5fb8aed59cc5e284e6c2f4b7f65bf74e270a"),
    "apps/api/src/main/java/com/eduverse/SchoolDirectory.java": ("100644", "2140f8fc27f0df083f1933dbb8fb47dd88a95f13"),
    "apps/api/src/main/java/com/eduverse/SchoolLessonPlans.java": ("100644", "2c932d02025d7e1fed1105e7bb786f628e4cd546"),
    "apps/api/src/main/java/com/eduverse/SchoolModules.java": ("100644", "c2d53daa076dc64b898d45429e76574a9c0d542c"),
    "apps/api/src/main/java/com/eduverse/SchoolTimetableSubstitutions.java": ("100644", "264d784c779470cbca6c726a6273c68ad33bb6b6"),
    "apps/api/src/main/java/com/eduverse/Timetable.java": ("100644", "f117afa0d8871fc2faf2b408479f76616c22803c"),
    "apps/api/src/main/resources/application.yml": ("100644", "a3dba7bcc8f86e36f831f7375bd79d4fed2a65c6"),
    "apps/api/src/main/resources/db/migration/V1__tenant_directory.sql": ("100644", "edecba0fb55de1b589bc84f4131db1528b4a2b88"),
    "apps/api/src/main/resources/db/migration/V19__class_timetable.sql": ("100644", "cb916580a5cb5ad2b5e14b373a64e6d220061613"),
    "apps/api/src/main/resources/db/migration/V73__private_teacher_substitutions.sql": ("100644", "d28b06208f4c80edc08cf2fd641f7e77c2234169"),
    "apps/api/src/main/resources/db/migration/V83__dated_lesson_plan_drafts.sql": ("100644", "87b9b81c7bcd7f050a380e7caff14af1eb398701"),
    "apps/api/src/test/java/com/eduverse/LessonPlansTest.java": ("100644", "3a727219f8c0d9b586314f5b58b239cb553a03fb"),
    "apps/api/src/test/java/com/eduverse/OwnTeacherDayTimetableTest.java": ("100644", "48f784cd755af029fcda4f995265f503d327478f"),
    "apps/web/app/auth/callback/route.ts": ("100644", "39679635eebaa975950b8817e25a69746dbe78d4"),
    "apps/web/app/auth/login/route.ts": ("100644", "0fd5a0856391bc2e5879884c5778681a2f5988dd"),
    "apps/web/app/auth/logout/route.ts": ("100644", "02add505528033df2e6b1bb839fe6923bd1b1f81"),
    "apps/web/app/workspace/[schoolId]/homework/frame.tsx": ("100644", "5d58bf204a21b94e333ce622e7ddb31cc822ec52"),
    "apps/web/app/workspace/[schoolId]/my-regular-timetable/day/[yearId]/[classId]/[termId]/page.tsx": ("100644", "af408f2de321157d329934209e6cff42179e836a"),
    "apps/web/app/workspace/[schoolId]/my-regular-timetable/lesson-plan/actions.ts": ("100644", "97b93f4d04e649addc61ec8613c9c6b9df174e72"),
    "apps/web/app/workspace/[schoolId]/my-regular-timetable/lesson-plan/page.tsx": ("100644", "fc1c86b98a8044409671d46ab30f30b35a92a2fe"),
    "apps/web/app/workspace/[schoolId]/my-regular-timetable/page.tsx": ("100644", "de9d3373f85767abe6bdb5c2bf1567f138b6be3f"),
    "apps/web/app/workspace/[schoolId]/my-report-cards/print-controls.tsx": ("100644", "9b4de6d45ca03ff3a8669642a9fe0bc4b0613c94"),
    "apps/web/app/workspace/[schoolId]/timetable/lesson-plan/editor.tsx": ("100644", "3a8aaf500bd0b1da0d5f0e0989378a54a3e4d22c"),
    "apps/web/app/workspace/[schoolId]/timetable/lesson-plan/text.tsx": ("100644", "357af5cdf17f533166e41a9ee14079cbc8cce7c6"),
    "apps/web/lib/academic-view.ts": ("100644", "55641ce7e988586de1c8026d4810b718d8332950"),
    "apps/web/lib/api.ts": ("100644", "26144479a6b280cbb779635e5cfb14ea9e57143e"),
    "apps/web/lib/assigned-class-api.ts": ("100644", "f39f33b821997de4ff190c35a3a9ef9094e07121"),
    "apps/web/lib/auth.ts": ("100644", "eeed5eb045cb71f337389d4121ec2e66c8804b9a"),
    "apps/web/lib/dated-lesson-plan-api.ts": ("100644", "84920f71345b9c606b6b8c458cc23b658aa68a56"),
    "apps/web/lib/dated-lesson-plan-contracts.ts": ("100644", "a07897f7b0cb325a7e69c1fa751524e3574c3c7d"),
    "apps/web/lib/dated-lesson-plan-ticket.ts": ("100644", "ade5fa6088a216715084779988518dcfc176ac4b"),
    "apps/web/lib/original-lesson-api.ts": ("100644", "f82f36a3bf29ea8dc721070a0ebf894b6727ec1f"),
    "apps/web/lib/original-lesson-ticket.ts": ("100644", "13286084efeaf8418d507a670aed3993d125af88"),
    "apps/web/lib/own-regular-timetable.ts": ("100644", "7bd43c94d1aa79536acddde633bb2ad4e854cdd3"),
    "apps/web/lib/own-teacher-day-api.ts": ("100644", "d5626d9dda102d01e5b7c3ecbf3df346d7626266"),
    "apps/web/lib/own-teacher-day-contracts.ts": ("100644", "12fb08fb40dbfc1b6e370bd3276e61e7d7e16ab9"),
    "apps/web/lib/signed-browser-launch.ts": ("100644", "0538c3c5e97d4a7d5547a825f833e6acd0bef29a"),
    "apps/web/lib/signed-browser-preflight.ts": ("100644", "720a786ebd2c00cf34826c0f1fcee8fab274e15a"),
    "apps/web/package-lock.json": ("100644", "51535a3376f4187ed718784512eb5eb2185b8383"),
    "apps/web/package.json": ("100644", "9eb017b3b13672246e1de00edd82debee86a65c5"),
    "apps/web/qa-lesson-plans-live/exact-occurrence.test.mjs": ("100644", "98f4df0dbbcc52479393f6a3fedd9ad540cc2378"),
    "compose.yaml": ("100644", "312a36ee55e36eca8a906f0f2109faca4f94a126"),
    "infra/keycloak/eduverse-realm.json": ("100644", "ae9a6e8392c6ffbcb7497e1cd5724ebf74f3de6c"),
    "infra/postgres/01-role.sh": ("100644", "7057d4cd9ae045bd2fc90935f2c947faa53406ff"),
    "infra/postgres/live-lesson-plans.sql": ("100644", "0fed9cdc4f25733307aeaaf890a20ddcc64e4ad8"),
    "scripts/lib/live-keycloak-fixtures.py": ("100644", "2686aec0beef4a56a87bfb94913ee068fcb75086"),
    "scripts/qa/candidate_validation.py": ("100644", "36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30"),
    "scripts/qa/run-signed-programs-browser.sh": ("100644", "e34a8e73e83cf7926a9aab3e7cc83fb48f41034c"),
    "scripts/qa/signed_programs_candidate.py": ("100644", "932714ebf09c235d253f2cb0d71f531be11ebe6d"),
    "scripts/test-live.sh": ("100755", "09ea12c5e9cde53bcc1bd54e8f893fb4eddfdcdf"),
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact original teacher paths")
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
    delta = changes(root, parent, head)
    need(set(delta) == {MANIFEST} and delta[MANIFEST][0] == "A", "not one-use manifest addition")
    value = manifest_value(git(root, "show", head + ":" + MANIFEST))
    need(value["base"] == parent, "wrong control parent")
    return value


def retained_inputs(root, reference):
    for path, (mode, pin) in LEGACY_PINS.items():
        row = git(root, "ls-tree", "-z", reference, "--", path)
        need(row == (mode + " blob " + pin + "\t" + path).encode("ascii") + b"\0",
             "retained signed test or fixture drift")



def candidate(root, value):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == value["candidate"], "wrong candidate commit")
    tree, parent = headers(root, value["candidate"])
    need(tree == value["tree"] and parent == value["base"], "wrong candidate tree or parent")
    # Exact reviewed six blobs; not a generic protected paths allowlist.
    need(changes(root, parent, value["candidate"]) == {p: ("A", b) for p, b in PINS.items()},
         "candidate does not contain the exact reviewed six additions")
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
            print("Verified exact six signed original teacher additions; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Signed original teacher candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
