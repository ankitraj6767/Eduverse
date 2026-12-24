#!/usr/bin/env python3
"""Exercise only the restore runner's filesystem/argument boundary with inert tools.

Does not start a PostgreSQL process, run SQL, listen, or create a real archive.
Run as a non-root user: python3 -I scripts/test-recovery-snapshot.py
"""
import fcntl
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest

RUNNER = Path(__file__).resolve().with_name("test-recovery.sh")
TOOLS = ("initdb", "pg_ctl", "postgres", "psql", "pg_dump", "pg_restore", "createdb")
MIGRATIONS = [
    f"apps/api/src/main/resources/db/migration/V{i}__inert.sql" for i in range(1, 42)
]
PG_ROOT = "infra/postgres/"
FIXTURE = PG_ROOT + "recovery/"
SOURCES = [PG_ROOT + "demo-school.sql", PG_ROOT + "live-report-card.sql"] + [
    FIXTURE + x + ".sql" for x in ("before", "assert", "current", "preview", "apply")
]


# The fake coreutils entries are limited to files in the fresh owner fixture;
# the fake PostgreSQL entries only check arguments and inert local fixtures.
MOCK = r'''#!/usr/bin/python3
import json
from pathlib import Path
import stat
import subprocess
import sys

tool = Path(__file__).name
root = Path(__file__).parent.parent
config = json.loads((root/"config.json").read_text())
checkout = root/"synthetic checkout"
work = root/"private work"
frozen = work/"reviewed-sql"
args = sys.argv[1:]
values = config["inputs"]
changed = config["drift_file"]
def require(condition):
    if not condition:
        raise SystemExit("Unexpected mock invocation for "+tool)
def trace(*record):
    with (root/"trace").open("a") as file:
        file.write(json.dumps(record)+"\n")
if tool == "mktemp":
    require(args == ["-d", "/tmp/eduverse-recovery.XXXXXXXX"])
    work.mkdir(mode=0o700)
    print(work)
    trace("workspace")
elif tool == "cp":
    require(args[:3] == ["--no-dereference", "-T", "--"] and len(args) == 5)
    source, dest = map(Path, args[-2:])
    relative = str(source.relative_to(checkout))
    require(relative in values and dest == frozen/relative)
    trace("copy", relative)
    if config["mode"] == "copy-refusal" and relative == changed:
        raise SystemExit(87)
    subprocess.run(["/usr/bin/cp", *args], check=True)
    if config["mode"] == "copy-drift" and relative == changed:
        dest.write_text("different inert synthetic bytes\n")
elif tool == "rm":
    require(args == ["-rf", "--", str(work)])
    trace("workspace removal mocked")
    if config["mode"] == "remove-refusal":
        raise SystemExit(85)
    if config["mode"] != "remove-leftover":
        subprocess.run(["/usr/bin/rm", *args], check=True)
elif args == ["--version"]:
    trace("version", tool)
    print(tool+" (PostgreSQL) 17.12 (Mock only)")
else:
    trace("runtime boundary", tool)
    mode = config["mode"]
    invalid_setting = {
        "unexpected-listener": ("select current_setting('listen_addresses')", "localhost"),
        "unexpected-data-dir": ("select current_setting('data_directory')", str(work/"other-pg")),
        "unexpected-socket-dir": ("select current_setting('unix_socket_directories')", str(work/"other-socket")),
        "unexpected-socket-permissions": ("select current_setting('unix_socket_permissions')", "0777"),
        "socket-permissions-query-refused": ("select current_setting('unix_socket_permissions')", None),
    }.get(mode)
    previews = {
        "partial-preview": "inert single preview row\ntrailing partial row",
        "oversized-preview": ("x" * 4096) + "\n",
        "empty-preview-row": "\n",
    }
    clock_modes = ("clock-refused", "clock-malformed")
    require(mode in ("after-freeze", "stop-refusal", "backup-baseline-refusal",
                      "startup-refusal", "startup-and-stop-refusal",
                     "pristine-refusal", "repaired-refusal", "remove-refusal",
                     "remove-leftover", *clock_modes)
            or mode in previews or invalid_setting is not None)
    if tool == "initdb":
        require(args[:2] == ["-D", str(work/"pg")])
        require(all((frozen/name).read_text() == content for name, content in values.items()))
        if mode == "after-freeze":
            # Drift only this mock's owned checkout after the complete digest check.
            for relative in values:
                (checkout/relative).write_text("changed after complete private copy\n")
            trace("checkout changed after freeze")
    elif tool == "pg_ctl":
        require(("--pgdata="+str(work/"pg")) in args)
        require(("start" in args) != ("stop" in args))
        trace("cluster operation mocked", "start" if "start" in args else "stop")
        if "stop" in args:
            require(args == ["--pgdata="+str(work/"pg"), "-m", "fast", "-w", "stop"])
            if mode in ("stop-refusal", "startup-and-stop-refusal"):
                raise SystemExit(86)
        elif mode in ("startup-refusal", "startup-and-stop-refusal"):
            print("inert startup output canary")
            print("inert startup diagnostic canary", file=sys.stderr)
            raise SystemExit(84)
    else:
        connection = ["--host="+str(work/"socket"), "--port=5432", "--username=drill_admin", "--no-password"]
        require(args[:4] == connection)
        if tool == "psql":
            require(args[4:8] == ["-X", "-q", "-v", "ON_ERROR_STOP=1"])
            require(args[8] in ["--dbname="+db for db in ("postgres", "drill_source", "drill_backup", "drill_current")])
            if "-f" in args:
                query = Path(args[args.index("-f")+1])
                rel = str(query.relative_to(frozen))
                require(rel in values and query.read_text() == values[rel])
                require(stat.S_IMODE(query.stat().st_mode) == 0o400)
                trace("frozen SQL read", rel, args[8])
                if rel.endswith("/assert.sql"):
                    variables = args[9:args.index("-f")]
                    tuples = {
                        ("expected_guardian=t", "expected_clean=t", "expected_willow=f", "expected_history=t"): "pristine",
                        ("expected_guardian=f", "expected_clean=f", "expected_willow=t", "expected_history=f"): "simulated",
                        ("expected_guardian=f", "expected_clean=f", "expected_willow=t", "expected_history=t"): "repaired",
                    }
                    require(variables[::2] == ["-v"]*4 and tuple(variables[1::2]) in tuples)
                    phase = tuples[tuple(variables[1::2])]
                    trace("restored state assertion mocked", args[8], phase)
                    if mode == "backup-baseline-refusal" and args[8] == "--dbname=drill_backup" and phase == "pristine":
                        trace("backup baseline assertion refused")
                        raise SystemExit(96)
                    if mode == "pristine-refusal" and args[8] == "--dbname=drill_current" and phase == "pristine":
                        print("eduverse-recovery-probe=owner-catalog", file=sys.stderr)
                        print("eduverse-recovery-probe=no-scope", file=sys.stderr)
                        print("eduverse-recovery-probe=malformed", file=sys.stderr)
                        print("eduverse-recovery-probe=malformed canary", file=sys.stderr)
                        print("psql:/private/inert-canary/assert.sql:90: ERROR:  22P02", file=sys.stderr)
                        print("psql:/private/inert-canary/assert.sql:90: ERROR:  XX000 extra canary", file=sys.stderr)
                        print("inert pristine assertion canary", file=sys.stderr)
                        raise SystemExit(94)
                    if mode == "repaired-refusal" and args[8] == "--dbname=drill_current" and phase == "repaired":
                        trace("post-apply assertion refused")
                        raise SystemExit(95)
                if rel.endswith("/preview.sql"):
                    require(args[8] == "--dbname=drill_backup")
                    sys.stdout.write(previews.get(mode, "inert single preview row\n"))
                elif rel.endswith("/apply.sql"):
                    require(args[8] == "--dbname=drill_current")
            elif "-c" in args:
                sql = args[args.index("-c")+1]
                checks = {
                    "select current_setting('listen_addresses')": "",
                    "select current_setting('data_directory')": str(work/"pg"),
                    "select current_setting('unix_socket_directories')": str(work/"socket"),
                    "select current_setting('unix_socket_permissions')": "0700",
                    "select to_char(clock_timestamp() at time zone 'UTC','YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"')": "2000-01-01T00:00:00.000000Z",
                }
                if invalid_setting is not None:
                    require(sql in tuple(checks)[:4])
                    trace("isolation probe mocked", sql)
                    if sql == invalid_setting[0] and invalid_setting[1] is None:
                        print("inert private socket query canary", file=sys.stderr)
                        raise SystemExit(96)
                    print(invalid_setting[1] if sql == invalid_setting[0] else checks[sql])
                elif sql in checks:
                    if mode in clock_modes and "clock_timestamp()" in sql:
                        print("inert unexpected clock canary")
                        print("inert diagnostic canary", file=sys.stderr)
                        if mode == "clock-refused":
                            raise SystemExit(92)
                    else:
                        print(checks[sql])
                else:
                    require(sql == "create role edu_app login nosuperuser nobypassrls")
            else:
                require(False)
        elif tool == "createdb":
            require(args[4:] in [[db] for db in ("drill_source", "drill_backup", "drill_current")])
        elif tool == "pg_dump":
            require(args[4:] == ["--format=custom", "--file="+str(work/"rehearsal.dump"), "drill_source"])
            (work/"rehearsal.dump").write_bytes(b"PGDMP inert fixture, not a database archive")
        elif tool == "pg_restore":
            require(args[4:] in [["--exit-on-error", "--single-transaction", "--dbname="+db,
                                   str(work/"rehearsal.dump")] for db in ("drill_backup", "drill_current")])
            require((work/"rehearsal.dump").stat().st_mode & 0o777 == 0o400)
            require((work/"rehearsal.dump").read_bytes() == b"PGDMP inert fixture, not a database archive")
            trace("archive restore mocked", args[-2])
        else:
            require(False)
'''


