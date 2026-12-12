from pathlib import Path
import os
import subprocess
import sys
import tempfile
import unittest

CHECK = Path(__file__).with_name("check_migration_history.py")
ROOT = Path("apps/api/src/main/resources/db/migration")
BASELINE = b"1\tV1__base.sql\ttrue\n3\tV3__recorded.sql\ttrue\n"


class StagingMigrationMetadata(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.repo = Path(self.tmp.name)
        self.git("init", "-q")
        self.git("config", "user.name", "Synthetic fixture")
        self.git("config", "user.email", "fixture@example.invalid")
        self.git("config", "core.autocrlf", "false")
        self.write("V1__base.sql", "select 1;\n")
        self.write("V3__recorded.sql", "select 3;\n")
        self.original = self.commit()

    def git(self, *args):
        return subprocess.run(
            ["git", *args], cwd=self.repo, check=True, stdout=subprocess.PIPE,
            stderr=subprocess.PIPE, env={**os.environ, "GIT_CONFIG_NOSYSTEM": "1",
                                        "GIT_CONFIG_GLOBAL": "/dev/null"},
        ).stdout.decode("ascii").strip()

    def write(self, name, sql):
        target = self.repo / ROOT / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(sql, encoding="utf-8")

    def commit(self):
        self.git("add", "--", str(ROOT))
        self.git("commit", "-qm", "Synthetic migration source")
        return self.git("rev-parse", "HEAD")

    def run_check(self, history, commit=None, cwd=None):
        return subprocess.run(
            [sys.executable, "-I", "-B", str(CHECK.resolve()), "--commit", commit or self.original],
            cwd=cwd or self.repo, input=history, capture_output=True, timeout=20,
        )

    def refused(self, result):
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout, b"")
        self.assertEqual(result.stderr, b"Offline staging migration metadata refused.\n")

    def test_exact_historical_commit_and_nonconsecutive_version_numbers(self):
        self.write("V7__later.sql", "select 7;\n")
        later = self.commit()
        self.write("V200__untracked.sql", "not a committed migration;\n")
        tested = self.run_check(BASELINE)
        self.assertEqual(tested.returncode, 0)
        self.assertRegex(tested.stdout, rb"2 rows; source inventory SHA-256 [a-f0-9]{64}\.")
        self.assertIn(b"No database connection or Flyway validation", tested.stdout)
        self.refused(self.run_check(BASELINE, commit=later))
        self.assertEqual(self.run_check(
            BASELINE + b"7\tV7__later.sql\ttrue\n", commit=later
        ).returncode, 0)

    def test_missing_truncated_reordered_duplicate_unknown_and_failed_rows_refused(self):
        first, last = BASELINE.splitlines(keepends=True)
        for specimen in (
            b"", first, BASELINE[:-1], last + first, BASELINE + last,
            BASELINE + b"10\tV10__SECRET_NOT_TO_LOG.sql\ttrue\n",
            BASELINE.replace(b"true", b"false", 1),
            BASELINE.replace(b"V3__recorded.sql", b"V3__different.sql"),
            BASELINE.replace(b"\ttrue\n", b"\tTRUE\n"),
            BASELINE.replace(b"\n", b"\r\n"),
            BASELINE + b" " * (192 * 1024),
        ):
            with self.subTest(length=len(specimen)):
                self.refused(self.run_check(specimen))

    def test_refuses_nonliteral_object_nonroot_and_nonregular_git_inputs(self):
        subdir = self.repo / ROOT
        self.refused(self.run_check(BASELINE, cwd=subdir))
        for revision in ("HEAD", self.original[:12], "0" * len(self.original)):
            self.refused(self.run_check(BASELINE, commit=revision))
        (subdir / "V4__not_regular.sql").symlink_to("V3__recorded.sql")
        unsupported = self.commit()
        self.refused(self.run_check(
            BASELINE + b"4\tV4__not_regular.sql\ttrue\n", commit=unsupported
        ))

    def test_same_names_different_source_has_different_inventory_not_content_proof(self):
        first = self.run_check(BASELINE)
        self.assertEqual(first.returncode, 0)
        self.write("V3__recorded.sql", "select 33;\n")
        changed = self.run_check(BASELINE, commit=self.commit())
        self.assertEqual(changed.returncode, 0)
        self.assertNotEqual(first.stdout, changed.stdout)
        self.assertIn(b"No database connection or Flyway validation", changed.stdout)

    def test_duplicate_version_in_source_refused(self):
        self.write("V3__second.sql", "select 3;\n")
        self.refused(self.run_check(BASELINE, commit=self.commit()))


if __name__ == "__main__":
    unittest.main()
