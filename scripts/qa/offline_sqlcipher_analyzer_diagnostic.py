"""One-use exact synthetic analyzer diagnostic only."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

BASE = 'b9db0f7a7b6505319f483aee04d43c0e7a6c6a2f'
CANDIDATE = 'f7a61820fa79b2aa1925742d229796698e7268d5'
TREE = '0b0051d4ebc80b04557a4c782ae2bfdd76d5ecee'
MANIFEST = '.github/qa/offline-sqlcipher-analyzer-diagnostic.json'
CONTROL_PATHS = [".github/workflows/offline-sqlcipher-analyzer-diagnostic.yml","scripts/qa/offline_sqlcipher_analyzer_diagnostic.py"]
PINS = {"qa/offline_sqlcipher_host_probe/README.md":"7e74bc61fd9b40c77037b6cc81009fb976fe9cbe","qa/offline_sqlcipher_host_probe/bin/probe.dart":"8fe4c341440db5d3a8122251316a700f7a6a458e","qa/offline_sqlcipher_host_probe/pubspec.lock":"516d116b860df35253d0951fa3937765a3533af5","qa/offline_sqlcipher_host_probe/pubspec.yaml":"32d8c392372b1066ee6f95a9c0bfb6426af7ec46"}
MANIFEST_BYTES = "{\"version\":1,\"base\":\"b9db0f7a7b6505319f483aee04d43c0e7a6c6a2f\",\"candidate\":\"f7a61820fa79b2aa1925742d229796698e7268d5\",\"tree\":\"0b0051d4ebc80b04557a4c782ae2bfdd76d5ecee\",\"paths\":[\"qa/offline_sqlcipher_host_probe/README.md\",\"qa/offline_sqlcipher_host_probe/bin/probe.dart\",\"qa/offline_sqlcipher_host_probe/pubspec.lock\",\"qa/offline_sqlcipher_host_probe/pubspec.yaml\"],\"lockSha256\":\"7eb7abb2a3b16099e122adea869a5586185b0b46e3c0a012fb36e6b1de3c3c51\",\"failedRun\":51629936934,\"failedJob\":159586501675}\n".encode("ascii")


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
    for path, pin in PINS.items():
        row = git(source, "ls-tree", CANDIDATE, "--", path).decode("ascii")
        require(row == f"100644 blob {pin}\t{path}\n")
        file = source / path
        require(file.is_file() and not file.is_symlink())
        require(git(source, "hash-object", "--no-filters", path).decode("ascii").strip() == pin)
    require(not git(control, "status", "--porcelain", "--untracked-files=all"))
    require(not git(source, "status", "--porcelain", "--untracked-files=all"))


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


def sanitize(raw, source):
    require(raw.is_file() and not raw.is_symlink() and source.is_file() and not source.is_symlink())
    require(raw.stat().st_size <= 65536 and source.stat().st_size <= 65536)
    lines = raw.read_text(encoding="utf-8").splitlines()
    require(len(lines) <= 256)
    max_line = len(source.read_text(encoding="utf-8").splitlines())
    require(1 <= max_line <= 2000)
    wanted = str(source.resolve(strict=True))
    known = []
    unknown = 0
    for line in lines:
        # Dart 3.14 machine output: severity|type|code|absolute file|
        # line|column|length|message; split at most seven times, and only
        # accept the exact fixed source path, never decode arbitrary fields.
        parts = line.split("|", 7)
        if len(parts) != 8:
            unknown += 1
            continue
        severity, _, code, filename, row, _, _, _ = parts
        if (severity not in SEVERITIES or code not in CODES or filename != wanted
                or not row.isascii() or not row.isdecimal() or len(row) > 4
                or not 1 <= int(row) <= max_line):
            unknown += 1
            continue
        known.append((severity, code, int(row)))
    for severity, code, row in known:
        print(f"ANALYZER_DIAGNOSTIC {severity} {code} LINE {row}")
    print(f"ANALYZER_DIAGNOSTIC_COUNTS KNOWN {len(known)} UNKNOWN {unknown}")
    return len(known) + unknown


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="mode", required=True)
    verify_cmd = sub.add_parser("verify")
    verify_cmd.add_argument("--control", type=Path, required=True)
    verify_cmd.add_argument("--candidate", type=Path, required=True)
    sanitize_cmd = sub.add_parser("sanitize")
    sanitize_cmd.add_argument("--raw", type=Path, required=True)
    sanitize_cmd.add_argument("--source", type=Path, required=True)
    args = parser.parse_args()
    if args.mode == "verify":
        verify(args.control, args.candidate)
        print("Literal analyzer-only diagnostic candidate and trigger verified.")
    else:
        sanitize(args.raw, args.source)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError, KeyError):
        sys.exit("Analyzer-only guard rejected; no diagnostic detail or qualification.")
