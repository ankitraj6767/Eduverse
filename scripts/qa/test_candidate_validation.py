"""Synthetic local Git tests; never contact GitHub or mutate a real ref."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from candidate_validation import (
    CandidateError, MANIFEST, ORIGIN, REPO, check_candidate, check_control,
    check_event, check_push_payload, parse_manifest,
)

API = "apps/api/src/main/java/com/eduverse/Example.java"
MIGRATION = "apps/api/src/main/resources/db/migration/V1__synthetic.sql"
DART = "apps/mobile/lib/example.dart"
TEST = "apps/mobile/test/example_test.dart"
WEB_PAGE = "apps/web/app/workspace/[schoolId]/transport-routes/[routeId]/supervisors/issue/page.tsx"
WEB_ACTION = "apps/web/app/workspace/[schoolId]/transport-routes/[routeId]/supervisors/issue/actions.ts"
WEB_LIB = "apps/web/lib/example-review.ts"
WEB_UNIT = "apps/web/test/example-review.test.ts"
WEB_E2E = "apps/web/e2e/example-review.spec.ts"


def run(root, *args):
    return subprocess.run(["git", "-C", str(root), *args], check=True,
                          capture_output=True).stdout.decode().strip()


def write(root, name, contents):
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(contents, encoding="utf-8")


def prepare(root):
    run(root, "config", "user.name", "Synthetic test")
    run(root, "config", "user.email", "synthetic@example.invalid")
    run(root, "config", "commit.gpgsign", "false")
    run(root, "config", "core.filemode", "true")


def commit(root, message):
    run(root, "add", "--all")
    run(root, "commit", "-m", message)
    return run(root, "rev-parse", "HEAD")


class ManifestTest(unittest.TestCase):
    def setUp(self):
        self.manifest = {
            "version": 1, "lane": "api", "base": "a"*40, "candidate": "b"*40,
            "tree": "c"*40, "paths": [API],
        }

    def test_exact_manifest_and_flutter(self):
        self.assertEqual(parse_manifest(json.dumps(self.manifest).encode()), self.manifest)
        flutter = {**self.manifest, "lane": "flutter", "paths": [DART, TEST]}
        self.assertEqual(parse_manifest(json.dumps(flutter).encode()), flutter)

    def test_exact_web_manifest_and_protected_scope(self):
        paths = sorted([WEB_PAGE, WEB_ACTION, WEB_LIB, WEB_UNIT, WEB_E2E, "docs/NEXT_MILESTONE.md"])
        web = {**self.manifest, "lane": "web", "paths": paths}
        self.assertEqual(parse_manifest(json.dumps(web).encode()), web)
        for path in (
            API, DART, "contracts/openapi/example.yaml",
            ".github/workflows/clients.yml", ".github/qa/candidate-validation.json",
            "apps/web/package.json", "apps/web/package-lock.json", "apps/web/tsconfig.json",
            "apps/web/next.config.ts", "apps/web/playwright.config.ts", "apps/web/.env.local",
            "apps/web/scripts/example.ts", "apps/web/lib/example.config.ts",
            "apps/web/lib/config.ts", "apps/web/lib/runner.ts", "apps/web/lib/build.ts",
            "apps/web/e2e/fixture.mjs", "apps/web/e2e/runner.ts",
            "apps/web/qa-guardian-transport-delivery/race.spec.ts", "apps/web/e2e-live/live.spec.ts",
            "apps/web/test/nested/not-collected.test.ts", "apps/web/test/not-collected.test.tsx",
            "apps/web/app/workspace/[...slug]/page.tsx", "apps/web/app/workspace/[[id]]/page.tsx",
            "apps/web/app/workspace/[id/../../page.tsx", "apps/web/app/workspace/../page.tsx",
            "apps/web/app/workspace/(group)/page.tsx", "apps/web/app/layout.module.css",
        ):
            with self.subTest(path=path), self.assertRaises(CandidateError):
                parse_manifest(json.dumps({**web, "paths": sorted([WEB_LIB, path])}).encode())

    def test_reject_malformed_or_unapproved_manifest(self):
        for change in (
            {"version": True}, {"lane": "unknown"}, {"lane": "web"}, {"base": "main"},
            {"candidate": "a"*40}, {"tree": "x"*40}, {"paths": []},
            {"paths": [API, API]}, {"paths": [API, ".github/workflows/api.yml"]},
            {"paths": ["apps/api/pom.xml"]}, {"paths": ["docs/NEXT_MILESTONE.md"]},
            {"paths": ["apps/api/src/main/java/com/eduverse/../../Other.java"]},
            {"lane": "flutter", "paths": ["apps/mobile/pubspec.lock"]},
            {"lane": "flutter", "paths": [API]}, {"paths": [API, DART]},
            {"lane": "flutter", "paths": [TEST, DART]}, {"secret": "synthetic"},
        ):
            with self.subTest(change=change), self.assertRaises(CandidateError):
                parse_manifest(json.dumps({**self.manifest, **change}).encode())
        for raw in (b"", b" " * 16385, b'{"version":1,"version":1}', b'{"version":NaN}'):
            with self.subTest(raw=raw[:40]), self.assertRaises((CandidateError, ValueError)):
                parse_manifest(raw)

    def test_context_is_exact_canonical_candidate_workflow(self):
        expected = {
            "GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted",
            "GITHUB_EVENT_NAME": "push", "GITHUB_REPOSITORY": REPO,
            "GITHUB_REF": "refs/heads/main",
            "GITHUB_WORKFLOW_REF": REPO + "/.github/workflows/candidate-validation.yml@refs/heads/main",
            "GITHUB_SHA": "a"*40, "GITHUB_WORKFLOW_SHA": "a"*40,
        }
        self.assertEqual(check_event(expected), "a"*40)
        for change in ({"GITHUB_EVENT_NAME": "pull_request"},
                       {"GITHUB_REPOSITORY": "other/Eduverse"},
                       {"GITHUB_REF": "refs/heads/other"},
                       {"RUNNER_ENVIRONMENT": "self-hosted"},
                       {"GITHUB_WORKFLOW_SHA": "b"*40},
                       {"GITHUB_WORKFLOW_REF": REPO + "/.github/workflows/api.yml@refs/heads/main"}):
            with self.subTest(change=change), self.assertRaises(CandidateError):
                check_event({**expected, **change})


    def test_push_payload_contains_only_manifest_fast_forward(self):
        base, head = "a"*40, "b"*40
        value = {"before": base, "after": head, "ref": "refs/heads/main",
                 "forced": False, "created": False, "deleted": False,
                 "repository": {"full_name": REPO}}
        check_push_payload(json.dumps(value).encode(), base, head)
        for change in ({"before": "c"*40}, {"after": "c"*40},
                       {"ref": "refs/heads/other"}, {"forced": True},
                       {"created": True}, {"deleted": True},
                       {"repository": {"full_name": "other/Eduverse"}}):
            with self.subTest(change=change), self.assertRaises(CandidateError):
                check_push_payload(json.dumps({**value, **change}).encode(), base, head)


class LocalGitCandidateTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.control = Path(self.tmp.name) / "control"
        self.control.mkdir()
        run(self.control, "init", "--quiet")
        prepare(self.control)
        write(self.control, API, "class Example {}\n")
        write(self.control, MIGRATION, "select 1;\n")
        write(self.control, DART, "void main() {}\n")
        self.base = commit(self.control, "synthetic base")
        self.candidate = Path(self.tmp.name) / "candidate"
        run(self.control, "clone", "--quiet", "--no-hardlinks", str(self.control), str(self.candidate))
        prepare(self.candidate)
        run(self.candidate, "checkout", "--quiet", "--detach", self.base)
        run(self.candidate, "remote", "set-url", "origin", ORIGIN)
        run(self.control, "remote", "add", "origin", ORIGIN)

    def manifest(self, paths, lane="api"):
        return {"version": 1, "lane": lane, "base": self.base,
                "candidate": run(self.candidate, "rev-parse", "HEAD"),
                "tree": run(self.candidate, "rev-parse", "HEAD^{tree}"),
                "paths": paths}

    def control_commit(self, value, extra=False):
        write(self.control, MANIFEST, json.dumps(value))
        if extra:
            write(self.control, "other.txt", "unreviewed")
        return commit(self.control, "synthetic manifest-only request")

    def test_exact_sibling_checks_out(self):
        write(self.candidate, API, "class Example { int synthetic; }\n")
        commit(self.candidate, "synthetic candidate")
        expected = self.manifest([API])
        actual = check_control(self.control, self.control_commit(expected))
        self.assertEqual(actual, expected)
        check_candidate(self.candidate, actual)
        for alteration in ({"tree": "a"*40}, {"candidate": "a"*40},
                           {"base": "a"*40}, {"paths": [MIGRATION]}):
            with self.subTest(alteration=alteration), self.assertRaises(CandidateError):
                check_candidate(self.candidate, {**actual, **alteration})
        run(self.candidate, "switch", "-c", "synthetic-boundary-test")
        with self.assertRaises(CandidateError):
            check_candidate(self.candidate, actual)

    def test_flutter_candidate_and_credential_or_dirty_refusal(self):
        write(self.candidate, DART, "void main() { }\n")
        commit(self.candidate, "synthetic mobile candidate")
        expected = self.manifest([DART], "flutter")
        check_candidate(self.candidate, check_control(self.control, self.control_commit(expected)))
        run(self.candidate, "config", "http.https://github.com/.extraheader", "synthetic-only")
        with self.assertRaises(CandidateError):
            check_candidate(self.candidate, expected)
        run(self.candidate, "config", "--unset", "http.https://github.com/.extraheader")
        write(self.candidate, DART, "dirty")
        with self.assertRaises(CandidateError):
            check_candidate(self.candidate, expected)

    def test_exact_web_sibling_checks_out_and_protected_changes_refuse(self):
        for name in (WEB_PAGE, WEB_ACTION, WEB_LIB, WEB_UNIT, WEB_E2E):
            write(self.candidate, name, "export {};\n")
        commit(self.candidate, "synthetic reviewed web candidate")
        paths = sorted([WEB_PAGE, WEB_ACTION, WEB_LIB, WEB_UNIT, WEB_E2E])
        expected = self.manifest(paths, "web")
        actual = check_control(self.control, self.control_commit(expected))
        check_candidate(self.candidate, actual)
        with self.assertRaises(CandidateError):
            check_candidate(self.candidate, {**actual, "lane": "api"})
        (self.candidate / WEB_PAGE).chmod(0o755)
        commit(self.candidate, "synthetic executable web change")
        # The executable change must not be accepted even against its own
        # immediate parent; the original full candidate path check is unchanged.
        with self.assertRaises(CandidateError):
            check_candidate(self.candidate, {**self.manifest([WEB_PAGE], "web"),
                            "base": run(self.candidate, "rev-parse", "HEAD^")})
        run(self.candidate, "checkout", "--quiet", "--detach", self.base)
        write(self.candidate, WEB_LIB, "export {};\n")
        write(self.candidate, "apps/web/playwright.config.ts", "export {};\n")
        commit(self.candidate, "synthetic protected runner change")
        with self.assertRaises(CandidateError):
            check_candidate(self.candidate, self.manifest(sorted([WEB_LIB, "apps/web/playwright.config.ts"]), "web"))

    def test_manifest_push_with_unapproved_change_is_refused(self):
        write(self.candidate, API, "class Example { int synthetic; }\n")
        commit(self.candidate, "synthetic candidate")
        with self.assertRaises(CandidateError):
            check_control(self.control, self.control_commit(self.manifest([API]), extra=True))

    def test_candidate_with_protected_change_or_existing_migration_is_refused(self):
        write(self.candidate, API, "class Example { int synthetic; }\n")
        write(self.candidate, "apps/api/pom.xml", "<synthetic/>")
        commit(self.candidate, "synthetic protected build change")
        with self.assertRaises(CandidateError):
            check_candidate(self.candidate, self.manifest([API]))
        run(self.candidate, "checkout", "--quiet", "--detach", self.base)
        write(self.candidate, MIGRATION, "select 2;\n")
        commit(self.candidate, "synthetic historical migration change")
        with self.assertRaises(CandidateError):
            check_candidate(self.candidate, self.manifest([MIGRATION]))

    def test_new_migration_allowed_but_executable_and_symlink_refused(self):
        new = "apps/api/src/main/resources/db/migration/V2__new_synthetic.sql"
        write(self.candidate, new, "select 2;\n")
        commit(self.candidate, "synthetic new migration")
        check_candidate(self.candidate, self.manifest([new]))
        run(self.candidate, "checkout", "--quiet", "--detach", self.base)
        (self.candidate / API).chmod(0o755)
        commit(self.candidate, "synthetic executable change")
        with self.assertRaises(CandidateError):
            check_candidate(self.candidate, self.manifest([API]))
        run(self.candidate, "checkout", "--quiet", "--detach", self.base)
        (self.candidate / API).unlink()
        (self.candidate / API).symlink_to("synthetic-target")
        commit(self.candidate, "synthetic link change")
        with self.assertRaises(CandidateError):
            check_candidate(self.candidate, self.manifest([API]))


if __name__ == "__main__":
    unittest.main()
