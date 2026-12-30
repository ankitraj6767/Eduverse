"""Inert reviewed admission form direct-main fixture candidate verifier. No candidate code execution."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
import json

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/reviewed-admission-form-fixture-candidate.yml"
ACTUAL = "19db54b43b898b24e1b58d365986ec7676617ca0"
ACTUAL_TREE = "5494bf8444042efceb4aa581f00dfe67221f0373"
MANIFEST = ".github/qa/reviewed-admission-form-fixture-candidate.json"
DRAFT_ONLY = False  # Narrow synthetic candidate control; independent qualification required.
CONTROL_PATHS = set([".github/workflows/reviewed-admission-form-fixture-candidate.yml","scripts/qa/reviewed_admission_form_fixture_candidate.py","scripts/qa/test_reviewed_admission_form_fixture_candidate.py"])
FIXTURE = "apps/web/e2e/fixture.mjs"
PINS = ("94a53a41c3f86f4874c8fc3f440b1a36d2cb9a5f", "ee77c0d569af5074b87ba331a09ea514e681151d")
ADDED = {
    "apps/web/e2e/reviewed-admission-form-draft-fixture.mjs": "ecd6b2068560dde589e86b9e85574ad132a8eee2",
    "apps/web/e2e/reviewed-admission-form-draft.spec.ts": "906a4f7a040b639827e1637ebd442e38fb87eb46"
}
RETAINED = {
    "apps/web/app/workspace/[schoolId]/admissions/forms/page.tsx": "c17b2853bdc7fd03d2f49d17d2b7af34f9c5acdb",
    "apps/web/app/workspace/[schoolId]/admissions/forms/reviewed/actions.ts": "6d8aec6e9dbbda0ce3eb7ce46656336468628da3",
    "apps/web/app/workspace/[schoolId]/admissions/forms/reviewed/editor.tsx": "e012472b754c2127b77f9c953a055bc8ceb4fc1a",
    "apps/web/app/workspace/[schoolId]/admissions/forms/reviewed/page.tsx": "ff75930e4c20455229113d0eda45fbc2c4ea86a2",
    "apps/web/lib/reviewed-admission-form-draft-contracts.ts": "e26b6b9ceb7773bc298d88aa61e7894550bcf810",
    "apps/web/lib/reviewed-admission-form-draft.ts": "0396c859e2d9336f3253e6149d1f140ebaaabf82",
    "apps/web/test/reviewed-admission-form-draft.test.ts": "00930dd213df49c395a4d6c6648dfc281b8e60d5",
    "apps/api/src/main/java/com/eduverse/PublicAdmissionForms.java": "5619972792a26feab78cc1dae8e8718fda1f7b36",
    "apps/api/src/main/java/com/eduverse/ReviewedAdmissionForms.java": "daa66044c147aeadf0c7245ffb39fb1da89eb426",
    "contracts/openapi/reviewed-admission-form-drafts.yaml": "997022e73964b8c94e20e2aabdd36756533f3676",
    "contracts/openapi/school-directory.yaml": "0a6cde98657b54afbce1603466873ae25ceeaee0",
    "apps/web/package.json": "9eb017b3b13672246e1de00edd82debee86a65c5",
    "apps/web/package-lock.json": "51535a3376f4187ed718784512eb5eb2185b8383",
    "apps/web/playwright.config.ts": "c37df3b7421a1265802e8152a4365217ca93ff1d",
    "apps/web/playwright.guardian-transport-delivery.config.ts": "727b6bbac0865ecc7a625c97006663b06442a328",
    ".github/workflows/clients.yml": "e89ff7db57c0c2859a7890dbcf52d846edd80c0b",
    ".github/workflows/api.yml": "4d00f9b7e6099d32706d1c1a2be09a7635fa97b1",
    ".github/workflows/live-acceptance.yml": "39596a1a3667d84422a2c791b61813bf87f95ba8",
    "scripts/qa/candidate_validation.py": "36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30",
    "apps/web/e2e/institution-profile-observation-fixture.mjs": "7043d622f16b5198987a7e2d296915516348a3f5",
    "apps/web/e2e/three-school-workspaces-fixture.mjs": "5ee65bf1fc89b4581c9a714abea251f5c61f83e6"
}
LITERAL = {FIXTURE: tuple((a.encode("utf-8"), b.encode("utf-8")) for a,b in [["import { createInstitutionProfileObservationFixture } from './institution-profile-observation-fixture.mjs';\n\n","import { createInstitutionProfileObservationFixture } from './institution-profile-observation-fixture.mjs';\nimport { createReviewedAdmissionFormDraftFixture } from './reviewed-admission-form-draft-fixture.mjs';\n\n"],["const institutionProfileObservation = createInstitutionProfileObservationFixture();\nconst guardianSchoolSwitch = guardianSchoolSwitchFixture();","const institutionProfileObservation = createInstitutionProfileObservationFixture();\nconst reviewedAdmissionFormDraftFixture = createReviewedAdmissionFormDraftFixture();\nconst guardianSchoolSwitch = guardianSchoolSwitchFixture();"],["  if (await institutionProfileObservation.route({path,request,response,read,json})) return;\n  if (profileWorkspaces.handle(path,request,json)) return;","  if (await institutionProfileObservation.route({path,request,response,read,json})) return;\n  if (await reviewedAdmissionFormDraftFixture.route({path,request,response,read,json,accessToken})) return;\n  if (profileWorkspaces.handle(path,request,json)) return;"]])}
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



def header(root, commit):
    need(sha(commit), "invalid commit")
    raw = git(root, "cat-file", "commit", commit).split(b"\n\n", 1)[0].splitlines()
    trees = [line[5:].decode("ascii") for line in raw if line.startswith(b"tree ")]
    parents = [line[7:].decode("ascii") for line in raw if line.startswith(b"parent ")]
    need(len(trees) == 1 and 1 <= len(parents) <= 2 and all(sha(p) for p in trees + parents), "invalid lineage")
    for parent in parents:
        need(git(root, "cat-file", "-t", parent).strip() == b"commit", "missing parent")
    return trees[0], parents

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



def manifest_value(raw):
    value = parse(raw, 8192)
    need(type(value) is dict and value.keys() == {"version", "base", "candidate", "tree", "paths"}, "unexpected manifest fields")
    need(type(value["version"]) is int and value["version"] == 1, "invalid manifest version")
    need(all(sha(value[key]) for key in ("base", "candidate", "tree")) and value["base"] != value["candidate"], "invalid identity")
    need(type(value["paths"]) is list and value["paths"] == sorted({FIXTURE, *ADDED}), "not exact reviewed admission form fixture paths")
    return value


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
    _, parents = header(root, commit)
    need(len(parents) == 1, "not one-parent control")
    actual = parents[0]
    need(actual == ACTUAL and oid(root, actual + "^{tree}") == ACTUAL_TREE, "wrong frozen actual")
    delta = changes(root, actual, commit)
    need(set(delta) == CONTROL_PATHS and all(v[0] == "A" for v in delta.values()), "wrong installed A3 control")
    retained(root, actual)
    retained(root, commit)


def control(root, head):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == head, "wrong control commit")
    _, parents = header(root, head)
    need(len(parents) == 1, "not one-parent manifest")
    parent = parents[0]
    installed_control(root, parent)
    delta = changes(root, parent, head)
    need(set(delta) == {MANIFEST} and delta[MANIFEST][0] == "A", "not one-use manifest addition")
    need(not git(root, "ls-tree", "-z", parent, "--", MANIFEST), "manifest already exists")
    retained(root, head)
    value = manifest_value(git(root, "show", head + ":" + MANIFEST))
    need(value["base"] == parent, "wrong control parent")
    return value


def candidate(root, value):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == value["candidate"], "wrong candidate commit")
    tree, parents = header(root, value["candidate"])
    need(tree == value["tree"] and parents == [value["base"]], "wrong candidate tree or parent")
    installed_control(root, parents[0])
    delta = {FIXTURE: ("M", *PINS), **{path: ("A", "0" * 40, pin) for path, pin in ADDED.items()}}
    for path in ADDED:
        need(not git(root, "ls-tree", "-z", parents[0], "--", path), "added path already present")
    need(changes(root, parents[0], value["candidate"]) == delta, "not exact reviewed M1+A2 fixture amendment")
    retained(root, value["candidate"])
    verify_literals(root, parents[0], value["candidate"])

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
            print("Verified exact reviewed admission form fixture modifications and wiring; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, KeyError, TypeError, AttributeError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Reviewed admission form fixture candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
