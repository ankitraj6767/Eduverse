"""Offline regression test: uses only a disposable synthetic Git repository."""
from pathlib import Path
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).with_name("export-image-source.py")


class ExportTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.repo = self.root / "fixture"
        self.repo.mkdir()
        self.out = self.root / "frozen"
        self.git("init", "-q")
        self.git("config", "user.name", "Synthetic fixture")
        self.git("config", "user.email", "fixture@example.invalid")
        self.git("config", "filter.fixture.smudge", "false")
        self.put(".gitignore", "apps/api/src/main/not-reviewed.env\n")
        self.put(".gitattributes", (
            "apps/web/app/literal.txt export-subst filter=fixture\n"
            "apps/web/app/export-ignored.txt export-ignore\n"
        ))
        for app in ("api", "web"):
            self.put(f"apps/{app}/Dockerfile", "# synthetic only, never run\n")
            self.put(f"apps/{app}/.dockerignore", "# retained exactly\n")
        self.put("apps/api/pom.xml", "<synthetic />\n")
        self.put("apps/web/package.json", "{}\n")
        self.put("apps/web/package-lock.json", "{}\n")
        self.put("apps/api/src/main/boot", "reviewed\n", mode=0o755)
        self.put("apps/web/app/literal.txt", "$Format:%H$\n")
        self.put("apps/web/app/export-ignored.txt", "original literal bytes\n")
        self.commit = self.save("reviewed first version")

    def git(self, *args):
        env = dict(PATH=os.defpath, LC_ALL="C", GIT_CONFIG_NOSYSTEM="1",
                   GIT_CONFIG_GLOBAL="/dev/null", GIT_NO_LAZY_FETCH="1")
        return subprocess.run(
            ["git", "-c", "protocol.allow=never", "-C", str(self.repo), *args],
            env=env, check=True, capture_output=True, text=True,
        ).stdout.strip()

    def put(self, rel, content, mode=0o644):
        path = self.repo / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        path.chmod(mode)
        return path

    def save(self, message):
        self.git("add", "-A")
        self.git("commit", "-qm", message)
        return self.git("rev-parse", "HEAD")

    def run_export(self, *, commit=None, output=None, verify=False, platform=None):
        flags = ["--verify"] if verify else []
        if platform is not None:
            flags += ["--plan-for", platform]
        return subprocess.run(
            [sys.executable, SCRIPT, "--repo", self.repo, "--commit", commit or self.commit,
             "--output", output or self.out, *flags], text=True, capture_output=True, check=False,
        )

    def rejected(self, commit, message):
        run = self.run_export(commit=commit)
        self.assertNotEqual(run.returncode, 0)
        self.assertIn(message, run.stderr)
        self.assertFalse(self.out.exists())

    def test_literal_old_commit_ignores_worktree_and_git_attributes(self):
        self.put("apps/api/src/main/boot", "new HEAD\n")
        self.save("new head")
        self.put("apps/web/app/literal.txt", "dirty checkout")
        self.put("apps/web/app/untracked.txt", "untracked")
        self.put("apps/api/src/main/not-reviewed.env", "ignored")
        run = self.run_export()
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual((self.out / "apps/api/src/main/boot").read_bytes(), b"reviewed\n")
        self.assertEqual((self.out / "apps/api/src/main/boot").stat().st_mode & 0o777, 0o755)
        self.assertEqual((self.out / "apps/web/app/literal.txt").read_bytes(), b"$Format:%H$\n")
        self.assertEqual((self.out / "apps/web/app/export-ignored.txt").read_bytes(), b"original literal bytes\n")
        self.assertFalse((self.out / "apps/web/app/untracked.txt").exists())
        self.assertFalse((self.out / "apps/api/src/main/not-reviewed.env").exists())
        receipt = json.loads((self.out / "SOURCE.json").read_text())
        self.assertEqual(receipt["commit"], self.commit)
        self.assertEqual(len(receipt["files"]), 10)
        for line in (self.out / "SHA256SUMS").read_text().splitlines():
            sha, path = line.split("  ", 1)
            self.assertEqual(hashlib.sha256((self.out / path).read_bytes()).hexdigest(), sha)

    def test_symlink_refused(self):
        (self.repo / "apps/web/app/ineligible-link").symlink_to("literal.txt")
        self.rejected(self.save("symlink"), "non-regular file")

    def test_gitlink_refused_without_clone(self):
        self.git("update-index", "--add", "--cacheinfo",
                 f"160000,{self.commit},apps/web/app/unprovided-module")
        self.git("commit", "-qm", "synthetic gitlink")
        self.rejected(self.git("rev-parse", "HEAD"), "non-regular file")

    def test_case_colliding_ancestors_refused(self):
        self.put("apps/web/app/Foo/a", "first")
        self.put("apps/web/app/foo/b", "second")
        self.rejected(self.save("name ambiguity"), "path collision")

    def test_control_path_refused(self):
        self.put("apps/web/app/not-a-line\nfile", "not an expected context path")
        self.rejected(self.save("control path"), "invalid or duplicate Git context path")

    def test_missing_required_input_refused(self):
        (self.repo / "apps/web/package-lock.json").unlink()
        self.rejected(self.save("missing lock"), "required image build input")

    def test_never_overwrites_a_destination_or_writes_inside_checkout(self):
        self.out.mkdir()
        marker = self.out / "keep"
        marker.write_text("safe")
        self.assertNotEqual(self.run_export().returncode, 0)
        self.assertEqual(marker.read_text(), "safe")
        in_checkout = self.repo / "untouched"
        self.assertNotEqual(self.run_export(output=in_checkout).returncode, 0)
        self.assertFalse(in_checkout.exists())

    def test_partial_commit_id_refused(self):
        self.rejected(self.commit[:8], "full lowercase Git object ID")

    def test_reread_refuses_extra_files_and_notices_mode_drift(self):
        self.assertEqual(self.run_export().returncode, 0)
        self.assertEqual(self.run_export(verify=True).returncode, 0)
        block = self.out / "apps/web/app/not-in-receipt"
        block.write_text("extra")
        run = self.run_export(verify=True)
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("unexpected path", run.stderr)
        block.unlink()
        (self.out / "apps/api/src/main/boot").chmod(0o644)
        run = self.run_export(verify=True)
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("bytes or mode", run.stderr)

    def test_verify_refuses_writable_context_directories_and_external_alias(self):
        self.assertEqual(self.run_export().returncode, 0)
        for directory in (self.out, self.out / "apps/web"):
            with self.subTest(directory=directory.name):
                original = directory.stat().st_mode & 0o777
                directory.chmod(original | 0o020)
                result = self.run_export(verify=True)
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn("directory must not be group- or world-writable", result.stderr)
                directory.chmod(original)
        source = self.out / "apps/web/package.json"
        alias = self.out.parent / "outside-context-alias"
        alias.hardlink_to(source)
        result = self.run_export(verify=True)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("must not be hardlinked", result.stderr)

    def test_new_export_keeps_private_directories_with_permissive_umask(self):
        original = os.umask(0)
        try:
            result = self.run_export()
        finally:
            os.umask(original)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.out / "apps/web").stat().st_mode & 0o777, 0o700)
        self.assertEqual((self.out / "SOURCE.json").stat().st_mode & 0o777, 0o600)

    def frozen_recipes(self, *, frontend="pinned", extra=""):
        api = "docker.io/library/example-api:fixture@sha256:" + "a" * 64
        web = "docker.io/library/example-web:fixture@sha256:" + "b" * 64
        builder = "docker.io/docker/dockerfile:fixture@sha256:" + "c" * 64
        directive = builder if frontend == "pinned" else "docker/dockerfile:1"
        self.put("apps/api/Dockerfile", f"FROM {api} AS base\nFROM base AS runtime\n")
        self.put("apps/web/Dockerfile", f"# syntax={directive}\nFROM {web} AS build\n"
                 "FROM build AS runtime\nCOPY --from=build /fake /fake\n" + extra)
        self.commit = self.save("reviewed synthetic Dockerfile references")
        run = self.run_export()
        self.assertEqual(run.returncode, 0, run.stderr)

    def test_plan_binds_source_platform_and_exact_external_refs(self):
        self.frozen_recipes()
        run = self.run_export(verify=True, platform="linux/arm64")
        self.assertEqual(run.returncode, 0, run.stderr)
        plan = json.loads(run.stdout)
        self.assertEqual(plan["commit"], self.commit)
        self.assertEqual(plan["platform"], "linux/arm64")
        self.assertEqual(plan["source_receipt_sha256"],
                         hashlib.sha256((self.out / "SOURCE.json").read_bytes()).hexdigest())
        self.assertEqual(plan["recipes"]["api"]["frontend"]["kind"], "builder-bundled")
        self.assertTrue(plan["recipes"]["api"]["frontend"]["needs_reviewed_builder_identity"])
        self.assertEqual(plan["recipes"]["web"]["frontend"]["kind"], "pinned-external")
        self.assertEqual(plan["recipes"]["web"]["stages"][0]["source"].split("@")[1], "sha256:" + "b" * 64)
        self.assertEqual(plan["recipes"]["web"]["stages"][1]["kind"], "local-stage")
        for name, cmd in plan["proposed_build_argvs"].items():
            self.assertEqual(cmd[:4], ["docker", "build", "--platform", "linux/arm64"])
            self.assertEqual(cmd[-1], f"apps/{name}")
            self.assertEqual(cmd[cmd.index("-t") + 1],
                             f"eduverse-{name}:local-linux-arm64-{self.commit}")
        other = self.run_export(verify=True, platform="linux/amd64")
        self.assertEqual(other.returncode, 0, other.stderr)
        for name, cmd in json.loads(other.stdout)["proposed_build_argvs"].items():
            self.assertEqual(cmd[cmd.index("-t") + 1],
                             f"eduverse-{name}:local-linux-amd64-{self.commit}")

    def test_floating_frontend_plan_fails_closed(self):
        self.frozen_recipes(frontend="floating")
        run = self.run_export(verify=True, platform="linux/amd64")
        self.assertEqual(run.returncode, 1)
        plan = json.loads(run.stdout)
        self.assertEqual(plan["recipes"]["web"]["frontend"]["kind"], "unpinned-external")
        self.assertIn("frontend", plan["blockers"][0])
        self.assertNotIn("proposed_build_argvs", plan)

    def test_external_copy_blocks_plan_even_for_a_pinned_frontend(self):
        self.frozen_recipes(extra="COPY --from=docker.io/library/example:fixture /fake /fake\n")
        run = self.run_export(verify=True, platform="linux/amd64")
        self.assertEqual(run.returncode, 1)
        plan = json.loads(run.stdout)
        self.assertIn("COPY --from", plan["blockers"][0])
        self.assertNotIn("proposed_build_argvs", plan)

    def test_unreviewed_run_frontend_option_blocks_plan(self):
        self.frozen_recipes(extra="RUN --network=none --future-option=fixture :\n")
        run = self.run_export(verify=True, platform="linux/amd64")
        self.assertEqual(run.returncode, 1)
        plan = json.loads(run.stdout)
        self.assertIn("RUN frontend option", plan["blockers"][0])
        self.assertNotIn("proposed_build_argvs", plan)

    def test_nonliteral_and_tabbed_unpinned_from_block_plan(self):
        self.frozen_recipes(extra="FROM\t${BASE_VARIABLE}  AS final\n")
        run = self.run_export(verify=True, platform="linux/amd64")
        self.assertEqual(run.returncode, 1)
        plan = json.loads(run.stdout)
        self.assertIn("external FROM source", plan["blockers"][0])
        self.assertNotIn("proposed_build_argvs", plan)

    def test_malformed_pinned_repository_blocks_build_plan(self):
        invalid = "registry.example.test/stage/edu..verse:fixture@sha256:" + "d" * 64
        self.frozen_recipes(extra=f"FROM {invalid} AS final\n")
        run = self.run_export(verify=True, platform="linux/amd64")
        self.assertEqual(run.returncode, 1)
        plan = json.loads(run.stdout)
        self.assertIn("external FROM source", plan["blockers"][0])
        self.assertNotIn("proposed_build_argvs", plan)

    def test_planning_requires_an_unchanged_verified_export(self):
        run = self.run_export(platform="linux/amd64")
        self.assertEqual(run.returncode, 2)
        self.assertFalse(self.out.exists())
        self.frozen_recipes()
        (self.out / "apps/web/Dockerfile").write_text("not the reviewed Dockerfile")
        run = self.run_export(verify=True, platform="linux/amd64")
        self.assertEqual(run.returncode, 1)
        self.assertFalse(run.stdout)
        self.assertIn("reviewed bytes or mode", run.stderr)


if __name__ == "__main__":
    unittest.main()
