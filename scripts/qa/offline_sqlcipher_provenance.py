"""Verification-only guard for upstream native artifact attestations."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

BASE = "93609f4672b879f3b156ea2875749ae0ffceb4d4"
MANIFEST = ".github/qa/offline-sqlcipher-provenance.json"
CONTROL = [".github/workflows/offline-sqlcipher-provenance.yml", "scripts/qa/offline_sqlcipher_provenance.py"]
MANIFEST_BYTES = "{\"version\":1,\"base\":\"93609f4672b879f3b156ea2875749ae0ffceb4d4\",\"upstream\":\"simolus3/sqlite3.dart\",\"tag\":\"sqlite3-3.9.4\",\"commit\":\"953a51ba35a0144b47ca9715f5f3b8e4ea68ebd3\",\"asset\":\"libsqlcipher4.x64.linux.so\",\"sha256\":\"c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f\"}\n".encode("ascii")
ASSET = "libsqlcipher4.x64.linux.so"
DIGEST = "c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f"
SLSA = "https://slsa.dev/provenance/v1"
CYCLONEDX = "https://cyclonedx.org/bom"


def require(value):
    if not value:
        raise ValueError("verification policy rejected")


def git(root, *args):
    return subprocess.check_output(
        ["/usr/bin/git", "-C", str(root), *args], stderr=subprocess.DEVNULL,
        env={"PATH": "/usr/bin:/bin", "LANG": "C", "GIT_CONFIG_NOSYSTEM": "1",
             "GIT_CONFIG_GLOBAL": "/dev/null"},
    )


def additions(root, parent, child):
    parts = git(root, "diff-tree", "--no-commit-id", "--name-status", "-r",
                "--no-renames", "-z", parent, child).decode("utf-8").split("\x00")
    require(parts[-1] == "" and len(parts) % 2 == 1)
    pairs = list(zip(parts[0:-1:2], parts[1:-1:2]))
    require(all(status == "A" for status, _ in pairs))
    return sorted(path for _, path in pairs)


def guard(root):
    head = git(root, "rev-parse", "HEAD").decode("ascii").strip()
    parent = git(root, "rev-parse", "HEAD^").decode("ascii").strip()
    for child, expected in ((head, parent), (parent, BASE)):
        require(git(root, "rev-list", "--parents", "-n", "1", child)
                .decode("ascii").split() == [child, expected])
    require(additions(root, BASE, parent) == CONTROL)
    require(additions(root, parent, head) == [MANIFEST])
    require(git(root, "show", f"{head}:{MANIFEST}") == MANIFEST_BYTES)
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
    require(event["before"] == parent and event["after"] == head)
    require(event["ref"] == "refs/heads/main")
    require(event["repository"]["full_name"] == "ankitraj6767/Eduverse")
    require(all(event[key] is False for key in ("created", "deleted", "forced")))
    require(os.environ.get("GITHUB_RUN_ATTEMPT") == "1")
    require(not git(root, "status", "--porcelain", "--untracked-files=all"))


def unique_object(pairs):
    result = {}
    for k, v in pairs:
        require(k not in result)
        result[k] = v
    return result


def matching_statement(result, expected):
    require(isinstance(result, list) and 1 <= len(result) <= 30)
    for entry in result:
        verified = entry["verificationResult"]
        require(isinstance(verified["signature"]["certificate"], dict)
                and bool(verified["signature"]["certificate"]))
        require(isinstance(verified["verifiedTimestamps"], list)
                and bool(verified["verifiedTimestamps"]))
        statement = verified["statement"]
        require(statement["predicateType"] == expected)
        require(statement["_type"] == "https://in-toto.io/Statement/v1")
        subjects = statement["subject"]
        require(isinstance(subjects, list) and 1 <= len(subjects) <= 256)
        matches = [subject for subject in subjects
                   if subject["name"].split("/")[-1] == ASSET]
        require(len(matches) == 1 and matches[0]["name"] in (ASSET, "out/" + ASSET))
        require(matches[0]["digest"] == {"sha256": DIGEST})
        predicate = statement["predicate"]
        require(isinstance(predicate, dict))
        if expected == CYCLONEDX:
            validate_bom(predicate)


def validate_bom(bom):
    require(bom["bomFormat"] == "CycloneDX" and bom["specVersion"] == "1.7")
    package = bom["metadata"]["component"]
    require(package["name"] == "sqlite3" and package["version"] == "3.9.4"
            and package["bom-ref"] == "pkg-sqlite3" and package["type"] == "library")
    rows = bom["components"]
    require(isinstance(rows, list) and 3 <= len(rows) <= 256)
    refs = {row["bom-ref"]: row for row in rows}
    require(len(refs) == len(rows))
    for ref, version, license_id in (("sqlcipher4", "4.22.0", "BSD-3-Clause"),
                                     ("openssl", "4.1.1", "Apache-2.0")):
        require(refs[ref]["version"] == version)
        # Exact tagged generator emits singular license for these components.
        require(refs[ref]["license"] == [{"expression": license_id}])
    binaries = [row for row in rows if row.get("name") == ASSET]
    require(len(binaries) == 1)
    binary = binaries[0]
    ref = binary["bom-ref"]
    require(re.fullmatch(r"binary-[0-9]+", ref) is not None)
    require(binary["type"] == "library")
    require(binary["hashes"] == [{"alg": "SHA-256", "content": DIGEST}])
    links = bom["dependencies"]
    require(isinstance(links, list) and 1 <= len(links) <= 256)
    dep_refs = {row["ref"]: row for row in links}
    require(len(dep_refs) == len(links))
    require(dep_refs[ref]["dependsOn"] == ["sqlcipher4", "openssl"])


def verify_files(slsa, bom):
    for path, kind in ((slsa, SLSA), (bom, CYCLONEDX)):
        require(path.is_file() and not path.is_symlink()
                and 0 < path.stat().st_size <= 16 * 1024 * 1024)
        data = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_object)
        matching_statement(data, kind)


def launch(private, kind):
    require(kind in (SLSA, CYCLONEDX))
    require(private.is_absolute() and private.is_dir() and not private.is_symlink())
    executable = private / "gh"
    asset = private / ASSET
    for path in (executable, asset):
        require(path.is_file() and not path.is_symlink())
    # The token travels on stdin from a shell builtin, never in a process
    # argument or parent environment. Only this exact CLI gets it in env.
    token = sys.stdin.buffer.read(513)
    require(1 <= len(token) <= 512 and re.fullmatch(rb"[A-Za-z0-9_.-]+", token))
    env = {
        "PATH": "/usr/bin:/bin", "HOME": str(private / "home"),
        "TMPDIR": str(private / "tmp"), "LANG": "C.UTF-8", "CI": "true",
        "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1",
        "GH_NO_EXTENSION_UPDATE_NOTIFIER": "1", "GH_TOKEN": token.decode("ascii"),
    }
    command = [str(executable), "attestation", "verify", str(asset),
               "--repo", "simolus3/sqlite3.dart", "--hostname", "github.com",
               "--signer-workflow", "simolus3/sqlite3.dart/.github/workflows/compile_sqlite.yml",
               "--source-ref", "refs/tags/sqlite3-3.9.4",
               "--source-digest", "953a51ba35a0144b47ca9715f5f3b8e4ea68ebd3",
               "--signer-digest", "953a51ba35a0144b47ca9715f5f3b8e4ea68ebd3",
               "--cert-oidc-issuer", "https://token.actions.githubusercontent.com",
               "--deny-self-hosted-runners", "--predicate-type", kind,
               "--limit", "30", "--format", "json"]
    os.execve(str(executable), command, env)


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="mode", required=True)
    g = sub.add_parser("guard")
    g.add_argument("--control", type=Path, required=True)
    v = sub.add_parser("validate")
    v.add_argument("--slsa", type=Path, required=True)
    v.add_argument("--bom", type=Path, required=True)
    launch_cmd = sub.add_parser("launch")
    launch_cmd.add_argument("--private", type=Path, required=True)
    launch_cmd.add_argument("--kind", choices=(SLSA, CYCLONEDX), required=True)
    args = parser.parse_args()
    if args.mode == "guard":
        guard(args.control)
        print("Literal verification-only trigger confirmed.")
    elif args.mode == "launch":
        launch(args.private, args.kind)
    else:
        verify_files(args.slsa, args.bom)
        print("VERIFIED upstream public SLSA and CycloneDX statements for SHA256 " + DIGEST)
        print("SIGNED_SBOM sqlite3 3.9.4; sqlcipher4 4.22.0 BSD-3-Clause; openssl 4.1.1 Apache-2.0")
        print("SIGNED_SBOM exact Linux x64 binary digest and dependency graph verified; no execution.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, TypeError, AttributeError, OSError, subprocess.SubprocessError, KeyError):
        sys.exit("Verification-only guard rejected; no provenance claim.")
