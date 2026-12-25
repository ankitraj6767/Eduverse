"""QA-only target-native provenance and disposable dependency overlay preflight.

Never loads, builds or executes a SQLCipher target library. A separate reviewed
one-use host gate must obtain the exact public asset bytes and CLI archive.
"""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import resource
import stat
import struct
import subprocess
import sys
import tarfile


TAG = "sqlite3-3.9.4"
SOURCE = "953a51ba35a0144b47ca9715f5f3b8e4ea68ebd3"
SLSA = "https://slsa.dev/provenance/v1"
CYCLONEDX = "https://cyclonedx.org/bom"
CLI_ARCHIVE = "gh_2.108.0_linux_amd64.tar.gz"
CLI_DIGEST = "09e70fd99387e52be0194131aafbac111d3404970ccc0a936f77654bba5f691e"
CLI_MEMBER = "gh_2.108.0_linux_amd64/bin/gh"
MAX_EVIDENCE = 16 * 1024 * 1024

# Published release digests, not independently verified until the exact
# hosted verifier completes. Flutter release Android supports only these
# three ABIs. The iOS device target is distinct from ios_sim.
TARGETS = {
    "android-armeabi-v7a": (
        "libsqlcipher4.arm.android.so",
        "05a19f280abf1826efde2a2bf137ff96fc4d580a8ae069e2e6b6bad30ec9b020", 1, 40),
    "android-arm64-v8a": (
        "libsqlcipher4.arm64.android.so",
        "3bf44cf74b12b0fca8d03db67b8c9f1698cdc88f0459cc4543837669888fe44e", 2, 183),
    "android-x86_64": (
        "libsqlcipher4.x64.android.so",
        "a0754b0ea73603beb5361c90c4b91e5386cfec2244506e4da3c9a707b14dec12", 2, 62),
    "ios-device-arm64": (
        "libsqlcipher4.arm64.ios.dylib",
        "e5946fbb87eef722357928c488814e27f495f2d1ac2811e6763dae5f8a190652", 0, 0),
}

PRODUCT_PINS = {
    "pubspec.yaml": "abae1c342e05c9e14c8f65eaa7736f1086dbcf39",
    "pubspec.lock": "f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57",
}


def require(condition):
    if not condition:
        raise ValueError("target preflight policy rejected")


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result)
        result[key] = value
    return result


def private_directory(path):
    require(path.is_absolute() and path.is_dir() and not path.is_symlink()
            and path.resolve(strict=True) == path
            and stat.S_IMODE(path.stat().st_mode) & 0o077 == 0)


def bounded_file(path, limit):
    require(path.is_absolute() and path.is_file() and not path.is_symlink()
            and path.resolve(strict=True) == path
            and 0 < path.stat().st_size <= limit)
    data = path.read_bytes()
    require(0 < len(data) <= limit)
    return data


def verify_header(data, elf_class, elf_machine):
    if elf_class:
        require(len(data) >= 64 and data[:7] == b"\x7fELF" + bytes((elf_class, 1, 1)))
        require(struct.unpack_from("<HH", data, 16) == (3, elf_machine))
        return
    # Thin little-endian ARM64 Mach-O shared library; explicitly require
    # LC_BUILD_VERSION platform iOS device (2), not simulator or macOS.
    require(len(data) >= 32 and data[:4] == b"\xcf\xfa\xed\xfe")
    cpu, _, filetype, commands, command_bytes = struct.unpack_from("<IIIII", data, 4)
    require(cpu == 0x0100000C and filetype == 6 and 1 <= commands <= 1024)
    end = 32 + command_bytes
    require(32 < end <= len(data))
    offset = 32
    platforms = []
    for _ in range(commands):
        require(offset + 8 <= end)
        command, size = struct.unpack_from("<II", data, offset)
        require(size >= 8 and size % 8 == 0 and offset + size <= end)
        if command == 0x32:
            require(size >= 24)
            platform, _, _, tools = struct.unpack_from("<IIII", data, offset + 8)
            require(size == 24 + tools * 8)
            platforms.append(platform)
        offset += size
    require(offset == end and platforms == [2])


