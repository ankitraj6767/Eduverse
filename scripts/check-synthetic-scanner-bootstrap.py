#!/usr/bin/env python3
"""One-shot private hosted bootstrap; never supplies a scan target to Grype."""
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import stat
import subprocess
import sys
import tarfile
import tempfile
import urllib.error
import urllib.parse
import urllib.request

DB_NAME = "vulnerability-db_v6.1.10_2026-11-30T00:25:42Z_1796020194.tar.zst"
DB_SHA = "c9a56ab96bee5486a9eedb395cc92fe0e29d7487d1d07baac00d94d2daa9de3b"
DB_BUILT = "2026-11-30T06:29:54Z"
DB_SCHEMA = "v6.1.10"
GRYPE = "grype_0.122.1_linux_amd64.tar.gz"
CHECKSUMS = "grype_0.122.1_checksums.txt"
BUNDLE = CHECKSUMS + ".sigstore.json"
ASSETS = {
    "cosign-linux-amd64": ("318a99ade4156a0c4113aa983b46c0a0830fa7896a096c63121ee47b610a94c6", 160 << 20),
    GRYPE: ("f1ba7e2917ee1395618de20a98da0aa7c0fb1788927797651047c50502a37538", 40 << 20),
    CHECKSUMS: ("c471fd777270bf4b859bfe4c5b0eed55b07de137f10408a789432d6da706a551", 4096),
    BUNDLE: ("786f5bd1658f6547ca4dc14fd0ee83c516194a666abfbf1cefb23ca1d23406bf", 16384),
}
MAX_JSON = 1 << 20
class Unqualified(ValueError):
    pass


def require(ok, category):
    if not ok:
        raise Unqualified(category)


def unique(pairs):
    result = {}
    for name, value in pairs:
        require(name not in result, "duplicate-json-keys")
        result[name] = value
    return result


def invalid_constant(_):
    raise Unqualified("json-format")


def parsed(data):
    return json.loads(data.decode("utf-8"), object_pairs_hook=unique, parse_constant=invalid_constant)


@contextmanager
def input_dir(path):
    path = Path(path)
    require(path.is_absolute() and path.resolve(strict=True) == path, "private-input-directory")
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
    try:
        info = os.fstat(fd)
        require(info.st_uid == os.getuid() and stat.S_IMODE(info.st_mode) == 0o700,
                "private-input-directory")
        yield fd
    finally:
        os.close(fd)


def stamp(st):
    return st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns


@contextmanager
def local_file(fd, name, cap):
    with os.fdopen(os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK,
                          dir_fd=fd), "rb") as fp:
        info = os.fstat(fp.fileno())
        require(stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid()
                and info.st_nlink == 1 and not stat.S_IMODE(info.st_mode) & 0o077
                and 0 < info.st_size <= cap, "private-input-file")
        yield fp
        require(stamp(info) == stamp(os.fstat(fp.fileno())), "input-changed")


def hash_stream(fp, cap):
    sha = hashlib.sha256()
    n = 0
    while block := fp.read(128 << 10):
        n += len(block)
        require(n <= cap, "input-size")
        sha.update(block)
    require(n > 0, "input-size")
    return sha.hexdigest(), n


def verify_hash(fd, name, expected, cap, category):
    with local_file(fd, name, cap) as fp:
        digest, _ = hash_stream(fp, cap)
    require(digest == expected, category)


def read_local_json(fd, name):
    with local_file(fd, name, MAX_JSON) as fp:
        return parsed(fp.read(MAX_JSON+1))


def database_feed(obj, now):
    require(isinstance(obj, dict) and obj == {
        "status": "active", "schemaVersion": DB_SCHEMA, "built": DB_BUILT, "path": DB_NAME,
        "checksum": "sha256:" + DB_SHA,
    }, "database-feed-pin")
    built = datetime.fromisoformat(DB_BUILT.replace("Z", "+00:00"))
    require(timedelta(0) <= now - built <= timedelta(hours=72), "database-age")


def acquisition(fd, now):
    for name, (expected, cap) in ASSETS.items():
        verify_hash(fd, name, expected, cap, "scanner-release-pin")
    with local_file(fd, CHECKSUMS, ASSETS[CHECKSUMS][1]) as fp:
        lines = fp.read().decode("ascii").splitlines()
    found = [line for line in lines if line.split() and line.split()[-1].lstrip("*") == GRYPE]
    require(len(found) == 1 and found[0].split()[0] == ASSETS[GRYPE][0], "signed-ledger-subject")
    database_feed(read_local_json(fd, "latest.json"), now)
    verify_hash(fd, DB_NAME, DB_SHA, 1 << 30, "database-archive-pin")


