"""One-use exact homework and role fixture candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/homework-role-fixture-candidate.yml"
MANIFEST = ".github/qa/homework-role-fixture-candidate.json"
PINS = {
    "apps/web/app/workspace/[schoolId]/homework/actions.ts": ("M", "1925931ca5456eba9970279579aa4d5bb41b7ee8", "483bbb0414a593726bcfb2cf9c9d197d0204ed72"),
    "apps/web/app/workspace/[schoolId]/homework/saved-draft/page.tsx": ("M", "0eb1e29a129339c781aaf224afb2843c63a03018", "337c94aac34c1edd09f01f21513008ac50e73f3b"),
    "apps/web/app/workspace/[schoolId]/roles/actions.ts": ("M", "23d2be9eb6473365063fce0ee9eca938ba449aad", "e5e3827daafaf9baff887883dc0f16552be3f39a"),
    "apps/web/app/workspace/[schoolId]/roles/page.tsx": ("M", "43e489b654190114fcd8cab2f623566d5138dca1", "89f515aabbcec4aa1cbdd655628fd3152c9a68bf"),
    "apps/web/e2e/fixture.mjs": ("M", "0c7ee3048e0a53a3925dde725d717e5e057e2e7a", "9a6a5a3533d5c1db491083fc42b9c59d9e0a6cfe"),
    "apps/web/lib/exact-school-role-api.ts": ("A", "0" * 40, "cc9a2ec3a7c86319196db5c656e48b89b069a3dc"),
    "apps/web/lib/homework-api.ts": ("M", "75c5e42242695cf1ee667d445d8145a76a4d4dd9", "bc012acdc6f9f45aeeade602f81c50358ee78c08"),
    "apps/web/lib/homework-contracts.ts": ("M", "9f21ab63cb226803995992dacf9bd81c5bd0fff9", "7813124620f3ce81c6f7d067eaed856feeab8596"),
    "apps/web/lib/homework-item-wire.ts": ("A", "0" * 40, "2778dc1c724370c5b1fc6101f4cf3cf314c35247"),
    "apps/web/lib/homework-saved-draft.ts": ("M", "ca87face19cdf469cca6538ce3ef3db3763213f7", "099a48d0c36e0af2a649dad2c47446aa89b7da51"),
    "apps/web/test/homework-draft-recovery.test.ts": ("M", "313669b55b112735e272bd4164de0066009dd714", "e0ca4d84a52d50eff3b96e7cf1dcc660427b4847"),
    "apps/web/test/role-assignment-receipt.test.ts": ("M", "083aa98b62d1607b8b8c82c3841d3b7f70f1f318", "0a3bf103632f31d173d80939fcba402a5ec6b8a0"),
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact homework and role fixture paths")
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
    need(len(fields) % 2 == 0 and 1 <= len(fields) // 2 <= 12, "unexpected change count")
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
REPLACEMENTS = (
    (b"  const homeworkRoute = path.pathname.match(/^\\/api\\/v1\\/schools\\/([0-9a-f-]+)\\/academic-years\\/([0-9a-f-]+)\\/classes\\/([0-9a-f-]+)\\/(homework-options|homework)(?:\\/([0-9a-f-]+)\\/publication)?$/);\n", b"  const homeworkRoute = path.pathname.match(/^\\/api\\/v1\\/schools\\/([0-9a-f-]+)\\/academic-years\\/([0-9a-f-]+)\\/classes\\/([0-9a-f-]+)\\/(homework-options|homework)(?:\\/([0-9a-f-]+)(\\/publication)?)?$/);\n"),
    (b"    const [, tenant, yearId, classId, route, id] = homeworkRoute;\n", b"    const [, tenant, yearId, classId, route, id, publication] = homeworkRoute;\n"),
    (b"    if (route !== 'homework') return json(404, {});\n", b"    if (route !== 'homework') return json(404, {});\n    if (request.method === 'GET' && id && !publication) {\n      if (request.url.includes('?')) return json(400, {});\n      const item = homeworkRecords.find((row) => matchClass(row) && row.id === id && (canManage || row.published));\n      return item ? json(200, publicRecord(item), { 'Cache-Control': 'no-store' }) : json(404, {});\n    }\n"),
    (b"    if (request.method === 'PUT' && id) {\n      const item = homeworkRecords.find((row) => matchClass(row) && row.id === id);\n", b"    if (request.method === 'PUT' && id && publication) {\n      if (request.url.includes('?')) return json(400, {});\n      const item = homeworkRecords.find((row) => matchClass(row) && row.id === id);\n"),
    (b"      item.published = published;\n      item.revision++;\n      return json(200, publicRecord(item));\n", b"      item.published = published;\n      item.revision++;\n      return json(200, publicRecord(item), { 'Cache-Control': 'no-store' });\n"),
    (b"    const [, tenant, roleId] = rolePath;\n    if (tenant !== school && tenant !== limited) return json(403, {});\n", b"    const [, tenant, roleId] = rolePath;\n    if (tenant !== school && tenant !== limited) return json(403, {});\n    if (request.method === 'GET' && roleId) {\n      if (request.url.includes('?')) return json(400, {});\n      const role = tenant === school ? roleRecords.get(roleId) : undefined;\n      return role ? json(200, role, { 'Cache-Control': 'no-store' }) : json(404, {});\n    }\n"),
)


def fixture_expected(before):
    need(0 < len(before) <= 512 * 1024, "unexpected base fixture size")
    result = before
    for old, new in REPLACEMENTS:
        need(result.count(old) == 1, "fixture replacement is not unique")
        result = result.replace(old, new)
    inverse = result
    for old, new in reversed(REPLACEMENTS):
        need(inverse.count(new) == 1, "fixture inverse is not unique")
        inverse = inverse.replace(new, old)
    need(inverse == before, "fixture inverse changed prior bytes")
    return result


def verify_fixture(root, base, head):
    before = git(root, "show", base + ":" + FIXTURE)
    after = git(root, "show", head + ":" + FIXTURE)
    need(after == fixture_expected(before), "fixture changed beyond six exact homework and role replacements")


def candidate(root, value):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == value["candidate"], "wrong candidate commit")
    tree, parent = headers(root, value["candidate"])
    need(tree == value["tree"] and parent == value["base"], "wrong candidate tree or parent")
    # Exact before and after blobs/modes for all twelve paths. This is not
    # a generic protected fixture allowlist; any drift needs another review.
    need(changes(root, parent, value["candidate"]) == PINS,
         "candidate does not contain the exact reviewed twelve changes")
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
            print("Verified exact twelve reviewed homework and role changes; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Homework and role fixture candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
