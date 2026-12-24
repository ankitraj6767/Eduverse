"""One-use partial synthetic Linux SQLCipher journal process gate."""
import argparse
import filecmp
import ctypes
import resource
import selectors
import signal
import time
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import urllib.request

BASE = 'c1eff99fcf2a0461d3f341dec7ecac802078c839'
CANDIDATE = '80a8eccedeec6a15e62acbd60dacbd54e9a6a82a'
TREE = '25fca1a7377e2d1bf409139eb257d7a1b46bd5b5'
MANIFEST = '.github/qa/offline-sqlcipher-restart-policy.json'
CONTROL_PATHS = [".github/workflows/offline-sqlcipher-restart-policy.yml","scripts/qa/offline_sqlcipher_restart_policy.py"]
PINS = {"qa/offline_sqlcipher_host_probe/bin/restart_probe.dart":"df9ae1c8f0d3cb8ffb68794bfaffead1b3f1fbde","qa/offline_sqlcipher_host_probe/restart_contract/README.md":"467626210b5986150d070c38c040baeef57244d9","qa/offline_sqlcipher_host_probe/restart_contract/supervisor_fixture.py":"bfa2327301aef98c847e6c7a68d2f43b80756121"}
BASELINE = {"qa/offline_sqlcipher_host_probe/README.md":"ea72c22e7033bea4fa99f41b83b484f07a1a3a12","qa/offline_sqlcipher_host_probe/bin/probe.dart":"e1d573ff8655a1fa430797ded3b98ce9dfe34d98","qa/offline_sqlcipher_host_probe/pubspec.lock":"516d116b860df35253d0951fa3937765a3533af5","qa/offline_sqlcipher_host_probe/pubspec.yaml":"32d8c392372b1066ee6f95a9c0bfb6426af7ec46"}
V4_RUN = 51678128654
V4_JOB = 159746640753
V4_WORKFLOW = 467386877
V4_ATTEMPT = 1
V4_HEAD = '31a138db6883dfba1945c23a472459cc597aa880'
V4_WORKFLOW_PATH = '.github/workflows/offline-sqlcipher-journal-process-v4.yml'
V4_PINS = {"qa/offline_sqlcipher_host_probe/bin/journal_probe.dart":"394469b4a783266d2442b8e26910f9ef0d039ca4","qa/offline_sqlcipher_host_probe/journal_contract/HOST_PROCESS_PROBE.md":"bd9eb03b208554ea969e699a1d3bb6b8e932a9de","qa/offline_sqlcipher_host_probe/journal_contract/README.md":"cd72ba40fa9a024d554398da0c916f5ee9456f03","qa/offline_sqlcipher_host_probe/journal_contract/oracle_fixture.dart":"ee9c561eaa75cfb015f1529196ce1db2fed568ed","qa/offline_sqlcipher_host_probe/journal_contract/supervisor_fixture.py":"306189466488416bf17dc8e393be3bfc7f9832ee",".github/workflows/offline-sqlcipher-journal-process-v4.yml":"fd9ecfa6ba0ae716b6fef3ae81b0a8f54bb8f744","scripts/qa/offline_sqlcipher_journal_process_v4.py":"80a85a3c71a50691c9506814244dc81619266fd5",".github/qa/offline-sqlcipher-journal-process-v4.json":"5eebb8be0704d5aef898c70d9620324164cf419d"}
MANIFEST_BYTES = "{\"version\":1,\"base\":\"c1eff99fcf2a0461d3f341dec7ecac802078c839\",\"candidate\":\"80a8eccedeec6a15e62acbd60dacbd54e9a6a82a\",\"tree\":\"25fca1a7377e2d1bf409139eb257d7a1b46bd5b5\",\"paths\":[\"qa/offline_sqlcipher_host_probe/bin/restart_probe.dart\",\"qa/offline_sqlcipher_host_probe/restart_contract/README.md\",\"qa/offline_sqlcipher_host_probe/restart_contract/supervisor_fixture.py\"],\"lockSha256\":\"7eb7abb2a3b16099e122adea869a5586185b0b46e3c0a012fb36e6b1de3c3c51\",\"nativeSha256\":\"c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f\",\"qualifiedHostRun\":51636395348,\"qualifiedHostJob\":159608055510,\"provenanceRun\":51625643375,\"provenanceJob\":159572095986,\"qualifiedV4Run\":51678128654,\"qualifiedV4Job\":159746640753,\"qualifiedV4Workflow\":467386877,\"qualifiedV4Attempt\":1,\"qualifiedV4Trigger\":\"31a138db6883dfba1945c23a472459cc597aa880\",\"qualifiedV4Source\":\"220ecb8fd3dbec0d7b2b0b0e14f587922d39ba2c\"}\n".encode("ascii")