PARENT = "dbfab7dc1f598b127513d665cd248ede5101ba99"
VERSION = "0.122.1"
WORKFLOW = ".github/workflows/synthetic-scanner-bootstrap.yml"
RUNNER = "scripts/check-synthetic-scanner-bootstrap.py"
REPO = "ankitraj6767/Eduverse"
SCANNER_SIGNER = "https://github.com/anchore/grype/.github/workflows/release.yaml@refs/heads/main"
SIGNER_ISSUER = "https://token.actions.githubusercontent.com"
RELEASE_HOSTS = frozenset({"github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"})
FEED_HOSTS = frozenset({"grype.anchore.io"})
GIT_ENV = {"PATH": "/usr/bin:/bin", "LC_ALL": "C", "GIT_CONFIG_NOSYSTEM": "1",
           "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_TERMINAL_PROMPT": "0"}
CONTEXT = {
    "GITHUB_ACTIONS": "true", "GITHUB_EVENT_NAME": "push", "GITHUB_REPOSITORY": REPO,
    "GITHUB_REF": "refs/heads/main", "GITHUB_WORKFLOW_REF": f"{REPO}/{WORKFLOW}@refs/heads/main",
    "GITHUB_RUN_ATTEMPT": "1", "RUNNER_ENVIRONMENT": "github-hosted", "RUNNER_OS": "Linux", "RUNNER_ARCH": "X64",
    "ImageOS": "ubuntu26",
}
FORBIDDEN = frozenset({
    "http_proxy", "https_proxy", "all_proxy", "no_proxy", "proxy", "ssl_cert_file", "ssl_cert_dir",
    "requests_ca_bundle", "curl_ca_bundle", "ld_preload", "ld_library_path",
})


def command(argv, cwd, env, category, timeout, limit=32768):
    with tempfile.TemporaryFile(dir=env.get("TMPDIR")) as fp:
        try:
            subprocess.run(argv, cwd=cwd, env=env, check=True, stdin=subprocess.DEVNULL,
                           stdout=fp, stderr=subprocess.DEVNULL, timeout=timeout)
        except (OSError, subprocess.SubprocessError):
            raise Unqualified(category) from None
        fp.seek(0)
        content = fp.read(limit+1)
        require(len(content) <= limit, category)
        return content


def hosted_context(env):
    checks = {
        "hosted-runner-kind": ("GITHUB_ACTIONS", "RUNNER_ENVIRONMENT"),
        "hosted-runner-platform": ("RUNNER_OS", "RUNNER_ARCH"),
        "hosted-event-context": ("GITHUB_EVENT_NAME", "GITHUB_REPOSITORY", "GITHUB_REF", "GITHUB_RUN_ATTEMPT"),
        "hosted-workflow-ref": ("GITHUB_WORKFLOW_REF",),
        "hosted-image-os": ("ImageOS",),
    }
    for category, keys in checks.items():
        require(all(env.get(key) == CONTEXT[key] for key in keys), category)
    sha = env.get("GITHUB_SHA", "")
    require(re.fullmatch("[0-9a-f]{40}", sha) and env.get("GITHUB_WORKFLOW_SHA") == sha,
            "hosted-commit-context")
    version = env.get("ImageVersion", "")
    # The Ubuntu release tag can omit the final build segment of ImageVersion.
    require(re.fullmatch(r"[0-9]{8}\.[0-9]{1,4}(?:\.[0-9]{1,4})?", version), "hosted-image-version")
    require(os.getuid() != 0 and platform.machine() == "x86_64", "hosted-effective-identity")
    return sha, version


