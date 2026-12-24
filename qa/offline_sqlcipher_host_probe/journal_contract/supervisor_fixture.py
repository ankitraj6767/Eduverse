"""QA-only external process supervisor for the exact synthetic SQLCipher fixture."""
import argparse
import hmac
import os
from pathlib import Path
import selectors
import shutil
import signal
import stat
import subprocess
import tempfile
import time


TIMEOUT = 20
MAX_FRAME = 1076
MAX_OUTPUT = 128
MODES = {"reserve-before": 0, "reserve-after": 1, "reserve-normal": 2,
         "claim-before": 3, "claim-after": 4, "claim-normal": 5, "claim-hold": 6}
COMMANDS = {"--initialize", "--verify-prepared", "--verify-reserved",
            "--verify-claimed", "--worker"}
EVENTS = {b"PRECOMMIT", b"COMMITTED_NO_ACK", b"ACK_RESERVE", b"ACK_CLAIM",
          b"BUSY", b"REJECTED", b"ACK_STATE", b"FAIL"}


def require(condition):
    if not condition:
        raise RuntimeError("synthetic supervisor invariant failed")


def wipe(value):
    value[:] = b"\x00" * len(value)


def fresh(length):
    value = bytearray(length)
    try:
        # Direct read into a mutable short-lived fixture buffer; no file output.
        with open("/dev/urandom", "rb", buffering=0) as source:
            require(source.readinto(value) == length)
        return value
    except BaseException:
        wipe(value)
        raise


def private_dir(path):
    require(path.is_dir() and not path.is_symlink() and path.resolve(strict=True) == path)
    require(stat.S_IMODE(path.stat().st_mode) & 0o077 == 0)


def frame(mode, key, tag, file, runtime_tmp):
    require(mode in MODES and len(key) == 32 and len(tag) == 16)
    require(file.name == "journal.db" and file.parent.parent == runtime_tmp)
    private_dir(file.parent)
    path = str(file).encode("utf-8", errors="strict")
    require(1 <= len(path) <= 1024)
    result = bytearray(52 + len(path))
    try:
        result[0] = 1
        result[1] = MODES[mode]
        result[2:4] = len(path).to_bytes(2, "big")
        result[4:36] = key
        result[36:52] = tag
        result[52:] = path
        return result
    except BaseException:
        wipe(result)
        raise


class Child:
    def __init__(self, program, command, mode, key, tag, file, runtime_tmp):
        require(command in COMMANDS)
        require(command == "--worker" or mode == "reserve-normal")
        self.buffer = bytearray()
        self.total = 0
        self.process = None
        packet = frame(mode, key, tag, file, runtime_tmp)
        try:
            # Direct child in the outer guard's dedicated session/group. No
            # shell, detached mode, credentials, paths or keys on the command line.
            # The only path argument is the already hash-verified executable.
            self.process = subprocess.Popen(
                [str(program), command], stdin=subprocess.PIPE,
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0,
                env={"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8",
                     "TMPDIR": str(runtime_tmp)}, close_fds=True)
            require(os.getpgid(self.process.pid) == os.getpgrp())
            # Packet is smaller than Linux PIPE_BUF, fresh empty blocking pipe.
            require(len(packet) <= MAX_FRAME)
            require(self.process.stdin.write(packet) == len(packet))
            self.process.stdin.close()
        except BaseException:
            self.cleanup()
            raise
        finally:
            wipe(packet)

    def _chunk(self, deadline):
        remaining = deadline - time.monotonic()
        require(remaining > 0)
        with selectors.DefaultSelector() as selector:
            selector.register(self.process.stdout, selectors.EVENT_READ)
            require(selector.select(remaining))
            chunk = os.read(self.process.stdout.fileno(), MAX_OUTPUT + 1)
        self.total += len(chunk)
        require(self.total <= MAX_OUTPUT)
        return chunk

    def event(self):
        deadline = time.monotonic() + TIMEOUT
        while True:
            index = self.buffer.find(b"\n")
            if index >= 0:
                event = bytes(self.buffer[:index])
                del self.buffer[:index + 1]
                require(event in EVENTS)
                return event
            chunk = self._chunk(deadline)
            require(chunk)
            self.buffer.extend(chunk)

    def finish(self, killed=False):
        if killed:
            require(self.process.poll() is None)
            self.process.kill()
        status = self.process.wait(timeout=TIMEOUT)
        require(status == (-signal.SIGKILL if killed else 0))
        require(not self.buffer and not self._chunk(time.monotonic() + TIMEOUT))

    def release(self):
        require(self.process.poll() is None)
        self.process.send_signal(signal.SIGUSR1)

    def cleanup(self):
        if self.process is None:
            return
        try:
            if self.process.stdin is not None:
                self.process.stdin.close()
        finally:
            try:
                if self.process.poll() is None:
                    self.process.kill()
                self.process.wait(timeout=TIMEOUT)
            finally:
                if self.process.stdout is not None:
                    self.process.stdout.close()
                wipe(self.buffer)


class LiveRight:
    def __init__(self, tag):
        self.tag = bytearray(tag)
        self.used = False

    def take(self):
        if self.used:
            return False
        self.used = True
        return True

    def clear(self):
        wipe(self.tag)


