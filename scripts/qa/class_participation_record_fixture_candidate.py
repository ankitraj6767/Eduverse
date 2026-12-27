"""One-use exact positive class participation fixture candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/class-participation-record-fixture-candidate.yml"
MANIFEST = ".github/qa/class-participation-record-fixture-candidate.json"
PINS = {
    "apps/web/e2e/fixture.mjs": ("7eaade5acc76fed48b26396d5aced2ea508ddc91", "d11fa0ce2575bfd91b16d30fd56e4287615f23a1"),
    "apps/web/e2e/class-participation-record-fixture.mjs": ("0000000000000000000000000000000000000000", "e17bc19002fa859bfad579c8fcccd215900b7dd8"),
    "apps/web/e2e/class-participation-record.spec.ts": ("0000000000000000000000000000000000000000", "da3d68cfed7fc885c9282e3b2273f5131e8b7281"),
}
RETAINED = {
    ".github/qa/campus-creation-observation-fixture-candidate.json": "d90c2daff145c24df50c6d0301515fb1aa29243e",
    ".github/qa/candidate-validation.json": "de67fac31d60b4f34157c5b1acf7a0c23852d257",
    ".github/qa/class-participation-fixture-candidate.json": "c6e8d23bc20bd701fd1b36dff0a950c492fc6c7b",
    ".github/workflows/campus-creation-observation-fixture-candidate.yml": "c0e054b816ac719650ddc1c8e80e1ad8dac1bca7",
    ".github/workflows/candidate-validation.yml": "258ee9cce26bcefac84c99204b95e3a1ebec1e5b",
    ".github/workflows/class-participation-fixture-candidate.yml": "32aff8e5a4735c2fdcbb3f3b9bfe3d38701741aa",
    "apps/api/src/main/java/com/eduverse/ClassActivityParticipation.java": "00d77347cb7ad15d087ed1827fd473c4a78b7023",
    "apps/api/src/main/java/com/eduverse/SchoolCampuses.java": "4627c15197e3b3bd4777c3fe9c2ca85d1e020c75",
    "apps/api/src/main/resources/db/migration/V125__private_class_activity_participation.sql": "133b18ab83dd97daa7087ac237f260c3b1895c61",
    "apps/api/src/test/java/com/eduverse/CampusCatalogueCreationObservationTest.java": "4705bb3d2caf0da6357e17f4b5a6266e97a0d426",
    "apps/api/src/test/java/com/eduverse/ClassActivityParticipationPostgresTest.java": "8a01f63d5afb0e310a603b7a037eeb05449006c2",
    "apps/web/app/workspace/[schoolId]/campuses/access.ts": "d0fdafdff77b0033dd5e804b9e13a948876115ea",
    "apps/web/app/workspace/[schoolId]/campuses/actions.ts": "7f396e7c38cedd7ea7ace264ab9713d74cf76342",
    "apps/web/app/workspace/[schoolId]/campuses/campus-controls.tsx": "7b86fbd1c0c57494fc443f6faa0052a1647ba033",
    "apps/web/app/workspace/[schoolId]/campuses/page.tsx": "ebcd200025fc6d500605c9234a5172f164e59852",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/page.tsx": "d0210b2be6eb83e23c0179aac93625e4ccc16fc4",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/participation/page.tsx": "aa51e4835763aaf53d8dbeb44566cbc45091b78d",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/participation/record-actions.ts": "05e295fbf8907d055e95bc15da62f7fd577350df",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/participation/record-controls.tsx": "be375314e4b9af7a6460602f4af83f7a87c07504",
    "apps/web/e2e/campus-creation-observation-fixture.mjs": "e9a1ae6606917239488b26e9cf9a01130e4e88cc",
    "apps/web/e2e/campus-creation-observation.spec.ts": "0f012aea145682d29f378fbc4436e5f5907a217d",
    "apps/web/e2e/campus-directory-fixture.mjs": "4198b8d52047735ad0a6998fbd89f32fb2f65746",
    "apps/web/e2e/campus-directory.spec.ts": "f507b9187d2d3023fe5fb31f8bfc521455edfd57",
    "apps/web/e2e/class-activity-fixture.mjs": "553fb68b526d3246b5b188f0fe36a7b4f32a3ad9",
    "apps/web/e2e/class-activity.spec.ts": "69e34fe47b274c9aae04c0172c96afa937a0cf96",
    "apps/web/e2e/class-participation-fixture.mjs": "d50a85895d111e7df3d448e0cae8362542e8f630",
    "apps/web/e2e/class-participation.spec.ts": "c86d9fc72f19335f45552f7f77b743ce707b4526",
    "apps/web/lib/api.ts": "26144479a6b280cbb779635e5cfb14ea9e57143e",
    "apps/web/lib/assigned-class-api.ts": "f39f33b821997de4ff190c35a3a9ef9094e07121",
    "apps/web/lib/auth.ts": "eeed5eb045cb71f337389d4121ec2e66c8804b9a",
    "apps/web/lib/campus-directory-api.ts": "65409a0ee3a9fab73c8e2c6acea316950278e92a",
    "apps/web/lib/campus-directory-contracts.ts": "ae4c1c9aef1e397985da0ca67223c4fbb8edd039",
    "apps/web/lib/campus-directory-review.ts": "4ce72b1be966da76a4ff84ff3c0a2f9448ff8e76",
    "apps/web/lib/class-activity-contracts.ts": "14062771e3764dd61adb0f2d74a45762622b8f15",
    "apps/web/lib/class-activity-history-api.ts": "8e2073984909fa2454ea724129da8406861dfbc1",
    "apps/web/lib/class-participation-api.ts": "4e51a460c030d0deb4f69884533676a3b30e814c",
    "apps/web/lib/class-participation-contracts.ts": "eb3fff9d1c47f3d66c680db00fde3f1eeacf2992",
    "apps/web/lib/class-participation-ticket.ts": "cd897d38feb6e9a58fe96332147e95e9363b654b",
    "apps/web/next.config.ts": "86dbc45bfa1c3c73687163ee5687303880ddd437",
    "apps/web/package-lock.json": "51535a3376f4187ed718784512eb5eb2185b8383",
    "apps/web/package.json": "9eb017b3b13672246e1de00edd82debee86a65c5",
    "apps/web/playwright.config.ts": "c37df3b7421a1265802e8152a4365217ca93ff1d",
    "apps/web/playwright.guardian-transport-delivery.config.ts": "727b6bbac0865ecc7a625c97006663b06442a328",
    "apps/web/test/campus-creation-observation.test.ts": "822860ba354135642fb24bc590e4ec5fae2a6a12",
    "apps/web/test/class-participation.test.ts": "c95cec9c9c489333d011f2594c2786c52cedee71",
    "contracts/openapi/campus-directory.yaml": "418e528c636ac7c4fb796db9733927a66d30fb10",
    "contracts/openapi/class-activity-participation.yaml": "d6e28ff8ebf4bcac07ea639effdc9db36f3efea6",
    "scripts/qa/campus_creation_observation_fixture_candidate.py": "a339af4ceb62665d11b46ec749c8736abe0fe006",
    "scripts/qa/candidate_validation.py": "36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30",
    "scripts/qa/class_participation_fixture_candidate.py": "779182cc7f817dd51677800cab7ea4bdf1968a7b",
    "scripts/qa/test_campus_creation_observation_fixture_candidate.py": "05a9ae5a250dcef4d742f5f22d4fb397a8d59f00",
    "scripts/qa/test_candidate_validation.py": "355179661bef556c6dee57cf521d11d1b6cb1237",
    "scripts/qa/test_class_participation_fixture_candidate.py": "c41a36f084eee78e322f6f2765190a8b488e50e5",
}
ACTUAL = "821dceb700c8ec021ba7db4a6bee6b3531b89200"
ACTUAL_TREE = "4dd9a74ba7545548b0cbfcb82d1eeef3c654db98"
CONTROL_PATHS = {".github/workflows/class-participation-record-fixture-candidate.yml", "scripts/qa/class_participation_record_fixture_candidate.py", "scripts/qa/test_class_participation_record_fixture_candidate.py"}
DRAFT_ONLY = False  # Exact reviewed control; qualification requires the bound one-use manifest.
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact positive class participation fixture paths")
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


# The only protected browser fixture and its ordinary recovery spec. Prove
# the exact forward AND inverse bytes, independently of caller-selected SHA.
LITERAL = {
    "apps/web/e2e/fixture.mjs": (
        ("import { createClassActivityFixture } from './class-activity-fixture.mjs';\nconst classActivityFixture = createClassActivityFixture();".encode("utf-8"), "import { createClassActivityFixture } from './class-activity-fixture.mjs';\nimport { createClassParticipationRecordFixture } from './class-participation-record-fixture.mjs';\nconst classActivityFixture = createClassActivityFixture();".encode("utf-8")),
        ("const classParticipationFixture = createClassParticipationFixture();\nconst classAgendaFixture = createClassAgendaFixture();".encode("utf-8"), "const classParticipationFixture = createClassParticipationFixture();\nconst classParticipationRecordFixture = createClassParticipationRecordFixture();\nconst classAgendaFixture = createClassAgendaFixture();".encode("utf-8")),
        ("  if (path.pathname === '/health/class-participation') return classParticipationFixture.health(request,read,json);\n  if (path.pathname === '/health/class-agenda') return classAgendaFixture.health(request,read,json);".encode("utf-8"), "  if (path.pathname === '/health/class-participation') return classParticipationFixture.health(request,read,json);\n  if (path.pathname === '/health/class-participation-record') return classParticipationRecordFixture.health(request,read,json);\n  if (path.pathname === '/health/class-agenda') return classAgendaFixture.health(request,read,json);".encode("utf-8")),
        ("    ...classParticipationFixture.memberSchools,\n    ...classAgendaFixture.memberSchools,".encode("utf-8"), "    ...classParticipationFixture.memberSchools,\n    ...classParticipationRecordFixture.memberSchools,\n    ...classAgendaFixture.memberSchools,".encode("utf-8")),
        ("  if (await classParticipationFixture.handle({path,request,json,accessToken})) return;\n  if (await classAgendaFixture.handle({path,request,json,accessToken})) return;".encode("utf-8"), "  if (await classParticipationFixture.handle({path,request,json,accessToken})) return;\n  if (await classParticipationRecordFixture.handle({path,request,read,json,accessToken})) return;\n  if (await classAgendaFixture.handle({path,request,json,accessToken})) return;".encode("utf-8")),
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
    installed_control(root, parent)
    # Exact before and after blobs for all three changed paths. This is not
    # a generic protected fixture allowlist; any drift needs another review.
    need(changes(root, parent, value["candidate"]) == {p: ("A" if b[0] == "0" * 40 else "M", *b) for p, b in PINS.items()},
         "candidate does not contain the exact reviewed three changes")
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
            print("Verified exact three reviewed positive class participation changes; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Positive class participation fixture candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