def context(env):
    sha, version = hosted_context(env)
    require(not any((k.lower() in FORBIDDEN or k.lower().startswith(("sigstore_", "tuf_"))) and val
                    for k, val in env.items()), "custom-network-or-trust")
    ws = Path(env["GITHUB_WORKSPACE"]).resolve(strict=True)
    with Path(env["GITHUB_EVENT_PATH"]).open("rb") as f:
        raw = f.read(262145)
    require(0 < len(raw) <= 262144, "exact-push-event")
    event = parsed(raw)
    require(isinstance(event, dict) and event.get("before") == PARENT and event.get("after") == sha
            and event.get("ref") == "refs/heads/main"
            and all(event.get(k) is False for k in ("forced", "created", "deleted")), "exact-push-event")

    def git(*args):
        return command(["/usr/bin/git", "--no-replace-objects", *args], ws, GIT_ENV, "exact-checkout", 10).decode("ascii").strip()

    require(git("rev-list", "--parents", "-n", "1", "HEAD") == sha + " " + PARENT
            and not git("status", "--porcelain", "--untracked-files=normal"), "exact-checkout")
    require(git("diff-tree", "--no-commit-id", "--name-status", "-r", "HEAD").splitlines()
            == ["M\t" + WORKFLOW, "M\t" + RUNNER], "exact-modified-scope")
    parent = Path(env["RUNNER_TEMP"])
    info = parent.stat()
    require(parent.is_absolute() and parent.resolve(strict=True) == parent and stat.S_ISDIR(info.st_mode)
            and info.st_uid == os.getuid() and not info.st_mode & 0o022, "private-runner-scratch")
    return sha, version, parent


def route(url, hosts):
    u = urllib.parse.urlsplit(url)
    require(u.scheme == "https" and u.hostname in hosts and u.port in (None, 443)
            and u.username is None and u.password is None and not u.fragment, "official-download-route")


class HttpsRedirect(urllib.request.HTTPRedirectHandler):
    max_redirections = 3

    def __init__(self, hosts):
        self.hosts = hosts

    def redirect_request(self, req, fp, code, msg, headers, new_url):
        route(new_url, self.hosts)
        return super().redirect_request(req, fp, code, msg, headers, new_url)


def public_download(url, hosts, target, cap):
    route(url, hosts)
    # The hosted context refuses configured proxy/trust overrides first.
    # Keep stock system TLS and the inherited process routing policy.
    agent = urllib.request.build_opener(HttpsRedirect(hosts))
    try:
        req = urllib.request.Request(url, headers={"Accept-Encoding": "identity", "User-Agent": "eduverse-bootstrap/1"})
        with agent.open(req, timeout=35) as resp, target.open("xb") as out:
            route(resp.geturl(), hosts)
            require(resp.status == 200, "official-download-response")
            total = 0
            while block := resp.read(128 << 10):
                total += len(block)
                require(total <= cap, "official-download-size")
                out.write(block)
            require(total > 0, "official-download-size")
    except (OSError, urllib.error.URLError, ValueError) as exc:
        if isinstance(exc, Unqualified):
            raise
        raise Unqualified("official-download") from None


def tool_env(root):
    return {"PATH": "/usr/bin:/bin", "LC_ALL": "C", "TZ": "UTC", "HOME": str(root / "home"),
            "TMPDIR": str(root / "tmp"), "XDG_CACHE_HOME": str(root / "home/cache"),
            "GRYPE_DB_CACHE_DIR": str(root / "db"), "GRYPE_DB_AUTO_UPDATE": "false",
            "GRYPE_DB_VALIDATE_BY_HASH_ON_START": "true", "GRYPE_DB_VALIDATE_AGE": "true",
            "GRYPE_DB_MAX_ALLOWED_BUILT_AGE": "72h", "GRYPE_CHECK_FOR_APP_UPDATE": "false",
            "GRYPE_EXTERNAL_SOURCES_ENABLE": "false", "GRYPE_SEARCH_SCOPE": "squashed"}


def extract_grype(archive, target):
    try:
        with tarfile.open(archive, mode="r:gz") as tgz:
            names = [m for m in tgz if m.name in ("grype", "./grype")]
            require(len(names) == 1 and names[0].isreg() and not names[0].issparse()
                    and 0 < names[0].size <= (160 << 20), "signed-binary-member")
            with tgz.extractfile(names[0]) as inp, target.open("xb") as out:
                count = 0
                while block := inp.read(128 << 10):
                    count += len(block)
                    require(count <= names[0].size, "signed-binary-member")
                    out.write(block)
                require(count == names[0].size, "signed-binary-member")
    except (OSError, tarfile.TarError, EOFError):
        raise Unqualified("signed-binary-member") from None
    target.chmod(0o500)


def version_observation(data):
    out = parsed(data)
    require(isinstance(out, dict) and out.get("version") == VERSION
            and out.get("application") == "grype", "scanner-version")