class MockEndpoint:
    def __init__(self):
        self.sends = self.records = self.observations = 0

    def dispatch(self, right, exact_tag):
        if right is None or not right.take():
            return False
        if not hmac.compare_digest(right.tag, exact_tag):
            return False
        self.sends += 1
        require(self.sends == 1)
        self.records += 1
        return True

    def observe(self, exact_tag, original_tag):
        self.observations += 1
        return hmac.compare_digest(exact_tag, original_tag) and self.records == 1


class Case:
    def __init__(self, program, runtime_tmp):
        self.program = program
        self.runtime_tmp = runtime_tmp
        self.scratch = None
        self.key = self.tag = None
        self.rights = []
        self.started_children = 0

    def initialize(self):
        self.scratch = Path(tempfile.mkdtemp(prefix="eduverse-journal-probe-",
                                             dir=self.runtime_tmp))
        private_dir(self.scratch)
        self.file = self.scratch / "journal.db"
        self.key = fresh(32)
        self.tag = fresh(16)
        self.run("--initialize", "reserve-normal", b"ACK_STATE")

    def child(self, command, mode):
        require(self.started_children < 8)
        self.started_children += 1
        return Child(self.program, command, mode, self.key, self.tag, self.file,
                     self.runtime_tmp)

    def run(self, command, mode, event, killed=False):
        child = self.child(command, mode)
        try:
            require(child.event() == event)
            child.finish(killed=killed)
        finally:
            child.cleanup()

    def verify(self, phase):
        require(phase in ("prepared", "reserved", "claimed"))
        self.run("--verify-" + phase, "reserve-normal", b"ACK_STATE")

    def reserve(self):
        self.run("--worker", "reserve-normal", b"ACK_RESERVE")
        self.verify("reserved")
        return self.right()

    def right(self):
        result = LiveRight(self.tag)
        self.rights.append(result)
        return result

    def cleanup(self):
        try:
            for right in self.rights:
                right.clear()
            if self.key is not None:
                wipe(self.key)
            if self.tag is not None:
                wipe(self.tag)
        finally:
            if self.scratch is not None:
                shutil.rmtree(self.scratch)
                require(not os.path.lexists(self.scratch))


def crash_case(program, runtime_tmp, mode):
    case = Case(program, runtime_tmp)
    endpoint = MockEndpoint()
    try:
        case.initialize()
        before = mode.endswith("-before")
        expected = b"PRECOMMIT" if before else b"COMMITTED_NO_ACK"
        if mode.startswith("reserve-"):
            case.run("--worker", mode, expected, killed=True)
            case.verify("prepared" if before else "reserved")
            if not before:
                case.run("--worker", "reserve-normal", b"REJECTED")
                case.verify("reserved")
            require(not endpoint.dispatch(None, case.tag)
                    and not endpoint.observe(case.tag, case.tag))
        else:
            ack = case.reserve()
            require(ack.take())
            case.run("--worker", mode, expected, killed=True)
            case.verify("reserved" if before else "claimed")
            if not before:
                case.run("--worker", "claim-normal", b"REJECTED")
                case.verify("claimed")
            require(not ack.take() and not endpoint.dispatch(None, case.tag)
                    and not endpoint.observe(case.tag, case.tag))
        require(endpoint.sends == 0 and endpoint.records == 0 and endpoint.observations == 1)
    finally:
        case.cleanup()


def competition(program, runtime_tmp):
    case = Case(program, runtime_tmp)
    first = None
    try:
        case.initialize()
        ack = case.reserve()
        require(ack.take())
        # The exact synthetic tag is deliberately shared between two direct
        # workers solely to test backend CAS and actual SQLITE_BUSY.
        first = case.child("--worker", "claim-hold")
        require(first.event() == b"PRECOMMIT")
        case.run("--worker", "claim-normal", b"BUSY")
        first.release()
        require(first.event() == b"ACK_CLAIM")
        first.finish()
        case.verify("claimed")
        case.run("--worker", "claim-normal", b"REJECTED")
        case.verify("claimed")
        endpoint, right = MockEndpoint(), case.right()
        require(endpoint.dispatch(right, case.tag))
        require(not endpoint.dispatch(right, case.tag)
                and endpoint.observe(case.tag, case.tag)
                and not endpoint.observe(b"wrong", case.tag)
                and endpoint.sends == 1 and endpoint.records == 1
                and endpoint.observations == 2)
    finally:
        try:
            if first is not None:
                first.cleanup()
        finally:
            case.cleanup()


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
                and program.name == "journal_probe" and program.parent.name == "bin"
                and program.parent.parent.name == "bundle")
        private_dir(runtime_tmp)
        require(not list(runtime_tmp.iterdir()))
        require(os.environ.get("TMPDIR") == str(runtime_tmp))
        require(os.getpid() == os.getpgrp())  # outer guard's own dedicated group leader
        for stage in ("reserve-before", "reserve-after", "claim-before", "claim-after"):
            crash_case(program, runtime_tmp, stage)
        stage = "competing-claim"
        competition(program, runtime_tmp)
        require(not list(runtime_tmp.iterdir()))
        print("Synthetic journal process-only probe passed.", flush=True)
        return 0
    except Exception:
        print(f"Synthetic journal process-only probe failed at {stage}.", flush=True)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