def run_mock(command, *, env, timeout=15):
    # These are our inert tools only. Give each invocation its own process
    # group, so a timed-out mock cannot keep writing the next subcase's trace.
    with subprocess.Popen(command, env=env, start_new_session=True, text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
        try:
            stdout, stderr = process.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.communicate()
            raise
        return subprocess.CompletedProcess(command, process.returncode, stdout, stderr)


class MockTimeoutCleanup(unittest.TestCase):
    def test_timed_out_mock_cannot_keep_a_descendant_in_the_fixture(self):
        with tempfile.TemporaryDirectory(prefix="eduverse-mock-timeout.") as temporary:
            root = Path(temporary)
            owned_lock, ready, release = (root / name for name in ("lock", "ready", "release"))
            # A normal fake helper holds a private file lock to witness liveness.
            # The release file also cleans up the stock failing case.
            release.touch()
            worker = """
import fcntl
from pathlib import Path
import sys
import time
lock, ready, release = map(Path, sys.argv[1:])
with lock.open("w") as handle, release.open("r") as stop:
    fcntl.flock(handle, fcntl.LOCK_EX)
    ready.touch()
    end = time.monotonic() + 12
    while not stop.read(1) and time.monotonic() < end:
        time.sleep(0.01)
"""
            coordinator = "import subprocess, sys; subprocess.Popen(sys.argv[1:]).wait()"
            command = [sys.executable, "-c", coordinator, sys.executable, "-c", worker,
                       str(owned_lock), str(ready), str(release)]
            env = {"PATH": "/usr/bin:/bin", "HOME": str(root), "LC_ALL": "C"}
            try:
                with self.assertRaises(subprocess.TimeoutExpired):
                    run_mock(command, env=env, timeout=2)
                self.assertTrue(ready.is_file(), "the fake nested process must have started")
                with owned_lock.open("r+") as handle:
                    try:
                        fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    except BlockingIOError:
                        self.fail("a mock descendant retained the fixture lock after timeout")
            finally:
                release.write_text("x")


class SnapshotBoundary(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="eduverse-copy-mock.")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.checkout = self.root / "synthetic checkout"
        self.script = self.checkout / "scripts/test-recovery.sh"
        self.script.parent.mkdir(parents=True)
        shutil.copyfile(RUNNER, self.script)
        self.inputs = {name: f"-- inert fixture {i}\n" for i, name in enumerate(SOURCES + MIGRATIONS)}
        for relative, value in self.inputs.items():
            path = self.checkout / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(value)
        for dirname, executables in (("bin", ("mktemp", "cp", "rm")), ("tools", TOOLS)):
            folder = self.root / dirname
            folder.mkdir()
            for command in executables:
                path = folder / command
                path.write_text(MOCK)
                path.chmod(0o700)
        self.config = self.root / "config.json"
        self.trace = self.root / "trace"

    def run_fixture(self, mode, *arguments):
        self.config.write_text(json.dumps({"mode": mode, "inputs": self.inputs, "drift_file": FIXTURE + "apply.sql"}))
        self.trace.write_text("")
        result = run_mock(
            ["/bin/bash", str(self.script), *arguments],
            env={"PATH": f"{self.root}/bin:/usr/bin:/bin", "HOME": str(self.root), "LC_ALL": "C",
                 "PG_BINDIR": str(self.root / "tools")},
        )
        events = [json.loads(row) for row in self.trace.read_text().splitlines()]
        self.assertEqual(events[:7], [["version", name] for name in TOOLS])
        return result, events[7:]

    def reviewed(self):
        result, events = self.run_fixture("preflight", "--preflight-only")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(events, [])
        self.assertRegex(result.stdout, r"SQL inventory SHA-256 [0-9a-f]{64}\.")
        return result.stdout.split("SQL inventory SHA-256 ", 1)[1].split(".", 1)[0]

    def assert_no_start(self, mode, message):
        result, events = self.run_fixture(mode, "--apply-reviewed-synthetic", self.reviewed())
        self.assertEqual(result.returncode, 1)
        self.assertIn(message, result.stderr)
        self.assertTrue(any(row[0] == "copy" for row in events))
        self.assertFalse(any(row[0] == "runtime boundary" for row in events))
        self.assertFalse((self.root / "private work").exists())

    def test_reviewed_snapshot_rejects_copy_byte_drift_before_initdb(self):
        self.assert_no_start("copy-drift", "synthetic SQL changed while freezing the reviewed inventory")

    def test_reviewed_snapshot_rejects_copy_failure_before_initdb(self):
        self.assert_no_start("copy-refusal", "could not freeze synthetic SQL source")

    def test_private_cluster_mismatch_stops_before_any_restore_work(self):
        reviewed = self.reviewed()
        for mode in ("unexpected-listener", "unexpected-data-dir", "unexpected-socket-dir"):
            with self.subTest(mode=mode):
                result, events = self.run_fixture(mode, "--apply-reviewed-synthetic", reviewed)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stderr.strip().splitlines(), [
                    "Recovery drill: unexpected listener or cluster paths",
                    "Synthetic recovery diagnostic: stage=isolation status=1.",
                ])
                self.assertEqual([row[1] for row in events if row[0] == "isolation probe mocked"], [
                    "select current_setting('listen_addresses')",
                    "select current_setting('data_directory')",
                    "select current_setting('unix_socket_directories')",
                ])
                self.assertEqual([row[1] for row in events if row[0] == "runtime boundary"],
                                 ["initdb", "pg_ctl", "psql", "psql", "psql", "pg_ctl"])
                self.assertEqual([row[1] for row in events if row[0] == "cluster operation mocked"],
                                 ["start", "stop"])
                self.assertNotIn("Verified synthetic preview:", result.stdout)
                self.assertNotIn("Reviewed repair verified:", result.stdout)
                self.assertFalse((self.root / "private work").exists())

    def test_unverified_socket_mode_aborts_before_any_restore_work(self):
        reviewed = self.reviewed()
        cases = (("unexpected-socket-permissions", "unexpected private socket permissions"),
                 ("socket-permissions-query-refused", "could not verify private socket permissions"))
        for mode, diagnostic in cases:
            for arguments in ((), ("--apply-reviewed-synthetic", reviewed)):
                with self.subTest(mode=mode, arguments=arguments):
                    result, events = self.run_fixture(mode, *arguments)
                    self.assertEqual(result.returncode, 1)
                    self.assertEqual(result.stderr.strip().splitlines(), [
                        "Recovery drill: " + diagnostic,
                        "Synthetic recovery diagnostic: stage=isolation status=1.",
                    ])
                    self.assertNotIn("canary", result.stdout + result.stderr)
                    self.assertEqual([row[1] for row in events if row[0] == "isolation probe mocked"], [
                        "select current_setting('listen_addresses')",
                        "select current_setting('data_directory')",
                        "select current_setting('unix_socket_directories')",
                        "select current_setting('unix_socket_permissions')",
                    ])
                    self.assertEqual([row[1] for row in events if row[0] == "runtime boundary"],
                                     ["initdb", "pg_ctl", "psql", "psql", "psql", "psql", "pg_ctl"])
                    self.assertEqual([row[1] for row in events if row[0] == "cluster operation mocked"],
                                     ["start", "stop"])
                    self.assertNotIn("Verified synthetic preview:", result.stdout)
                    self.assertNotIn("Reviewed repair verified:", result.stdout)
                    self.assertNotIn("Recovery rehearsal completed", result.stdout)
                    self.assertFalse((self.root / "private work").exists())

    def assert_frozen_reads(self, apply):
        arguments = ("--apply-reviewed-synthetic", self.reviewed()) if apply else ()
        result, events = self.run_fixture("after-freeze", *arguments)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(["checkout changed after freeze"], events)
        self.assertEqual([row[1] for row in events if row[0] == "copy"], SOURCES + MIGRATIONS)
        expected = MIGRATIONS + SOURCES[:4] + [
            FIXTURE + x + ".sql" for x in ("assert", "assert", "current", "assert", "preview")
        ]
        if apply:
            expected += [FIXTURE + "apply.sql", FIXTURE + "assert.sql"]
        reads = [row[1] for row in events if row[0] == "frozen SQL read"]
        self.assertEqual(reads, expected)
        milestones = [row[1:] for row in events if row[0] in
                      ("archive restore mocked", "restored state assertion mocked")]
        self.assertEqual(milestones, [
            ["--dbname=drill_source", "pristine"],
            ["--dbname=drill_backup"], ["--dbname=drill_current"],
            ["--dbname=drill_backup", "pristine"],
            ["--dbname=drill_current", "pristine"],
            ["--dbname=drill_current", "simulated"],
        ] + ([["--dbname=drill_current", "repaired"]] if apply else []))
        stages = [row[1] for row in events if row[0] == "cluster operation mocked"]
        self.assertEqual(stages, ["start", "stop"])
        self.assertEqual("Reviewed repair verified:" in result.stdout, apply)
        self.assertIn("Synthetic pre-dump clock: 2000-01-01T00:00:00.000000Z", result.stdout)
        self.assertTrue(result.stdout.rstrip().endswith("Recovery rehearsal completed and private workspace removed."))
        self.assertFalse((self.root / "private work").exists())

    def test_matched_archive_with_failed_backup_baseline_never_reaches_repair(self):
        reviewed = self.reviewed()
        for arguments in ((), ("--apply-reviewed-synthetic", reviewed)):
            with self.subTest(arguments=arguments):
                result, events = self.run_fixture("backup-baseline-refusal", *arguments)
                self.assertEqual(result.returncode, 96, result.stderr)
                self.assertEqual(result.stderr.strip().splitlines(), [
                    "Synthetic recovery assertion diagnostic: stage=backup-assert probe=unknown sqlstate=unknown status=96.",
                    "Synthetic recovery diagnostic: stage=backup-assert status=96.",
                ])
                self.assertIn("Synthetic archive SHA-256 matched before and after both restores:", result.stdout)
                self.assertEqual([row for row in events if row[0] in
                                  {"archive restore mocked", "restored state assertion mocked",
                                   "backup baseline assertion refused"}], [
                    ["restored state assertion mocked", "--dbname=drill_source", "pristine"],
                    ["archive restore mocked", "--dbname=drill_backup"],
                    ["archive restore mocked", "--dbname=drill_current"],
                    ["restored state assertion mocked", "--dbname=drill_backup", "pristine"],
                    ["backup baseline assertion refused"],
                ])
                self.assertFalse(any(row[0] == "frozen SQL read" and row[1] in
                                     {FIXTURE + x + ".sql" for x in ("current", "preview", "apply")} for row in events))
                self.assertNotIn("Verified synthetic preview:", result.stdout)
                self.assertNotIn("Reviewed repair verified:", result.stdout)
                self.assertNotIn("Recovery rehearsal completed", result.stdout)
                self.assertEqual([row[1] for row in events if row[0] == "cluster operation mocked"],
                                 ["start", "stop"])
                self.assertFalse((self.root / "private work").exists())

    def test_pristine_current_copy_failure_refuses_mutation_and_preview(self):
        reviewed = self.reviewed()
        for arguments in ((), ("--apply-reviewed-synthetic", reviewed)):
            with self.subTest(arguments=arguments):
                result, events = self.run_fixture("pristine-refusal", *arguments)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stderr.strip().splitlines(), [
                    "Synthetic recovery assertion diagnostic: stage=current-pristine-assert probe=malformed sqlstate=22P02 status=94.",
                    "Recovery drill: restored current-state copy failed baseline checks",
                    "Synthetic recovery diagnostic: stage=current-pristine-assert status=1.",
                ])
                self.assertNotIn("canary", result.stdout + result.stderr)
                self.assertIn(["archive restore mocked", "--dbname=drill_current"], events)
                self.assertIn(["restored state assertion mocked", "--dbname=drill_current", "pristine"], events)
                self.assertFalse(any(row[0] == "frozen SQL read" and row[1] in
                                     {FIXTURE + x + ".sql" for x in ("current", "preview", "apply")} for row in events))
                self.assertNotIn("Verified synthetic preview:", result.stdout)
                self.assertNotIn("Reviewed repair verified:", result.stdout)
                self.assertNotIn("Recovery rehearsal completed", result.stdout)
                self.assertEqual([row[1] for row in events if row[0] == "cluster operation mocked"],
                                 ["start", "stop"])
                self.assertFalse((self.root / "private work").exists())

    def test_post_apply_assertion_failure_never_reports_success(self):
        result, events = self.run_fixture("repaired-refusal", "--apply-reviewed-synthetic", self.reviewed())
        self.assertEqual(result.returncode, 95, result.stderr)
        self.assertIn("Verified synthetic preview:", result.stdout)
        self.assertNotIn("Reviewed repair verified:", result.stdout)
        self.assertNotIn("Recovery rehearsal completed", result.stdout)
        self.assertEqual([row for row in events if row[:2] == ["frozen SQL read", FIXTURE + "apply.sql"]
                          or row[0] in ("restored state assertion mocked", "post-apply assertion refused",
                                        "cluster operation mocked", "workspace removal mocked")], [
            ["cluster operation mocked", "start"],
            ["restored state assertion mocked", "--dbname=drill_source", "pristine"],
            ["restored state assertion mocked", "--dbname=drill_backup", "pristine"],
            ["restored state assertion mocked", "--dbname=drill_current", "pristine"],
            ["restored state assertion mocked", "--dbname=drill_current", "simulated"],
            ["frozen SQL read", FIXTURE + "apply.sql", "--dbname=drill_current"],
            ["restored state assertion mocked", "--dbname=drill_current", "repaired"],
            ["post-apply assertion refused"],
            ["cluster operation mocked", "stop"],
            ["workspace removal mocked"],
        ])
        self.assertFalse((self.root / "private work").exists())

    def test_invalid_preview_never_receives_success_or_reaches_apply(self):
        reviewed = self.reviewed()
        for mode in ("partial-preview", "oversized-preview", "empty-preview-row"):
            with self.subTest(mode=mode):
                result, events = self.run_fixture(mode, "--apply-reviewed-synthetic", reviewed)
                self.assertEqual(result.returncode, 1)
                self.assertIn("expected exactly one bounded complete reviewed preview row", result.stderr)
                self.assertNotIn("Verified synthetic preview:", result.stdout)
                self.assertNotIn("Reviewed repair verified:", result.stdout)
                self.assertNotIn("Recovery rehearsal completed", result.stdout)
                self.assertFalse(any(row[0] == "frozen SQL read" and row[1].endswith("/apply.sql")
                                     for row in events))
                self.assertFalse((self.root / "private work").exists())

    def test_bad_clock_emits_no_detail_and_stops_before_dump(self):
        for mode, diagnostic in (("clock-refused", "could not obtain synthetic pre-dump clock"),
                                 ("clock-malformed", "invalid synthetic pre-dump clock")):
            with self.subTest(mode=mode):
                result, events = self.run_fixture(mode)
                self.assertEqual(result.returncode, 1)
                self.assertIn(diagnostic, result.stderr)
                self.assertNotIn("canary", result.stdout + result.stderr)
                self.assertNotIn("Synthetic pre-dump clock:", result.stdout)
                self.assertNotIn("Recovery rehearsal completed", result.stdout)
                self.assertNotIn(["runtime boundary", "pg_dump"], events)
                self.assertFalse((self.root / "private work").exists())

    def test_failed_start_stops_same_private_cluster_before_any_work_or_removal(self):
        reviewed = self.reviewed()
        for mode in ("startup-refusal", "startup-and-stop-refusal"):
            with self.subTest(mode=mode):
                stop_failed = mode == "startup-and-stop-refusal"
                result, events = self.run_fixture(mode, "--apply-reviewed-synthetic", reviewed)
                self.assertEqual(result.returncode, 1)
                self.assertIn("Recovery drill: private cluster did not start", result.stderr)
                self.assertEqual("could not stop its private server" in result.stderr, stop_failed)
                for message in ("canary", "Verified synthetic preview:", "Reviewed repair verified:",
                                "Recovery rehearsal completed"):
                    self.assertNotIn(message, result.stdout + result.stderr)
                self.assertEqual([row[1] for row in events if row[0] == "runtime boundary"],
                                 ["initdb", "pg_ctl", "pg_ctl"])
                cleanup = [row for row in events if row[0] in
                           ("cluster operation mocked", "workspace removal mocked")]
                expected = [["cluster operation mocked", "start"], ["cluster operation mocked", "stop"]]
                if not stop_failed:
                    expected.append(["workspace removal mocked"])
                self.assertEqual(cleanup, expected)
                self.assertEqual((self.root / "private work").is_dir(), stop_failed)

    def test_stop_failure_preserves_workspace_without_completion_receipt(self):
        result, events = self.run_fixture("stop-refusal")
        self.assertEqual(result.returncode, 1)
        self.assertIn("Verified synthetic preview:", result.stdout)
        self.assertNotIn("Recovery rehearsal completed and private workspace removed.", result.stdout)
        self.assertIn("Recovery drill could not stop its private server", result.stderr)
        self.assertEqual([row[1] for row in events if row[0] == "cluster operation mocked"],
                         ["start", "stop"])
        self.assertTrue((self.root / "private work").is_dir())

    def test_remaining_private_workspace_prevents_completion_after_verified_restore_steps(self):
        reviewed = self.reviewed()
        for mode in ("remove-refusal", "remove-leftover"):
            for arguments in ((), ("--apply-reviewed-synthetic", reviewed)):
                with self.subTest(mode=mode, arguments=arguments):
                    result, events = self.run_fixture(mode, *arguments)
                    self.assertEqual(result.returncode, 1)
                    self.assertIn("Verified synthetic preview:", result.stdout)
                    self.assertEqual("Reviewed repair verified:" in result.stdout, bool(arguments))
                    self.assertNotIn("Recovery rehearsal completed", result.stdout)
                    self.assertEqual(result.stderr.strip().splitlines(), [
                        "Recovery drill could not remove its private workspace.",
                        "Synthetic recovery diagnostic: stage=cleanup status=1.",
                    ])
                    stop_events = [row for row in events if row[0] in
                                   ("cluster operation mocked", "workspace removal mocked")]
                    self.assertEqual(stop_events, [["cluster operation mocked", "start"],
                                                   ["cluster operation mocked", "stop"],
                                                   ["workspace removal mocked"]])
                    work = self.root / "private work"
                    self.assertTrue(work.is_dir())
                    shutil.rmtree(work)

    def test_preview_reads_only_rehashed_bytes_after_checkout_drift(self):
        self.assert_frozen_reads(False)

    def test_reviewed_apply_reads_only_rehashed_bytes_after_checkout_drift(self):
        self.assert_frozen_reads(True)


if __name__ == "__main__":
    unittest.main(verbosity=2)
