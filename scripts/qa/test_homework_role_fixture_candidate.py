"""Synthetic local Git-only tests for exact homework and role fixture guard; no network/test runner."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location("guard", Path(__file__).with_name("homework_role_fixture_candidate.py"))
guard = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(guard)


def git(root, *args):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null",
               GIT_NO_REPLACE_OBJECTS="1", GIT_AUTHOR_NAME="Synthetic",
               GIT_AUTHOR_EMAIL="synthetic@example.invalid",
               GIT_COMMITTER_NAME="Synthetic", GIT_COMMITTER_EMAIL="synthetic@example.invalid")
    return subprocess.run(["/usr/bin/git", "-C", str(root), "-c", "core.hooksPath=/dev/null",
                           *args], check=True, capture_output=True, env=env, timeout=30).stdout.decode().strip()


def write(root, path, value):
    f = root / path
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(value, encoding="utf-8")


def commit(root, message):
    git(root, "add", "-A")
    git(root, "commit", "-m", message)
    return git(root, "rev-parse", "HEAD")


class ExactCase(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        base_root = Path(self.temp.name) / "base"
        base_root.mkdir()
        git(base_root, "init")
        write(base_root, "baseline.txt", "unchanged\n")
        # Only the ten modified paths exist in the base. Two exact additions
        # need absent original entries. Include the six literal fixture sites.
        original_pins = {}
        for index, path in enumerate(sorted(guard.PINS)):
            status = guard.PINS[path][0]
            if status == "A":
                original_pins[path] = "0" * 40
                continue
            original = ("synthetic prefix\n" + "".join(a.decode() for a, _ in guard.REPLACEMENTS) + "synthetic suffix\n"
                        if path == guard.FIXTURE else f"synthetic prior {index}\n")
            write(base_root, path, original)
            original_pins[path] = git(base_root, "hash-object", path)
        self.base = commit(base_root, "synthetic base")
        self.control, self.candidate = [Path(self.temp.name) / n for n in ("control", "candidate")]
        for checkout in (self.control, self.candidate):
            checkout.mkdir()
            git(checkout, "clone", "--no-hardlinks", str(base_root), ".")
            git(checkout, "remote", "set-url", "origin", guard.ORIGIN)
            git(checkout, "checkout", "--detach", self.base)
        # Only synthetic bytes substitute pins inside these tests.
        # Production pins bind both exact old and new blobs for all twelve paths.
        pins = {}
        for index, path in enumerate(sorted(guard.PINS)):
            if path == guard.FIXTURE:
                target = guard.fixture_expected((self.candidate / path).read_bytes()).decode()
            else:
                target = f"synthetic reviewed {index}\n"
            write(self.candidate, path, target)
            pins[path] = (guard.PINS[path][0], original_pins[path], git(self.candidate, "hash-object", path))
        patcher = patch.object(guard, "PINS", pins)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.head = commit(self.candidate, "synthetic candidate")
        self.tree = git(self.candidate, "rev-parse", "HEAD^{tree}")
        self.value = {"version": 1, "base": self.base, "candidate": self.head,
                      "tree": self.tree, "paths": sorted(pins)}
        self.main = self.write_manifest()
        self.event = {"before": self.base, "after": self.main, "ref": "refs/heads/main",
                      "forced": False, "created": False, "deleted": False,
                      "repository": {"full_name": guard.REPO}}

    def write_manifest(self):
        write(self.control, guard.MANIFEST, json.dumps(self.value))
        return commit(self.control, "manifest")

    def changed_candidate(self):
        head = commit(self.candidate, "changed candidate")
        self.value["candidate"] = head
        self.value["tree"] = git(self.candidate, "rev-parse", "HEAD^{tree}")
        return self.value

    def test_exact_manifest_and_candidate(self):
        self.assertEqual(guard.control(self.control, self.main), self.value)
        guard.candidate(self.candidate, self.value)
        guard.event_payload(json.dumps(self.event).encode(), self.base, self.main)

    def test_manifest_duplicate_key_and_extra_path_rejected(self):
        for value in (dict(self.value, paths=self.value["paths"] + ["extra"]),
                      dict(self.value, extra="field"), dict(self.value, version=True)):
            with self.assertRaises(guard.Refused):
                guard.manifest_value(json.dumps(value).encode())
        with self.assertRaises(guard.Refused):
            guard.manifest_value((json.dumps(self.value)[:-1] + ',"version":1}').encode())

    def test_event_forced_wrong_parent_wrong_repository_rejected(self):
        for event in (dict(self.event, forced=True), dict(self.event, before="a"*40),
                      dict(self.event, repository={"full_name": "other/repo"})):
            with self.assertRaises(guard.Refused):
                guard.event_payload(json.dumps(event).encode(), self.base, self.main)

    def test_control_manifest_plus_source_rejected(self):
        git(self.control, "reset", "--hard", self.base)
        write(self.control, "baseline.txt", "changed\n")
        head = self.write_manifest()
        with self.assertRaises(guard.Refused):
            guard.control(self.control, head)

    def test_candidate_exact_tree_and_parent_required(self):
        for value in (dict(self.value, tree="a"*40), dict(self.value, base="a"*40),
                      dict(self.value, candidate="a"*40)):
            with self.assertRaises(guard.Refused):
                guard.candidate(self.candidate, value)

    def test_wrong_blob_even_at_exact_paths_rejected(self):
        git(self.candidate, "reset", "--soft", self.base)
        write(self.candidate, sorted(guard.PINS)[0], "unreviewed fixture")
        value = self.changed_candidate()
        with self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, value)

    def test_thirteenth_path_rejected(self):
        git(self.candidate, "reset", "--soft", self.base)
        write(self.candidate, "extra.txt", "unreviewed")
        value = self.changed_candidate()
        with self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, value)

    def test_wrong_old_blob_and_fixture_semantics_rejected(self):
        wrong = dict(guard.PINS)
        name = sorted(wrong)[0]
        wrong[name] = (wrong[name][0], "a" * 40, wrong[name][2])
        with patch.object(guard, "PINS", wrong), self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, self.value)

        git(self.candidate, "reset", "--soft", self.base)
        fixture = self.candidate / guard.FIXTURE
        fixture.write_bytes(fixture.read_bytes() + b"unreviewed extra fixture byte")
        value = self.changed_candidate()
        changed = dict(guard.PINS)
        changed[guard.FIXTURE] = (changed[guard.FIXTURE][0], changed[guard.FIXTURE][1], git(self.candidate, "hash-object", guard.FIXTURE))
        # Even a mistaken new pin cannot waive literal fixture preservation.
        with patch.object(guard, "PINS", changed), self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, value)

    def test_nonunique_fixture_replacement_rejected(self):
        before = b"".join(a for a, _ in guard.REPLACEMENTS)
        expected = b"".join(b for _, b in guard.REPLACEMENTS)
        self.assertEqual(guard.fixture_expected(before), expected)
        for old, _ in guard.REPLACEMENTS:
            for bad in (before + old, before.replace(old, b"unrelated", 1)):
                with self.assertRaises(guard.Refused):
                    guard.fixture_expected(bad)

    def test_missing_header_with_mistaken_pin_rejected(self):
        git(self.candidate, "reset", "--soft", self.base)
        fixture = self.candidate / guard.FIXTURE
        old, new = guard.REPLACEMENTS[-1]
        fixture.write_bytes(fixture.read_bytes().replace(new, old))
        value = self.changed_candidate()
        changed = dict(guard.PINS)
        status, original, _ = changed[guard.FIXTURE]
        changed[guard.FIXTURE] = (status, original, git(self.candidate, "hash-object", guard.FIXTURE))
        with patch.object(guard, "PINS", changed), self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, value)

    def test_added_path_cannot_be_qualified_as_modification(self):
        added = next(p for p, pin in guard.PINS.items() if pin[0] == "A")
        changed = dict(guard.PINS)
        changed[added] = ("M", "a" * 40, changed[added][2])
        with patch.object(guard, "PINS", changed), self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, self.value)

    def test_executable_mode_rejected(self):
        git(self.candidate, "reset", "--soft", self.base)
        target = self.candidate / sorted(guard.PINS)[0]
        target.chmod(0o755)
        value = self.changed_candidate()
        with self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, value)

    def test_candidate_modified_from_original_parent_rejected(self):
        write(self.candidate, "baseline.txt", "unreviewed")
        value = self.changed_candidate()
        with self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, value)

    def test_wrong_origin_dirty_and_retained_credential_config_rejected(self):
        git(self.candidate, "remote", "set-url", "origin", "https://example.invalid/other")
        with self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, self.value)
        git(self.candidate, "remote", "set-url", "origin", guard.ORIGIN)
        write(self.candidate, "untracked.txt", "unreviewed")
        with self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, self.value)
        (self.candidate / "untracked.txt").unlink()
        git(self.candidate, "config", "--local", "http.https://github.com/.extraheader", "synthetic-not-a-credential")
        with self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, self.value)

    def test_wrong_workflow_and_rerun_context_rejected(self):
        env = {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted",
               "GITHUB_EVENT_NAME": "push", "GITHUB_REPOSITORY": guard.REPO,
               "GITHUB_REF": "refs/heads/main", "GITHUB_WORKFLOW_REF": guard.REPO + "/" + guard.WORKFLOW + "@refs/heads/main",
               "GITHUB_SHA": self.main, "GITHUB_WORKFLOW_SHA": self.main,
               "GITHUB_RUN_ATTEMPT": "1"}
        self.assertEqual(guard.context(env), self.main)
        for altered in (dict(env, GITHUB_RUN_ATTEMPT="2"), dict(env, GITHUB_WORKFLOW_SHA="a"*40),
                        dict(env, RUNNER_ENVIRONMENT="self-hosted")):
            with self.assertRaises(guard.Refused):
                guard.context(altered)


if __name__ == "__main__":
    unittest.main()
