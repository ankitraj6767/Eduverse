#!/usr/bin/env python3
"""Reproduce source-integrity failures in self-contained offline Git fixtures."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).with_name("check-api-source-integrity.py").resolve()
JAVA = Path("apps/api/src/main/java/com/eduverse")
REQUIRED = JAVA / "SchoolLearningCompletion.java"
ODD = JAVA / "Tab\tAnd\nNewline.java"
ENV = dict(PATH=os.defpath, LC_ALL="C", HOME="/nonexistent",
           GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null", GIT_TERMINAL_PROMPT="0")


class Fixture(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="eduverse-source-integrity-")
        self.addCleanup(self.temporary.cleanup)
        self.repo = Path(self.temporary.name)
        self.git("init", "-q", "--initial-branch=main", "--template=")
        self.git("config", "user.name", "Synthetic API Source Fixture")
        self.git("config", "user.email", "synthetic@example.test")
        self.git("config", "commit.gpgSign", "false")
        self.write(REQUIRED, b"class SchoolLearningCompletion {}\n")
        self.write(JAVA / "SchoolLearning.java", b"class SchoolLearning {}\n")
        self.write(ODD, b"class Odd {}\n")
        self.write(JAVA / ".gitkeep", b"")
        self.baseline = self.commit()

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.repo, env=ENV, check=True,
                              capture_output=True, timeout=10).stdout.strip().decode("ascii")

    def commit(self):
        self.git("add", "-A", "--")
        self.git("commit", "-qm", "Synthetic fixture")
        return self.git("rev-parse", "HEAD")

    def write(self, rel, contents):
        path = self.repo / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(contents)

    def guard(self, code, *args, problem=None):
        result = subprocess.run([sys.executable, "-I", str(SCRIPT), "--repo", str(self.repo), *args],
                                env=ENV, capture_output=True, timeout=30)
        diagnostic = (result.stdout + result.stderr).decode()
        self.assertEqual(result.returncode, code, diagnostic)
        if problem:
            self.assertIn(problem, diagnostic)
        self.assertNotIn("class SchoolLearning", diagnostic)
        return diagnostic

    def test_valid_odd_filename_and_empty_support_file(self):
        self.guard(0)

    def test_committed_empty_even_if_worktree_fixed(self):
        self.write(ODD, b"")
        self.commit()
        self.write(ODD, b"class Odd {}\n")
        diagnostic = self.guard(1, problem="committed Java source has zero bytes")
        self.assertIn("Tab\\tAnd\\nNewline.java", diagnostic)
        self.assertEqual(len(diagnostic.splitlines()), 1)

    def test_missing_or_truncated_worktree(self):
        self.write(ODD, b"")
        self.guard(1, problem="worktree Java source has zero bytes")
        (self.repo / ODD).unlink()
        self.guard(1, problem="worktree Java source missing or inaccessible")

    def test_committed_deletion_of_school_learning_completion_is_rejected(self):
        (self.repo / REQUIRED).unlink()
        self.commit()
        # The base Learning controller remaining cannot hide this deletion.
        self.assertTrue((self.repo / JAVA / "SchoolLearning.java").is_file())
        diagnostic = self.guard(1, problem="missing from committed HEAD")
        self.assertIn("/SchoolLearningCompletion.java", diagnostic)

    def test_committed_empty_school_learning_completion_is_rejected(self):
        self.write(REQUIRED, b"")
        self.commit()
        self.write(REQUIRED, b"class SchoolLearningCompletion {}\n")
        diagnostic = self.guard(1, problem="committed Java source has zero bytes")
        self.assertIn("/SchoolLearningCompletion.java", diagnostic)

    def test_baseline_can_catch_other_committed_deletion(self):
        (self.repo / ODD).unlink()
        self.commit()
        self.guard(0)
        self.guard(1, "--baseline", self.baseline, problem="missing from committed HEAD")

    def test_missing_main_source_root_fails_closed(self):
        shutil.rmtree(self.repo / "apps")
        self.guard(1, problem="required API Java worktree root")

    def test_nested_symlink_is_never_traversed(self):
        package = self.repo / JAVA
        real = self.repo / "other"
        package.rename(real)
        package.symlink_to(real, target_is_directory=True)
        self.guard(1, problem="parent is not a real directory")

    def test_missing_baseline_fails_offline(self):
        self.guard(1, "--baseline", "0" * len(self.baseline),
                   problem="required local Git metadata unavailable")


if __name__ == "__main__":
    unittest.main()