def require(condition):
    if not condition:
        raise ValueError("literal guard rejected")


def git(root, *args):
    return subprocess.check_output(
        ["/usr/bin/git", "-C", str(root), *args],
        stderr=subprocess.DEVNULL,
        env={"PATH": "/usr/bin:/bin", "LANG": "C", "GIT_CONFIG_NOSYSTEM": "1",
             "GIT_CONFIG_GLOBAL": "/dev/null"},
    )


def revision(root, ref):
    return git(root, "rev-parse", "--verify", ref).decode("ascii").strip()


def additions(root, parent, child):
    raw = git(root, "diff-tree", "--no-commit-id", "--name-status", "-r",
              "--no-renames", "-z", parent, child)
    parts = raw.decode("utf-8").split("\x00")
    require(parts[-1] == "")
    pairs = list(zip(parts[0:-1:2], parts[1:-1:2]))
    require(len(parts) == 2 * len(pairs) + 1)
    require(all(status == "A" for status, _ in pairs))
    return sorted(path for _, path in pairs)


def single_parent(root, child, parent):
    require(git(root, "rev-list", "--parents", "-n", "1", child).decode("ascii")
            .strip().split() == [child, parent])


def verify(control, source):
    head = revision(control, "HEAD")
    installed = revision(control, "HEAD^")
    single_parent(control, head, installed)
    single_parent(control, installed, BASE)
    require(additions(control, BASE, installed) == CONTROL_PATHS)
    require(additions(control, installed, head) == [MANIFEST])
    require(git(control, "show", f"{head}:{MANIFEST}") == MANIFEST_BYTES)
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
    require(event["before"] == installed and event["after"] == head)
    require(event["ref"] == "refs/heads/main")
    require(event["repository"]["full_name"] == "ankitraj6767/Eduverse")
    require(all(event[key] is False for key in ("created", "deleted", "forced")))
    require(os.environ.get("GITHUB_RUN_ATTEMPT") == "1")
    require(revision(source, "HEAD") == CANDIDATE)
    require(revision(source, "HEAD^{tree}") == TREE)
    single_parent(source, CANDIDATE, BASE)
    require(additions(source, BASE, CANDIDATE) == sorted(PINS))
    for path, pin in (PINS | BASELINE | V4_PINS).items():
        row = git(source, "ls-tree", CANDIDATE, "--", path).decode("ascii")
        require(row == f"100644 blob {pin}\t{path}\n")
        file = source / path
        require(file.is_file() and not file.is_symlink())
        require(git(source, "hash-object", "--no-filters", path).decode("ascii").strip() == pin)
    require(not git(control, "status", "--porcelain", "--untracked-files=all"))
    require(not git(source, "status", "--porcelain", "--untracked-files=all"))


class RejectRedirect(urllib.request.HTTPRedirectHandler):
    # Never forward the repository token to a different URL.
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def unique_object(pairs):
    row = {}
    for key, value in pairs:
        require(key not in row)
        row[key] = value
    return row