def verify_target_file(private, target):
    asset, digest, elf_class, elf_machine = TARGETS[target]
    file = private / asset
    data = bounded_file(file, 12000000)
    require(hashlib.sha256(data).hexdigest() == digest)
    verify_header(data, elf_class, elf_machine)
    return file


def cli_environment(private):
    return {
        "PATH": "/usr/bin:/bin", "HOME": str(private / "home"),
        "TMPDIR": str(private / "tmp"), "LANG": "C.UTF-8", "CI": "true",
        "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1",
        "GH_NO_EXTENSION_UPDATE_NOTIFIER": "1",
    }


def extract_cli(private):
    archive = private / CLI_ARCHIVE
    data = bounded_file(archive, 32000000)
    require(hashlib.sha256(data).hexdigest() == CLI_DIGEST)
    out = private / "gh"
    require(not os.path.lexists(out))
    # Extract only this known regular member from the already hash-pinned
    # archive, never unpack archive paths or follow links.
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as bundle:
        member = bundle.getmember(CLI_MEMBER)
        require(member.isfile() and 0 < member.size <= 128 * 1024 * 1024)
        with bundle.extractfile(member) as stream:
            payload = stream.read(member.size + 1)
        require(len(payload) == member.size)
    with out.open("xb") as stream:
        stream.write(payload)
    out.chmod(0o700)
    version = subprocess.run(
        [str(out), "--version"], env=cli_environment(private), cwd=private,
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=15, check=True,
    ).stdout
    require(0 < len(version) <= 1024)
    require(version.splitlines()[0].startswith(b"gh version 2.108.0 "))
    return out


def validate_bom(bom, asset, digest, target):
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
        require(refs[ref]["license"] == [{"expression": license_id}])
    matches = [row for row in rows if row.get("name") == asset]
    require(len(matches) == 1)
    binary = matches[0]
    ref = binary["bom-ref"]
    require(re.fullmatch(r"binary-[0-9]+", ref) is not None)
    require(binary["type"] == "library")
    require(binary["hashes"] == [{"alg": "SHA-256", "content": digest}])
    links = bom["dependencies"]
    require(isinstance(links, list) and 1 <= len(links) <= 256)
    dep_refs = {row["ref"]: row for row in links}
    require(len(dep_refs) == len(links))
    # The tagged upstream aggregate BOM includes OpenSSL metadata, but
    # generated Apple binary dependency links omit OpenSSL.
    require(target in TARGETS)
    expected_links = (["sqlcipher4"] if target == "ios-device-arm64"
                      else ["sqlcipher4", "openssl"])
    require(dep_refs[ref]["dependsOn"] == expected_links)


def validate_statement(result, kind, target):
    asset, digest, _, _ = TARGETS[target]
    require(isinstance(result, list) and 1 <= len(result) <= 30)
    for entry in result:
        verified = entry["verificationResult"]
        require(isinstance(verified["signature"]["certificate"], dict)
                and bool(verified["signature"]["certificate"]))
        require(isinstance(verified["verifiedTimestamps"], list)
                and bool(verified["verifiedTimestamps"]))
        statement = verified["statement"]
        require(statement["predicateType"] == kind)
        require(statement["_type"] == "https://in-toto.io/Statement/v1")
        subjects = statement["subject"]
        require(isinstance(subjects, list) and 1 <= len(subjects) <= 256)
        matches = [subject for subject in subjects
                   if subject["name"].split("/")[-1] == asset]
        require(len(matches) == 1 and matches[0]["name"] in (asset, "out/" + asset))
        require(matches[0]["digest"] == {"sha256": digest})
        predicate = statement["predicate"]
        require(isinstance(predicate, dict))
        if kind == CYCLONEDX:
            validate_bom(predicate, asset, digest, target)


def cap_evidence():
    resource.setrlimit(resource.RLIMIT_FSIZE, (MAX_EVIDENCE, MAX_EVIDENCE))
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


