"""QA-only cross-process encrypted restart/refusal harness. No product import."""
import argparse
import hashlib
import os
from pathlib import Path
import selectors
import shutil
import stat
import subprocess
import tempfile
import time


TIMEOUT = 20
MAX_FRAME = 1067
MAX_OUTPUT = 128
MAX_CHILDREN = 48
COMMANDS = {"--prepare", "--read", "--fixture-reserve", "--fixture-claim",
            "--fixture-purge", "--fixture-observe"}
EVENTS = {b"PREPARED_CREATED\n", b"PREPARED_AVAILABLE\n", b"DENIED\n",
          b"FIXTURE_CHANGED\n", b"REJECTED\n", b"VERIFY_ONLY\n", b"TOMBSTONE\n"}


def require(condition):
    if not condition:
        raise RuntimeError("synthetic restart invariant failed")


def wipe(value):
    value[:] = b"\x00" * len(value)


def fresh_key():
    key = bytearray(32)
    try:
        with open("/dev/urandom", "rb", buffering=0) as source:
            require(source.readinto(key) == len(key))
        return key
    except BaseException:
        wipe(key)
        raise


def private_dir(path):
    require(path.is_dir() and not path.is_symlink() and path.resolve(strict=True) == path)
    require(stat.S_IMODE(path.stat().st_mode) & 0o077 == 0)


def frame(file, key, *, auth=True, lineage=True, boot=0, scope=0, tick=10):
    require(len(key) == 32 and auth in (True, False) and lineage in (True, False))
    require(boot in (0, 1) and 0 <= scope <= 6 and 0 <= tick <= 0xffffffff)
    require(file.name == "restart.db")
    private_dir(file.parent)
    path = str(file).encode("utf-8", errors="strict")
    require(1 <= len(path) <= 1024)
    packet = bytearray(43 + len(path))
    try:
        packet[:5] = bytes((1, int(auth), int(lineage), boot, scope))
        packet[5:7] = len(path).to_bytes(2, "big")
        packet[7:11] = tick.to_bytes(4, "big")
        packet[11:43] = key
        packet[43:] = path
        return packet
    except BaseException:
        wipe(packet)
        raise


def file_digest(file):
    require(file.is_file() and not file.is_symlink() and file.resolve(strict=True) == file)
    require(stat.S_IMODE(file.stat().st_mode) & 0o077 == 0)
    require(0 < file.stat().st_size <= 12000000)
    ciphertext = file.read_bytes()
    for sentinel in (b"synthetic-restart-draft-opaque", b"synthetic-peer-draft-opaque",
                     b"synthetic-restart-op", b"SQLite format 3"):
        require(sentinel not in ciphertext)
    require(list(file.parent.iterdir()) == [file])  # no residual sidecar after close
    return hashlib.sha256(ciphertext).digest()


class Harness:
    def __init__(self, program, runtime_tmp):
        self.program = program
        self.runtime_tmp = runtime_tmp
        self.started = 0

    def call(self, command, file, key, expected, **context):
        require(command in COMMANDS and expected in EVENTS and self.started < MAX_CHILDREN)
        self.started += 1
        packet = frame(file, key, **context)
        process = None
        output = bytearray()
        try:
            # No shell, no detached children, no credentials or key/path in
            # worker argv; only exact AOT program and fixed fixture marker.
            process = subprocess.Popen(
                [str(self.program), command], stdin=subprocess.PIPE,
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0,
                env={"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8",
                     "TMPDIR": str(self.runtime_tmp)}, close_fds=True)
            require(os.getpgid(process.pid) == os.getpgrp())
            require(len(packet) <= MAX_FRAME and process.stdin.write(packet) == len(packet))
            process.stdin.close()
            deadline = time.monotonic() + TIMEOUT
            with selectors.DefaultSelector() as selector:
                selector.register(process.stdout, selectors.EVENT_READ)
                while True:
                    remaining = deadline - time.monotonic()
                    require(remaining > 0 and selector.select(remaining))
                    chunk = os.read(process.stdout.fileno(), MAX_OUTPUT + 1)
                    if not chunk:
                        break
                    require(len(output) + len(chunk) <= MAX_OUTPUT)
                    output.extend(chunk)
            remaining = deadline - time.monotonic()
            require(remaining > 0 and process.wait(timeout=remaining) == 0)
            require(output == expected)
        finally:
            try:
                if process is not None:
                    try:
                        if process.stdin is not None:
                            process.stdin.close()
                    finally:
                        try:
                            if process.poll() is None:
                                process.kill()
                            process.wait(timeout=TIMEOUT)
                        finally:
                            if process.stdout is not None:
                                process.stdout.close()
            finally:
                wipe(packet)
                wipe(output)

    def read_unchanged(self, file, key, expected, *, command="--read", **context):
        before = file_digest(file)
        self.call(command, file, key, expected, **context)
        require(file_digest(file) == before)


