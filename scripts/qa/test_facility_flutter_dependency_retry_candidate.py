"""Synthetic local Git-only tests for exact corrected facility Flutter dependency retry guard; no network/test runner."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location("guard", Path(__file__).with_name("facility_flutter_dependency_retry_candidate.py"))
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
        # All six paths are modifications. Synthetic config preimages include
        # the literal reviewed dependency entry and unchanged lock metadata.
        original_pins = {}
        for index, path in enumerate(sorted(guard.PINS)):
            original = ("synthetic prefix\n" + guard.CONFIG[path][0].decode() + "synthetic suffix\n"
                        if path in guard.CONFIG else f"synthetic prior {index}\n")
            write(base_root, path, original)
            original_pins[path] = git(base_root, "hash-object", path)
        retained_pins = {}
        for index, path in enumerate(sorted(guard.RETAINED)):
            write(base_root, path, f"synthetic retained prior {index}\n")
            retained_pins[path] = git(base_root, "hash-object", path)
        retained_patcher = patch.object(guard, "RETAINED", retained_pins)
        retained_patcher.start()
        self.addCleanup(retained_patcher.stop)
        self.base = commit(base_root, "synthetic base")
        self.control, self.candidate = [Path(self.temp.name) / n for n in ("control", "candidate")]
        for checkout in (self.control, self.candidate):
            checkout.mkdir()
            git(checkout, "clone", "--no-hardlinks", str(base_root), ".")
            git(checkout, "remote", "set-url", "origin", guard.ORIGIN)
            git(checkout, "checkout", "--detach", self.base)
        # Only synthetic bytes substitute pins inside these tests.
        # Production pins bind both exact old and new blobs for all six paths.
        pins = {}
        for index, path in enumerate(sorted(guard.PINS)):
            if path in guard.CONFIG:
                target = guard.config_expected(path, (self.candidate / path).read_bytes()).decode()
            else:
                target = f"synthetic reviewed {index}\n"
            write(self.candidate, path, target)
            pins[path] = (original_pins[path], git(self.candidate, "hash-object", path))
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

    def test_seventh_path_rejected(self):
        git(self.candidate, "reset", "--soft", self.base)
        write(self.candidate, "extra.txt", "unreviewed")
        value = self.changed_candidate()
        with self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, value)

    def test_wrong_old_blob_and_config_semantics_rejected(self):
        wrong = dict(guard.PINS)
        name = sorted(wrong)[0]
        wrong[name] = ("a" * 40, wrong[name][1])
        with patch.object(guard, "PINS", wrong), self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, self.value)

        for path in guard.CONFIG:
            with self.subTest(path=path):
                git(self.candidate, "reset", "--hard", self.head)
                git(self.candidate, "reset", "--soft", self.base)
                file = self.candidate / path
                file.write_bytes(file.read_bytes() + b"unreviewed extra config byte")
                value = self.changed_candidate()
                changed = dict(guard.PINS)
                changed[path] = (changed[path][0], git(self.candidate, "hash-object", path))
                # A mistaken new pin cannot waive literal preservation.
                with patch.object(guard, "PINS", changed), self.assertRaises(guard.Refused):
                    guard.candidate(self.candidate, value)

    def test_nonunique_literal_config_replacement_rejected(self):
        for path, (before, after) in guard.CONFIG.items():
            with self.subTest(path=path):
                self.assertEqual(guard.config_expected(path, before), after)
                for bad in (before + before, b"unrelated"):
                    with self.assertRaises(guard.Refused):
                        guard.config_expected(path, bad)

    def test_wrong_dependency_version_hash_source_or_classification_rejected(self):
        expected = guard.config_expected(guard.LOCK, guard.LOCK_BEFORE)
        self.assertIn(b'    dependency: "direct main"', expected)
        self.assertIn(b'    version: "3.0.8"', expected)
        variants = (
            expected.replace(b'3.0.8', b'3.0.9'),
            expected.replace(b'e3626ae', b'a3626ae'),
            expected.replace(b'https://pub.dev', b'https://example.invalid'),
            expected.replace(b'direct main', b'direct dev'),
        )
        for variant in variants:
            git(self.candidate, "reset", "--hard", self.head)
            git(self.candidate, "reset", "--soft", self.base)
            path = self.candidate / guard.LOCK
            path.write_bytes(path.read_bytes().replace(expected, variant))
            value = self.changed_candidate()
            changed = dict(guard.PINS)
            changed[guard.LOCK] = (changed[guard.LOCK][0], git(self.candidate, "hash-object", guard.LOCK))
            with patch.object(guard, "PINS", changed), self.assertRaises(guard.Refused):
                guard.candidate(self.candidate, value)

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

    def test_prior_failed_manifest_and_control_blob_are_mandatory(self):
        names = [name for name in guard.RETAINED
                 if name.endswith("candidate.json") or name.endswith("candidate.py")]
        self.assertGreaterEqual(len(names), 2)
        for name in names:
            wrong = dict(guard.RETAINED)
            wrong[name] = "a" * 40
            with patch.object(guard, "RETAINED", wrong):
                with self.assertRaises(guard.Refused):
                    guard.control(self.control, self.main)
                with self.assertRaises(guard.Refused):
                    guard.candidate(self.candidate, self.value)

    def test_prior_qualification_file_mode_and_absence_rejected(self):
        prior = next(iter(guard.RETAINED))
        git(self.control, "reset", "--hard", self.base)
        (self.control / prior).chmod(0o755)
        changed_base = commit(self.control, "modified historical control mode")
        with self.assertRaises(guard.Refused):
            guard.retained_inputs(self.control, changed_base)
        (self.control / prior).unlink()
        absent_base = commit(self.control, "missing historical control")
        with self.assertRaises(guard.Refused):
            guard.retained_inputs(self.control, absent_base)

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