def verify_v4():
    # The workflow exposes its repository-only read token to this verification
    # step alone. Nothing is written to disk or printed from the API payload.
    token = os.environ.pop("RESTART_V4_ACTIONS_TOKEN", None)
    require(isinstance(token, str) and 0 < len(token) <= 512)
    root = "https://api.github.com/repos/ankitraj6767/Eduverse/actions/runs/51678128654/attempts/1"
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), RejectRedirect())

    def read_exact(url):
        require(url in (root, root + "/jobs?per_page=100"))
        request = urllib.request.Request(url, method="GET", headers={
            "Authorization": "Bearer " + token,
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "eduverse-restart-v4-prerequisite",
        })
        with opener.open(request, timeout=15) as response:
            require(response.status == 200 and response.geturl() == url)
            require(response.headers.get_content_type() == "application/json")
            payload = response.read(1048577)
        require(0 < len(payload) <= 1048576)
        return json.loads(payload.decode("utf-8"), object_pairs_hook=unique_object)

    run = read_exact(root)
    require(run["id"] == V4_RUN and run["workflow_id"] == V4_WORKFLOW
            and run["path"] == V4_WORKFLOW_PATH and run["event"] == "push"
            and run["head_branch"] == "main" and run["head_sha"] == V4_HEAD
            and run["run_attempt"] == V4_ATTEMPT
            and run["status"] == "completed" and run["conclusion"] == "success"
            and run["repository"]["full_name"] == "ankitraj6767/Eduverse"
            and run["head_repository"]["full_name"] == "ankitraj6767/Eduverse")
    result = read_exact(root + "/jobs?per_page=100")
    require(result["total_count"] == 1 and len(result["jobs"]) == 1)
    job = result["jobs"][0]
    require(job["id"] == V4_JOB and job["run_id"] == V4_RUN
            and job["run_attempt"] == V4_ATTEMPT and job["head_sha"] == V4_HEAD
            and job["name"] == "journal-process-only" and job["status"] == "completed"
            and job["conclusion"] == "success")
    expected = [
        (1, "Set up job"),
        (2, "Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"),
        (3, "Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"),
        (4, "Verify one-use trigger and exact frozen synthetic source"),
        (5, "Qualify exact partial synthetic process fixture only"),
        (9, "Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"),
        (10, "Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"),
        (11, "Complete job"),
    ]
    require([(step["number"], step["name"]) for step in job["steps"]] == expected)
    require(all(step["status"] == "completed" and step["conclusion"] == "success"
                for step in job["steps"]))
    print("V4 exact prior workflow attempt and journal cleanup qualification verified.")


def check_bundle(output, runtime):
    # Exact Dart 3.14 Linux busyBoxStyle CLI layout. The launcher is copied
    # from the independently hash-verified SDK, while libdartaotrestart_probe.so is
    # the fresh compiler output. The sole other native asset must match the
    # verified signed public release, byte for byte.
    bundle = output / "bundle"
    for directory in (output, bundle, bundle / "bin", bundle / "lib"):
        require(directory.is_dir() and not directory.is_symlink())
    require({p.name for p in output.iterdir()} == {"bundle"})
    require({p.name for p in bundle.iterdir()} == {"bin", "lib"})
    print("BUNDLE_STAGE layout SUCCESS")
    executable = bundle / "bin" / "restart_probe"
    require(list((bundle / "bin").iterdir()) == [executable])
    for file in (executable, runtime):
        require(file.is_file() and not file.is_symlink() and os.access(file, os.X_OK))
        require(0 < file.stat().st_size <= 64 * 1024 * 1024)
    require(executable.stat().st_size == runtime.stat().st_size)
    require(filecmp.cmp(executable, runtime, shallow=False))
    print("BUNDLE_STAGE launcher SUCCESS")
    libraries = list((bundle / "lib").iterdir())
    require(len(libraries) == 2 and all(p.is_file() and not p.is_symlink() for p in libraries))
    snapshot = bundle / "lib" / "libdartaotrestart_probe.so"
    require(snapshot in libraries and 64 <= snapshot.stat().st_size <= 64 * 1024 * 1024)
    with snapshot.open("rb") as stream:
        header = stream.read(64)
    require(len(header) == 64 and header[:7] == b"\x7fELF\x02\x01\x01")
    require(header[16:20] == b"\x03\x00\x3e\x00")
    print("BUNDLE_STAGE snapshot SUCCESS")
    library = next(p for p in libraries if p != snapshot)
    require(0 < library.stat().st_size <= 12000000)
    require(hashlib.sha256(library.read_bytes()).hexdigest() ==
            "c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f")
    print("BUNDLE exact SDK launcher, fresh ELF64 x86-64 AOT snapshot and singleton native asset SHA256 verified.")