def with_fixture(harness, exercise):
    scratch = Path(tempfile.mkdtemp(prefix="eduverse-restart-", dir=harness.runtime_tmp))
    key = None
    try:
        private_dir(scratch)
        file = scratch / "restart.db"
        key = fresh_key()
        harness.call("--prepare", file, key, b"PREPARED_CREATED\n")
        # First one-shot process has exited and been directly reaped before
        # any subsequent independent coordinator invocation.
        file_digest(file)
        exercise(harness, file, key)
    finally:
        try:
            if key is not None:
                wipe(key)
        finally:
            shutil.rmtree(scratch)
            require(not os.path.lexists(scratch))


def prepared(harness, file, key):
    harness.read_unchanged(file, key, b"PREPARED_AVAILABLE\n")
    for variant in range(1, 7):
        harness.read_unchanged(file, key, b"DENIED\n", scope=variant)
    harness.read_unchanged(file, key, b"DENIED\n", boot=1)
    harness.read_unchanged(file, key, b"DENIED\n", auth=False)
    harness.read_unchanged(file, key, b"DENIED\n", lineage=False)
    harness.read_unchanged(file, key, b"DENIED\n", tick=9)
    harness.read_unchanged(file, key, b"DENIED\n", tick=100)
    wrong = bytearray(key)
    try:
        wrong[0] ^= 1
        harness.read_unchanged(file, wrong, b"DENIED\n")
    finally:
        wipe(wrong)
    harness.read_unchanged(file, key, b"PREPARED_AVAILABLE\n", tick=99)


def tombstone(harness, file, key, *, claimed):
    harness.call("--fixture-reserve", file, key, b"FIXTURE_CHANGED\n")
    if claimed:
        harness.call("--fixture-claim", file, key, b"FIXTURE_CHANGED\n")
    # Fresh independent coordinator never gets a payload or dispatch right.
    harness.read_unchanged(file, key, b"VERIFY_ONLY\n")
    harness.read_unchanged(file, key, b"DENIED\n", lineage=False)
    harness.read_unchanged(file, key, b"REJECTED\n", command="--fixture-reserve")
    harness.call("--fixture-purge", file, key, b"FIXTURE_CHANGED\n")
    harness.read_unchanged(file, key, b"TOMBSTONE\n", command="--fixture-observe")
    harness.read_unchanged(file, key, b"VERIFY_ONLY\n")
    harness.read_unchanged(file, key, b"REJECTED\n", command="--fixture-reserve")
    harness.read_unchanged(file, key, b"REJECTED\n", command="--fixture-claim")
    harness.read_unchanged(file, key, b"REJECTED\n", command="--fixture-purge")
    harness.read_unchanged(file, key, b"TOMBSTONE\n", command="--fixture-observe")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--program", required=True, type=Path)
    parser.add_argument("--runtime-tmp", required=True, type=Path)
    args = parser.parse_args()
    stage = "bundle"
    try:
        program, runtime_tmp = args.program, args.runtime_tmp
        require(program.is_file() and not program.is_symlink()
                and program.resolve(strict=True) == program
                and program.name == "restart_probe" and program.parent.name == "bin"
                and program.parent.parent.name == "bundle")
        private_dir(runtime_tmp)
        require(not list(runtime_tmp.iterdir()))
        require(os.environ.get("TMPDIR") == str(runtime_tmp))
        require(os.getpid() == os.getpgrp())  # strict external gate's group leader
        harness = Harness(program, runtime_tmp)
        stage = "prepared"
        with_fixture(harness, prepared)
        stage = "reserved"
        with_fixture(harness, lambda h,f,k: tombstone(h,f,k,claimed=False))
        stage = "claimed"
        with_fixture(harness, lambda h,f,k: tombstone(h,f,k,claimed=True))
        require(not list(runtime_tmp.iterdir()))
        print("Synthetic encrypted restart-policy probe passed.", flush=True)
        return 0
    except Exception:
        print(f"Synthetic encrypted restart-policy probe failed at {stage}.", flush=True)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
