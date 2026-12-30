"""Synthetic local Git-only tests for exact homework visibility fixture guard; no network/test runner."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location("guard", Path(__file__).with_name("homework_visibility_fixture_candidate.py"))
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
        # Preserve exact fixture preimage and independent retained controls.
        original_pins = {}
        retained_pins = {}
        for index, (path, pair) in enumerate(sorted(guard.PINS.items())):
            if pair[0] == "0" * 40:
                original_pins[path] = "0" * 40
                continue
            original = ("synthetic prefix\n" + "\n".join(before.decode() for before, _ in guard.LITERAL[path]) + "\nsynthetic suffix\n"
                        if path in guard.LITERAL else f"synthetic prior {index}\n")
            write(base_root, path, original)
            original_pins[path] = git(base_root, "hash-object", path)
        for index, path in enumerate(sorted(guard.RETAINED)):
            write(base_root, path, f"synthetic retained {index}\n")
            retained_pins[path] = git(base_root, "hash-object", path)
        actual = commit(base_root, "synthetic actual")
        actual_tree = git(base_root, "rev-parse", "HEAD^{tree}")
        for path in guard.CONTROL_PATHS:
            write(base_root, path, "synthetic installed control\n")
        self.base = commit(base_root, "synthetic installed A3")
        self.control, self.candidate = [Path(self.temp.name) / n for n in ("control", "candidate")]
        for checkout in (self.control, self.candidate):
            checkout.mkdir()
            git(checkout, "clone", "--no-hardlinks", str(base_root), ".")
            git(checkout, "remote", "set-url", "origin", guard.ORIGIN)
            git(checkout, "checkout", "--detach", self.base)
        pins = {}
        for index, path in enumerate(sorted(guard.PINS)):
            if path in guard.LITERAL:
                target = guard.literal_expected(path, (self.candidate / path).read_bytes()).decode()
            else:
                target = f"synthetic reviewed {index}\n"
            write(self.candidate, path, target)
            pins[path] = (original_pins[path], git(self.candidate, "hash-object", path))
        for name, value in (("PINS", pins), ("RETAINED", retained_pins), ("ACTUAL", actual), ("ACTUAL_TREE", actual_tree)):
            patcher = patch.object(guard, name, value)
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

    def test_final_control_and_draft_refusal_in_both_modes(self):
        self.assertIs(guard.DRAFT_ONLY, False)
        event_path = Path(self.temp.name) / "event.json"
        event_path.write_text(json.dumps(self.event), encoding="utf-8")
        env = {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted",
               "GITHUB_EVENT_NAME": "push", "GITHUB_REPOSITORY": guard.REPO,
               "GITHUB_REF": "refs/heads/main", "GITHUB_WORKFLOW_REF": guard.REPO + "/" + guard.WORKFLOW + "@refs/heads/main",
               "GITHUB_SHA": self.main, "GITHUB_WORKFLOW_SHA": self.main,
               "GITHUB_RUN_ATTEMPT": "1", "GITHUB_EVENT_PATH": str(event_path)}
        with patch.dict(os.environ, env, clear=True), patch.object(guard, "DRAFT_ONLY", False):
            with patch("sys.argv", ["guard", "manifest", "--control", str(self.control)]), patch("builtins.print"):
                self.assertEqual(guard.main(), 0)
            with patch("sys.argv", ["guard", "verify", "--control", str(self.control), "--candidate", str(self.candidate)]), patch("builtins.print"):
                self.assertEqual(guard.main(), 0)
            with patch.object(guard, "DRAFT_ONLY", True):
                with patch("sys.argv", ["guard", "manifest", "--control", str(self.control)]), patch("builtins.print"):
                    self.assertEqual(guard.main(), 1)
                with patch("sys.argv", ["guard", "verify", "--control", str(self.control), "--candidate", str(self.candidate)]), patch("builtins.print"):
                    self.assertEqual(guard.main(), 1)

    def test_exact_manifest_and_candidate(self):
        self.assertEqual(guard.control(self.control, self.main), self.value)
        guard.candidate(self.candidate, self.value)
        guard.event_payload(json.dumps(self.event).encode(), self.base, self.main)

    def test_wrong_actual_or_control_scope_rejected(self):
        for name, wrong in (("ACTUAL", "a"*40), ("ACTUAL_TREE", "b"*40),
                            ("CONTROL_PATHS", set(guard.CONTROL_PATHS) | {"extra.txt"}),
                            ("CONTROL_PATHS", set(sorted(guard.CONTROL_PATHS)[1:]))):
            with patch.object(guard, name, wrong), self.assertRaises(guard.Refused):
                guard.control(self.control, self.main)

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

    def test_manifest_replacement_is_not_a_new_one_use_selection(self):
        self.value["tree"] = "b" * 40
        replacement = self.write_manifest()
        with self.assertRaises(guard.Refused):
            guard.control(self.control, replacement)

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

    def test_second_path_rejected(self):
        git(self.candidate, "reset", "--soft", self.base)
        write(self.candidate, "extra.txt", "unreviewed")
        value = self.changed_candidate()
        with self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, value)

    def test_wrong_old_blob_and_fixture_semantics_rejected(self):
        wrong = dict(guard.PINS)
        name = sorted(wrong)[0]
        wrong[name] = ("a" * 40, wrong[name][1])
        with patch.object(guard, "PINS", wrong), self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, self.value)

        for path in guard.LITERAL:
            git(self.candidate, "reset", "--hard", self.head)
            git(self.candidate, "reset", "--soft", self.base)
            literal = self.candidate / path
            literal.write_bytes(literal.read_bytes() + b"unreviewed extra literal byte")
            value = self.changed_candidate()
            changed = dict(guard.PINS)
            changed[path] = (changed[path][0], git(self.candidate, "hash-object", path))
            # Even mistaken new pins cannot waive either literal proof.
            with patch.object(guard, "PINS", changed), self.assertRaises(guard.Refused):
                guard.candidate(self.candidate, value)

    def test_nonunique_literal_replacement_rejected(self):
        for path, pairs in guard.LITERAL.items():
            before = b"\n".join(original for original, _ in pairs)
            expected = b"\n".join(replacement for _, replacement in pairs)
            self.assertEqual(guard.literal_expected(path, before), expected)
            for bad in (before + pairs[0][0], before + pairs[0][1], b"unrelated"):
                with self.assertRaises(guard.Refused):
                    guard.literal_expected(path, bad)

    def test_retained_pin_drift_and_modified_path_absent_original_rejected(self):
        path = sorted(guard.RETAINED)[0]
        changed = dict(guard.RETAINED)
        changed[path] = "a" * 40
        with patch.object(guard, "RETAINED", changed), self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, self.value)
        path = next(p for p, pair in guard.PINS.items() if pair[0] != "0" * 40)
        changed = dict(guard.PINS)
        changed[path] = ("0" * 40, changed[path][1])
        with patch.object(guard, "PINS", changed), self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, self.value)

    def test_every_pinned_path_rejects_wrong_post_blob(self):
        for path in sorted(guard.PINS):
            with self.subTest(path=path):
                changed = dict(guard.PINS)
                changed[path] = (changed[path][0], "b" * 40)
                with patch.object(guard, "PINS", changed), self.assertRaises(guard.Refused):
                    guard.candidate(self.candidate, self.value)

    def test_each_pinned_path_requires_status_preimage_and_regular_mode(self):
        for path, pair in sorted(guard.PINS.items()):
            with self.subTest(path=path):
                git(self.candidate, "reset", "--hard", self.head)
                self.value["candidate"], self.value["tree"] = self.head, self.tree
                changed = dict(guard.PINS)
                changed[path] = ("a" * 40 if pair[0] == "0" * 40 else "0" * 40, pair[1])
                with patch.object(guard, "PINS", changed), self.assertRaises(guard.Refused):
                    guard.candidate(self.candidate, self.value)
                git(self.candidate, "reset", "--hard", self.head)
                git(self.candidate, "reset", "--soft", self.base)
                (self.candidate / path).chmod(0o755)
                value = self.changed_candidate()
                with self.assertRaises(guard.Refused):
                    guard.candidate(self.candidate, value)
        git(self.candidate, "reset", "--hard", self.head)

    def test_each_pinned_path_is_required(self):
        for path, pair in sorted(guard.PINS.items()):
            with self.subTest(path=path):
                git(self.candidate, "reset", "--hard", self.head)
                git(self.candidate, "reset", "--soft", self.base)
                if pair[0] == "0" * 40:
                    (self.candidate / path).unlink()
                else:
                    git(self.candidate, "checkout", self.base, "--", path)
                if len(guard.PINS) == 1:
                    # Omitting the only reviewed path intentionally leaves no delta.
                    # Make a one-parent empty commit so the verifier, not Git, rejects it.
                    git(self.candidate, "add", "-A")
                    self.assertEqual(git(self.candidate, "diff", "--cached", "--name-only"), "")
                    git(self.candidate, "commit", "--allow-empty", "-m", "omitted sole reviewed path")
                    head = git(self.candidate, "rev-parse", "HEAD")
                    tree = git(self.candidate, "rev-parse", "HEAD^{tree}")
                    self.assertEqual(tree, git(self.candidate, "rev-parse", self.base + "^{tree}"))
                    value = dict(self.value, candidate=head, tree=tree)
                else:
                    value = self.changed_candidate()
                with self.assertRaises(guard.Refused):
                    guard.candidate(self.candidate, value)
        git(self.candidate, "reset", "--hard", self.head)

    def test_executable_mode_rejected(self):
        git(self.candidate, "reset", "--soft", self.base)
        target = self.candidate / sorted(guard.PINS)[0]
        target.chmod(0o755)
        value = self.changed_candidate()
        with self.assertRaises(guard.Refused):
            guard.candidate(self.candidate, value)

    def test_fixture_deletion_rejected(self):
        git(self.candidate, "reset", "--soft", self.base)
        (self.candidate / sorted(guard.PINS)[0]).unlink()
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