def status_observation(data, cache, now):
    out = parsed(data)
    require(isinstance(out, dict) and out.get("valid") is True and not out.get("error")
            and out.get("schemaVersion") == DB_SCHEMA and out.get("built") == DB_BUILT
            and out.get("from") == "manual import",
            "database-import-status")
    installed = Path(out["path"])
    require(installed.is_absolute() and installed.resolve(strict=True) == installed
            and installed.is_relative_to(cache) and installed.name == "vulnerability.db",
            "database-cache-custody")
    st = installed.stat()
    require(st.st_uid == os.getuid() and stat.S_ISREG(st.st_mode) and st.st_nlink == 1 and st.st_size > 0,
            "database-cache-custody")
    built = datetime.fromisoformat(out["built"].replace("Z", "+00:00"))
    require(timedelta(0) <= now - built <= timedelta(hours=72), "database-age")
    return {"schema": DB_SCHEMA, "built": DB_BUILT, "dbStatusValid": True}


def bootstrap(root, now):
    # These bytes are a previously reviewed official feed snapshot, not a live
    # latest query. The exact pinned archive and build age are still verified.
    record = {"status": "active", "schemaVersion": DB_SCHEMA, "built": DB_BUILT,
              "path": DB_NAME, "checksum": "sha256:" + DB_SHA}
    database_feed(record, now)  # refuse expired pins before any download
    (root / "latest.json").write_text(json.dumps(record))
    for name, (_, cap) in ASSETS.items():
        prefix = ("https://github.com/sigstore/cosign/releases/download/v3.1.6/" if name == "cosign-linux-amd64"
                  else "https://github.com/anchore/grype/releases/download/v" + VERSION + "/")
        public_download(prefix + name, RELEASE_HOSTS, root / name, cap)
    public_download("https://grype.anchore.io/databases/v6/" + DB_NAME,
                    FEED_HOSTS, root / DB_NAME, 1 << 30)
    with input_dir(str(root)) as fd:
        acquisition(fd, datetime.now(timezone.utc))

    for child in ("home", "tmp", "db"):
        (root / child).mkdir(mode=0o700)

    env = tool_env(root)
    cosign = root / "cosign-linux-amd64"
    cosign.chmod(0o500)
    command([cosign, "verify-blob", str(root / CHECKSUMS), "--bundle", str(root / BUNDLE),
             "--certificate-identity", SCANNER_SIGNER, "--certificate-oidc-issuer", SIGNER_ISSUER],
            root, env, "scanner-signature", 100)
    # There is no extraction or Grype execution before all vendor bytes/age
    # checks and the authenticated publisher signature have succeeded.
    grype = root / "grype"
    extract_grype(root / GRYPE, grype)
    with input_dir(str(root)) as fd, local_file(fd, "grype", 160 << 20) as fp:
        grype_binary_sha, _ = hash_stream(fp, 160 << 20)
    version_observation(command([grype, "version", "-o", "json"], root, env, "scanner-version", 20))
    command([grype, "db", "import", str(root / DB_NAME)], root, env, "database-import", 150)
    db = status_observation(command([grype, "db", "status", "-o", "json"], root, env,
                                    "database-import-status", 45), root / "db", datetime.now(timezone.utc))
    return {"grypeVersion": VERSION, "grypeArchiveSha256": ASSETS[GRYPE][0],
            "grypeBinarySha256": grype_binary_sha, "checksumSignatureVerified": True, "databaseArchiveSha256": DB_SHA,
            "database": db, "dbPublisherSignatureVerified": False, "scanTargets": 0}


def main():
    try:
        require(len(sys.argv) == 1, "no-local-overrides")
        sha, hosted_image, parent = context(os.environ)
        os.umask(0o077)
        with tempfile.TemporaryDirectory(prefix="eduverse-scanner-bootstrap.", dir=parent) as directory:
            proof = bootstrap(Path(directory), datetime.now(timezone.utc))
        require(not os.path.lexists(directory), "private-cleanup")
        result = {"reviewedParent": PARENT, "executedCommit": sha, "runnerImageVersion": hosted_image,
                  "privateDataRemoved": True, "bootstrap": proof, "scanPerformed": False}
        print(json.dumps(result, sort_keys=True, separators=(",", ":")))
        return 0
    except KeyboardInterrupt:
        print("Scanner bootstrap refused: interrupted.", file=sys.stderr)
    except Unqualified as exc:
        print("Scanner bootstrap refused: " + str(exc) + ".", file=sys.stderr)
    except (OSError, ValueError, TypeError, KeyError, RecursionError, subprocess.SubprocessError):
        print("Scanner bootstrap refused: malformed-or-unavailable-input.", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