def verify_one(private, cli, token, target, kind):
    asset = verify_target_file(private, target)
    env = cli_environment(private)
    env["GH_TOKEN"] = token.decode("ascii")
    command = [str(cli), "attestation", "verify", str(asset),
               "--repo", "simolus3/sqlite3.dart", "--hostname", "github.com",
               "--signer-workflow", "simolus3/sqlite3.dart/.github/workflows/compile_sqlite.yml",
               "--source-ref", "refs/tags/" + TAG, "--source-digest", SOURCE,
               "--signer-digest", SOURCE,
               "--cert-oidc-issuer", "https://token.actions.githubusercontent.com",
               "--deny-self-hosted-runners", "--predicate-type", kind,
               "--limit", "30", "--format", "json"]
    evidence = private / "evidence.json"
    require(not os.path.lexists(evidence))
    try:
        with evidence.open("xb") as output:
            subprocess.run(command, env=env, cwd=private, stdin=subprocess.DEVNULL,
                           stdout=output, stderr=subprocess.DEVNULL,
                           timeout=90, check=True, preexec_fn=cap_evidence)
        data = bounded_file(evidence, MAX_EVIDENCE)
        result = json.loads(data.decode("utf-8"), object_pairs_hook=unique_object)
        validate_statement(result, kind, target)
    finally:
        evidence.unlink(missing_ok=True)
        require(not os.path.lexists(evidence))


def git_blob(data):
    return hashlib.sha1(f"blob {len(data)}\0".encode("ascii") + data).hexdigest()


def prepare_dependency_copy(private, repository):
    # Private pubspec/lock only, not app code, not real school data, and never
    # write inside the checked-out repository. No solver/build is run here.
    require(repository.is_absolute() and repository.is_dir()
            and not repository.is_symlink() and repository.resolve(strict=True) == repository)
    require(private != repository and repository not in private.parents
            and private not in repository.parents)
    original = repository / "apps" / "mobile"
    require(original.resolve(strict=True) == original)
    files = {name: bounded_file(original / name, 65536) for name in PRODUCT_PINS}
    require(all(git_blob(files[name]) == pin for name, pin in PRODUCT_PINS.items()))
    pubspec = files["pubspec.yaml"]
    require(pubspec.count(b"  crypto: 3.0.8\n") == 1 and b"\nhooks:\n" not in pubspec
            and b"\n  drift:" not in pubspec and b"\n  sqlite3:" not in pubspec
            and b"dependency_overrides:" not in pubspec)
    overlay = pubspec.replace(b"  crypto: 3.0.8\n",
                              b"  crypto: 3.0.8\n  drift: 2.36.0\n  sqlite3: 3.9.4\n")
    require(overlay.endswith(b"\n"))
    overlay += b"hooks:\n  user_defines:\n    sqlite3:\n      source: sqlcipher4\n"
    copy = private / "product-copy"
    require(not os.path.lexists(copy))
    copy.mkdir(mode=0o700)
    for name, content in (("pubspec.yaml", overlay), ("pubspec.lock", files["pubspec.lock"])):
        with (copy / name).open("xb") as stream:
            stream.write(content)
    require(all(git_blob(bounded_file(original / name, 65536)) == pin
                for name, pin in PRODUCT_PINS.items()))
    print("DISPOSABLE_PRODUCT_DEPENDENCY_INPUT_PREPARED not resolved or built.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--private", required=True, type=Path)
    parser.add_argument("--repository", required=True, type=Path)
    args = parser.parse_args()
    require(sys.platform == "linux" and os.uname().machine == "x86_64")
    os.umask(0o077)
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    private = args.private
    private_directory(private)
    private_directory(private / "home")
    private_directory(private / "tmp")
    require(not list((private / "home").iterdir()) and not list((private / "tmp").iterdir()))
    expected = {CLI_ARCHIVE, "home", "tmp"} | {row[0] for row in TARGETS.values()}
    require({entry.name for entry in private.iterdir()} == expected)
    # Verify every public binary digest and target header before executing even
    # the separately hash-pinned verification CLI. Target libraries never load.
    for target in TARGETS:
        verify_target_file(private, target)
    cli = extract_cli(private)
    token = sys.stdin.buffer.read(513)
    require(1 <= len(token) <= 512 and re.fullmatch(rb"[A-Za-z0-9_.-]+", token))
    for target in TARGETS:
        for kind in (SLSA, CYCLONEDX):
            verify_one(private, cli, token, target, kind)
        print("TARGET_ATTESTATION_VERIFIED " + target)
    del token
    prepare_dependency_copy(private, args.repository)
    print("Target provenance only. No target library executed, product build, device or offline claim.")


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.exit("Target preflight rejected; no target qualification claim.")