def terminate_group(pid):
    try:
        os.killpg(pid, signal.SIGKILL)
        return True
    except ProcessLookupError:
        return False


def reap_adopted():
    count = 0
    deadline = time.monotonic() + 10
    while True:
        try:
            child, _ = os.waitpid(-1, os.WNOHANG)
        except ChildProcessError:
            return count
        if child:
            count += 1
        else:
            require(time.monotonic() < deadline)
            time.sleep(0.05)


def diagnostic(label):
    # Static labels only. Diagnostic output must not interrupt process cleanup.
    try:
        print(label, flush=True)
    except OSError:
        pass


def classify_adopted_before_kill():
    # Non-consuming, non-blocking observation only. Never emit PID, signal,
    # numeric status, command, path or raw process output.
    try:
        result = os.waitid(os.P_ALL, 0, os.WEXITED | os.WNOHANG | os.WNOWAIT)
    except ChildProcessError:
        return "RUN_PREKILL_ADOPTED NONE"
    except (OSError, AttributeError):
        return "RUN_PREKILL_ADOPTED UNAVAILABLE"
    if result is None:
        return "RUN_PREKILL_ADOPTED LIVE_OR_UNREADY"
    if result.si_code == os.CLD_EXITED:
        return ("RUN_PREKILL_ADOPTED EXITED_ZERO" if result.si_status == 0
                else "RUN_PREKILL_ADOPTED EXITED_NONZERO")
    if result.si_code in (os.CLD_KILLED, os.CLD_DUMPED):
        return "RUN_PREKILL_ADOPTED SIGNALED"
    return "RUN_PREKILL_ADOPTED OTHER"


def run_probe(output, runtime_dir, runtime_home, runtime_tmp, supervisor):
    # The exact Python supervisor starts only direct AOT workers, never
    # detached sessions. Linux subreaping ensures a crashed parent cannot
    # leave an unobserved orphan. Fixed timeout, no raw stderr persisted.
    for directory in (runtime_dir, runtime_home, runtime_tmp):
        require(directory.is_dir() and not directory.is_symlink()
                and not list(directory.iterdir()))
        require(directory.stat().st_mode & 0o077 == 0)
    diagnostic("RUN_STAGE private-directories SUCCESS")
    os.umask(0o077)
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    require(ctypes.CDLL(None, use_errno=True).prctl(36, 1, 0, 0, 0) == 0)
    diagnostic("RUN_STAGE limits-subreaper SUCCESS")
    # Reprove the copied exact supervisor bytes and location before any execution.
    require(supervisor.is_file() and not supervisor.is_symlink()
            and supervisor.resolve(strict=True) == supervisor
            and supervisor.parent == runtime_dir.parent
            and supervisor.name == "supervisor_fixture.py"
            and supervisor.stat().st_mode & 0o077 == 0
            and 0 < supervisor.stat().st_size <= 65536)
    supervisor_bytes = supervisor.read_bytes()
    require(hashlib.sha1(f"blob {len(supervisor_bytes)}\0".encode("ascii")
                         + supervisor_bytes).hexdigest() == "bfa2327301aef98c847e6c7a68d2f43b80756121")
    diagnostic("RUN_STAGE supervisor-pin SUCCESS")
    program = output / "bundle" / "bin" / "restart_probe"
    env = {"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "HOME": str(runtime_home),
           "TMPDIR": str(runtime_tmp)}
    process = subprocess.Popen(["/usr/bin/python3", "-B", "-I", str(supervisor),
                                "--program", str(program), "--runtime-tmp", str(runtime_tmp)],
                               cwd=runtime_dir, env=env, stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                               start_new_session=True, close_fds=True)
    raw = bytearray()
    reaped = 0
    stray = False
    leader_observed = False
    try:
        diagnostic("RUN_STAGE launch SUCCESS")
        deadline = time.monotonic() + 120
        with selectors.DefaultSelector() as selector:
            selector.register(process.stdout, selectors.EVENT_READ)
            while True:
                remaining = deadline - time.monotonic()
                require(remaining > 0 and selector.select(remaining))
                chunk = os.read(process.stdout.fileno(), 257)
                if not chunk:
                    break
                require(len(raw) + len(chunk) <= 256)
                raw.extend(chunk)
        diagnostic("RUN_STAGE bounded-stdout SUCCESS")
        remaining = deadline - time.monotonic()
        require(remaining > 0)
        status = process.wait(timeout=remaining)
        leader_observed = True
        diagnostic("RUN_STAGE leader-exit SUCCESS")
        diagnostic("RUN_EXIT ZERO" if status == 0 else "RUN_EXIT NONZERO")
    finally:
        # Even on parse/read/timeout failure, kill the entire dedicated group,
        # then reap the leader and any adopted descendants. Residual child
        # presence is a failure, not an acceptable clean exit.
        try:
            # Observe an already adopted exit before sending any signal.
            try:
                observation = (classify_adopted_before_kill() if leader_observed
                               else "RUN_PREKILL_ADOPTED LEADER_UNOBSERVED")
            finally:
                stray = terminate_group(process.pid)
            diagnostic(observation)
            diagnostic("RUN_GROUP RESIDUAL" if stray else "RUN_GROUP ABSENT")
            process.wait(timeout=10)
        finally:
            try:
                process.stdout.close()
            finally:
                reaped = reap_adopted()
                diagnostic("RUN_ADOPTED RESIDUAL" if reaped else "RUN_ADOPTED ABSENT")
                if reaped:
                    diagnostic("RUN_ADOPTED_COUNT ONE" if reaped == 1 else "RUN_ADOPTED_COUNT MULTIPLE")
    require(not stray and reaped == 0)
    diagnostic("RUN_STAGE cleanup SUCCESS")
    temp_empty = not list(runtime_tmp.iterdir())
    diagnostic("RUN_SCRATCH_TMP EMPTY" if temp_empty else "RUN_SCRATCH_TMP NONEMPTY")
    dir_empty = not list(runtime_dir.iterdir())
    diagnostic("RUN_SCRATCH_CWD EMPTY" if dir_empty else "RUN_SCRATCH_CWD NONEMPTY")
    require(temp_empty and dir_empty)
    diagnostic("RUN_STAGE scratch SUCCESS")
    if status == 0 and raw == b"Synthetic encrypted restart-policy probe passed.\n":
        print("PROCESS_PROBE_RESULT PASS")
        return
    for stage in ("bundle", "prepared", "reserved", "claimed"):
        if raw == f"Synthetic encrypted restart-policy probe failed at {stage}.\n".encode("ascii"):
            print(f"PROCESS_PROBE_RESULT FAILED_STAGE {stage}")
            raise ValueError("synthetic restart fixture failed")
    diagnostic("RUN_CLASSIFICATION UNEXPECTED")
    raise ValueError("synthetic restart fixture unexpected failure")


# Only fixed known analyzer identifiers can leave the disposable directory.
# The source is exact pinned synthetic code, but never print raw messages.
CODES = {
    "UNNECESSARY_IMPORT", "UNUSED_IMPORT", "UNNECESSARY_NON_NULL_ASSERTION",
    "INVALID_ASSIGNMENT", "ARGUMENT_TYPE_NOT_ASSIGNABLE", "RETURN_OF_INVALID_TYPE",
    "RETURN_OF_INVALID_TYPE_FROM_CLOSURE", "UNDEFINED_METHOD", "UNDEFINED_GETTER",
    "UNDEFINED_IDENTIFIER", "UNDEFINED_CLASS", "UNDEFINED_NAMED_PARAMETER",
    "NOT_ENOUGH_POSITIONAL_ARGUMENTS", "EXTRA_POSITIONAL_ARGUMENTS",
    "MISSING_REQUIRED_ARGUMENT", "MISSING_OVERRIDE_OF_MUST_BE_OVERRIDDEN",
    "NON_ABSTRACT_CLASS_INHERITS_ABSTRACT_MEMBER", "INVALID_OVERRIDE",
    "UNCHECKED_USE_OF_NULLABLE_VALUE", "DEPRECATED_MEMBER_USE",
    "DEPRECATED_MEMBER_USE_FROM_SAME_PACKAGE", "DEAD_CODE", "UNUSED_LOCAL_VARIABLE",
    "UNUSED_ELEMENT", "UNNECESSARY_CAST", "URI_DOES_NOT_EXIST",
    "EXPECTED_TOKEN", "MISSING_IDENTIFIER", "UNDEFINED_FUNCTION",
    "CONST_WITH_NON_CONST", "TYPE_ARGUMENT_NOT_MATCHING_BOUNDS",
    "INVALID_USE_OF_PROTECTED_MEMBER", "INVALID_USE_OF_VISIBLE_FOR_TESTING_MEMBER",
}
SEVERITIES = {"ERROR", "WARNING", "INFO"}


def sanitize(raw, package):
    require(raw.is_file() and not raw.is_symlink() and raw.stat().st_size <= 65536)
    lines = raw.read_text(encoding="utf-8").splitlines()
    require(len(lines) <= 256)
    allowed = {}
    for relative, label in (("bin/probe.dart", "qualified-probe"),
                            ("bin/restart_probe.dart", "restart-probe")):
        source = package / relative
        require(source.is_file() and not source.is_symlink() and source.stat().st_size <= 65536)
        max_line = len(source.read_text(encoding="utf-8").splitlines())
        require(1 <= max_line <= 2000)
        allowed[str(source.resolve(strict=True))] = (label, max_line)
    known = []
    unknown = 0
    for line in lines:
        parts = line.split("|", 7)
        if len(parts) != 8:
            unknown += 1
            continue
        severity, _, code, filename, row, _, _, _ = parts
        if (severity not in SEVERITIES or code not in CODES or filename not in allowed
                or not row.isascii() or not row.isdecimal() or len(row) > 4):
            unknown += 1
            continue
        label, max_line = allowed[filename]
        if not 1 <= int(row) <= max_line:
            unknown += 1
            continue
        known.append((severity, code, label, int(row)))
    for severity, code, label, row in known:
        print(f"ANALYZER_DIAGNOSTIC {severity} {code} SOURCE {label} LINE {row}")
    print(f"ANALYZER_DIAGNOSTIC_COUNTS KNOWN {len(known)} UNKNOWN {unknown}")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="mode", required=True)
    verify_cmd = sub.add_parser("verify")
    verify_cmd.add_argument("--control", type=Path, required=True)
    verify_cmd.add_argument("--candidate", type=Path, required=True)
    sub.add_parser("verify-v4")
    bundle_cmd = sub.add_parser("bundle")
    bundle_cmd.add_argument("--output", type=Path, required=True)
    bundle_cmd.add_argument("--runtime", type=Path, required=True)
    run_cmd = sub.add_parser("run")
    run_cmd.add_argument("--output", type=Path, required=True)
    run_cmd.add_argument("--runtime-dir", type=Path, required=True)
    run_cmd.add_argument("--runtime-home", type=Path, required=True)
    run_cmd.add_argument("--runtime-tmp", type=Path, required=True)
    run_cmd.add_argument("--supervisor", type=Path, required=True)
    sanitize_cmd = sub.add_parser("sanitize")
    sanitize_cmd.add_argument("--raw", type=Path, required=True)
    sanitize_cmd.add_argument("--package", type=Path, required=True)
    args = parser.parse_args()
    if args.mode == "verify":
        verify(args.control, args.candidate)
        print("Literal host-only QA candidate and trigger verified.")
    elif args.mode == "verify-v4":
        verify_v4()
    elif args.mode == "bundle":
        check_bundle(args.output, args.runtime)
    elif args.mode == "run":
        run_probe(args.output, args.runtime_dir, args.runtime_home, args.runtime_tmp, args.supervisor)
    else:
        sanitize(args.raw, args.package)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.exit("Host-only guard failed; no qualification claim.")
