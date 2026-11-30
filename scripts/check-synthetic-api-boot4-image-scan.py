#!/usr/bin/env python3
"""Exact-parent, one-target hosted API package inventory and threshold gate."""
import base64
import ctypes
import errno
import importlib.util
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import signal
import stat
import subprocess
import sys
import tempfile

GRYPE = "0.122.1"
DB_SCHEMA = "v6.1.10"
DB_BUILT = "2026-11-30T06:29:54Z"
API_PACKAGE = "pkg:maven/org.springframework.boot/spring-boot@4.2.0"
TOMCAT_EMBED_PREFIX = "pkg:maven/org.apache.tomcat.embed/"
TOMCAT_EMBED = frozenset(
    f"{TOMCAT_EMBED_PREFIX}tomcat-embed-{module}@11.0.29"
    for module in ("core", "el", "websocket")
)
LABEL = "org.eduverse.synthetic-boot4-build"
DIGEST = re.compile(r"sha256:[0-9a-f]{64}")
RUN_KEY = re.compile(r"[1-9][0-9]{0,19}-1")
MAX_JSON = 64 << 20
SEVERITIES = ("unknown", "negligible", "low", "medium", "high", "critical")


class Refusal(ValueError):
    pass


def need(ok, category):
    if not ok:
        raise Refusal(category)


def unique(pairs):
    value = dict(pairs)
    need(len(value) == len(pairs), "report-json")
    return value


def invalid(_):
    raise Refusal("report-json")


def parse(raw):
    return json.loads(raw.decode("utf-8"), object_pairs_hook=unique, parse_constant=invalid)


def record(value, category):
    need(isinstance(value, dict), category)
    return value


def read_json(directory, filename):
    mode = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC
    with os.fdopen(os.open(filename, mode, dir_fd=directory), "rb") as input_file:
        st = os.fstat(input_file.fileno())
        need(stat.S_ISREG(st.st_mode) and st.st_uid == os.getuid() and st.st_nlink == 1 and
             stat.S_IMODE(st.st_mode) == 0o600 and 0 < st.st_size <= MAX_JSON, "report-files")
        data = input_file.read(MAX_JSON + 1)
        after = os.fstat(input_file.fileno())
        stamp = lambda s: (s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns, s.st_ctime_ns)
        need(len(data) == st.st_size and stamp(st) == stamp(after), "report-files")
    return record(parse(data), "report-json")


def verify_settings(cfg, root, run_key):
    reject = "scanner-effective-settings"
    def empty(k):
        return k in cfg and cfg[k] in ([], None)
    need(cfg.get("fail-on-severity") == "high" and cfg.get("check-for-app-update") is False and
         cfg.get("only-fixed") is False and cfg.get("only-notfixed") is False and
         cfg.get("match-upstream-kernel-headers") is True and
         all(empty(k) for k in ("ignore", "exclude", "vex-documents", "vex-add")) and
         cfg.get("ignore-wontfix") == "" and cfg.get("distro") == "" and
         cfg.get("platform") == "linux/amd64" and
         cfg.get("name") == "eduverse-api-boot4-synthetic-" + run_key, reject)
    need(record(cfg.get("externalSources"), reject).get("enable") is False, reject)
    search = record(cfg.get("search"), reject)
    need(search.get("scope") == "squashed" and search.get("indexed-archives") is True, reject)
    db = record(cfg.get("db"), reject)
    need(db.get("auto-update") is False and db.get("validate-age") is True and
         db.get("validate-by-hash-on-start") is True and db.get("require-update-check") is False
         and db.get("cache-dir") == str(root / "db")
         and type(db.get("max-allowed-built-age")) is int
         and db["max-allowed-built-age"] == 72 * 3600 * 10**9, reject)


def image_report(native, root, iid, run_key, now):
    src = record(native.get("source"), "scan-source")
    target = record(src.get("target"), "scan-source")
    need(src.get("type") == "image" and (target.get("imageID"), target.get("os"), target.get("architecture"))
         == (iid, "linux", "amd64"), "scan-source")
    raw = target.get("config")
    need(isinstance(raw, str) and 0 < len(raw) <= (2 << 20), "scan-source")
    actual_config = base64.b64decode(raw, validate=True)
    need("sha256:" + hashlib.sha256(actual_config).hexdigest() == iid, "scan-source")
    build_config = record(record(parse(actual_config), "scan-source").get("config"), "scan-source")
    need(record(build_config.get("Labels"), "scan-source").get(LABEL) == run_key
         and record(target.get("labels"), "scan-source").get(LABEL) == run_key, "scan-source")
    distro = record(native.get("distro"), "runtime-distro")
    need((distro.get("name"), distro.get("version")) == ("ubuntu", "24.04"), "runtime-distro")
    desc = record(native.get("descriptor"), "scanner-release")
    need((desc.get("name"), desc.get("version")) == ("grype", GRYPE), "scanner-release")
    verify_settings(record(desc.get("configuration"), "scanner-effective-settings"), root, run_key)
    db = record(record(desc.get("db"), "scan-database").get("status"), "scan-database")
    need(db.get("valid") is True and not db.get("error") and
         (db.get("schemaVersion"), db.get("built"), db.get("from")) == (DB_SCHEMA, DB_BUILT, "manual import"),
         "scan-database")
    need(isinstance(db.get("path"), str), "scan-database")
    cache = root / "db"
    path = Path(db["path"])
    need(path.is_absolute() and path.is_relative_to(cache) and
         path.name == "vulnerability.db" and path.resolve(strict=True) == path, "scan-database")
    st = path.stat()
    need(stat.S_ISREG(st.st_mode) and st.st_uid == os.getuid() and st.st_nlink == 1 and
         st.st_size > 0, "scan-database")
    built = datetime.fromisoformat(DB_BUILT.replace("Z", "+00:00"))
    need(timedelta(0) <= now - built <= timedelta(hours=72), "database-age")


def inventory(cdx, run_key):
    need((cdx.get("bomFormat"), cdx.get("specVersion")) == ("CycloneDX", "1.7"), "sbom-format")
    meta = record(cdx.get("metadata"), "sbom-format")
    subject = record(meta.get("component"), "sbom-format")
    need((subject.get("type"), subject.get("name")) == ("container", "eduverse-api-boot4-synthetic-" + run_key),
         "sbom-subject")
    tools = record(meta.get("tools"), "sbom-scanner").get("components")
    need(isinstance(tools, list) and len(tools) == 1 and
         (record(tools[0], "sbom-scanner").get("name"), tools[0].get("version")) == ("grype", GRYPE),
         "sbom-scanner")
    components = cdx.get("components")
    need(isinstance(components, list) and 0 < len(components) <= 100_000, "sbom-format")
    stack = list(components)
    seen = 0
    distro = False
    system = set()
    java = set()
    while stack:
        node = record(stack.pop(), "sbom-format")
        seen += 1
        nested = node.get("components", [])
        need(isinstance(nested, list) and seen + len(stack) + len(nested) <= 100_000, "sbom-format")
        stack.extend(nested)
        if (node.get("type"), node.get("name"), node.get("version")) == ("operating-system", "ubuntu", "24.04"):
            distro = True
        purl = node.get("purl")
        if isinstance(purl, str):
            coordinate = purl.split("?", 1)[0].split("#", 1)[0]
            if re.fullmatch(r"pkg:deb/ubuntu/[^/@]+@[^/@]+", coordinate):
                system.add(coordinate)
            if re.fullmatch(r"pkg:maven/[^/@]+/[^/@]+@[^/@]+", coordinate):
                java.add(coordinate)
    need(distro and system and API_PACKAGE in java, "runtime-package-inventory")
    need({p for p in java if p.startswith(TOMCAT_EMBED_PREFIX)} == TOMCAT_EMBED,
         "runtime-package-inventory")
    return {"operatingSystem": "ubuntu-24.04", "osPackageCoordinates": len(system),
            "mavenPackageCoordinates": len(java), "requiredRuntimeFrameworkObserved": True}


BLOCKING_LEVELS = ("high", "critical")
LAYERS = ("os-packages", "java-archives", "unclassified")


def match_bucket(match, vulnerability):
    # Additive observation only. Nothing here admits an ignored or nonblocking
    # finding. Unsupported inputs stay counted in the unknown bucket.
    artifact = match.get("artifact")
    layer = "unclassified"
    if isinstance(artifact, dict):
        purl = artifact.get("purl")
        if isinstance(purl, str) and len(purl) <= 512:
            coordinate = purl.split("?", 1)[0].split("#", 1)[0]
            if artifact.get("type") == "deb" and re.fullmatch(r"pkg:deb/ubuntu/[^/@\s]+@[^/@\s]+", coordinate):
                layer = "os-packages"
            elif artifact.get("type") == "java-archive" and re.fullmatch(r"pkg:maven/[^/@\s]+/[^/@\s]+@[^/@\s]+", coordinate):
                layer = "java-archives"
    fix = vulnerability.get("fix")
    has_feed_fix = False
    if isinstance(fix, dict) and fix.get("state") == "fixed":
        versions = fix.get("versions")
        if isinstance(versions, list) and 0 < len(versions) <= 1000:
            has_feed_fix = all(isinstance(version, str) and
                               re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.+~:_-]{0,511}", version)
                               for version in versions)
    return layer, "feedListsFix" if has_feed_fix else "noConfirmedFix"


# Coarse maintenance cohorts, not named remediation targets. Combined
# high/critical counts only; no version/fix/vendor/component drilldown.
JAVA_FAMILIES = {
    "framework-runtime": frozenset({
        "org.springframework", "org.springframework.boot", "org.springframework.security",
        "org.apache.tomcat", "org.apache.tomcat.embed", "jakarta.servlet", "org.hibernate.validator",
        "jakarta.validation", "com.nimbusds", "org.bouncycastle",
    }),
    "data-access": frozenset({
        "org.postgresql", "org.flywaydb", "com.zaxxer", "org.springframework.data", "org.hibernate.orm",
    }),
    "document-exchange": frozenset({
        "com.fasterxml.jackson.core", "com.fasterxml.jackson.datatype", "com.fasterxml.jackson.dataformat",
        "com.fasterxml.jackson.module", "tools.jackson.core", "tools.jackson.dataformat",
        "org.apache.xmlgraphics", "org.apache.xml", "xml-apis", "xerces", "xalan", "org.yaml",
        "com.fasterxml.woodstox", "org.codehaus.woodstox",
    }),
    "runtime-support": frozenset({
        "org.slf4j", "ch.qos.logback", "org.apache.logging.log4j", "io.micrometer",
        "org.apache.commons", "commons-io", "commons-codec", "commons-logging",
        "org.apache.httpcomponents.client5", "org.apache.httpcomponents.core5",
    }),
}
JAVA_UNKNOWN = "other-java"
JAVA_PURL = re.compile(r"pkg:maven/([a-zA-Z0-9][a-zA-Z0-9_.-]{0,127})/[a-zA-Z0-9_.-]{1,128}@[a-zA-Z0-9_.+:~\-]{1,128}")


def java_family(artifact):
    # The existing exact report parser decides that it is a blocking Java
    # archive first. Only canonical whitelisted Maven groups add attribution;
    # unsupported data stays counted without printing any input.
    if not isinstance(artifact, dict) or artifact.get("type") != "java-archive":
        return JAVA_UNKNOWN
    purl = artifact.get("purl")
    if not isinstance(purl, str) or len(purl) > 512:
        return JAVA_UNKNOWN
    match = JAVA_PURL.fullmatch(purl.split("?", 1)[0].split("#", 1)[0])
    if match:
        for cohort, groups in JAVA_FAMILIES.items():
            if match.group(1) in groups:
                return cohort
    return JAVA_UNKNOWN


def inspect(root, iid, run_key, scanner_exit, now):
    need(DIGEST.fullmatch(iid) and RUN_KEY.fullmatch(run_key) and scanner_exit in (0, 2), "fixed-scope")
    root = Path(root)
    need(root.is_absolute() and root.resolve(strict=True) == root, "report-files")
    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
    try:
        st = os.fstat(fd)
        need(stat.S_IMODE(st.st_mode) == 0o700 and st.st_uid == os.getuid(), "report-files")
        native = read_json(fd, "api.grype.json")
        cdx = read_json(fd, "api.cdx.json")
        image_report(native, root, iid, run_key, now)
        packages = inventory(cdx, run_key)
    finally:
        os.close(fd)
    need(native.get("ignoredMatches") in (None, []), "ignored-matches")
    matches = native.get("matches")
    need(isinstance(matches, list) and len(matches) <= 100_000, "report-json")
    counts = dict.fromkeys(SEVERITIES, 0)
    attribution = {level: {layer: {"feedListsFix": 0, "noConfirmedFix": 0} for layer in LAYERS}
                   for level in BLOCKING_LEVELS}
    java_families = dict.fromkeys((*JAVA_FAMILIES, JAVA_UNKNOWN), 0)
    for m in matches:
        entry = record(record(m, "report-json").get("vulnerability"), "report-json")
        level = entry.get("severity")
        need(isinstance(level, str) and level.lower() in counts, "report-json")
        level = level.lower()
        counts[level] += 1
        if level in attribution:
            layer, fix = match_bucket(m, entry)
            attribution[level][layer][fix] += 1
            if layer == "java-archives":
                java_families[java_family(m.get("artifact"))] += 1
    blocked = bool(counts["high"] or counts["critical"])
    need(blocked == (scanner_exit == 2), "severity-exit-mismatch")
    return {"scope": "api-report-consistency-only", "scannerVersion": GRYPE, "databaseBuild": DB_BUILT,
            "packageCoverage": packages, "matchCounts": counts, "blockingAttribution": attribution,
            "blockingJavaFamilies": java_families, "blocked": blocked,
            "scanPerformedByThisTool": False, "inputsAuthenticatedByThisTool": False}


PARENT = "88889ddcfae9e1369b929a9c0ffb9f3769958069"
REPO = "ankitraj6767/Eduverse"
WORKFLOW = ".github/workflows/synthetic-api-boot4-image-scan.yml"
RUNNER = "scripts/check-synthetic-api-boot4-image-scan.py"
BUILD_HELPER = "scripts/check-synthetic-api-archive.py"
BOOTSTRAP = "scripts/check-synthetic-scanner-bootstrap.py"
GIT = ["/usr/bin/git", "--no-replace-objects"]
GIT_ENV = {"PATH": "/usr/bin:/bin", "LC_ALL": "C", "GIT_CONFIG_NOSYSTEM": "1",
           "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_TERMINAL_PROMPT": "0"}
IMAGE_VERSION = re.compile(r"[0-9]{8}\.[0-9]{1,4}(?:\.[0-9]{1,4})?")
PYTHON = "/usr/bin/python3"
BOOTSTRAP_BYTES = "fb3c0f96a7926b108cf781df08992e1154900163"
ARCHIVE_HELPER_BYTES = "beac33d0e638bb35ec45429b1bfbf06519297815"
FROZEN_SOURCE = "48c1c41ea71eb543618490229523416d5cd0d8b8"
RUNTIME_WORKFLOW = ".github/workflows/synthetic-api-boot4-runtime.yml"
RUNTIME_INPUTS = {
    "apps/api": "caec4124ef2fc2a7f3086bc89b7133d9aae67c54",
    "scripts/qa/synthetic-api-boot4.patch": "7078d96f3071230ae53180c5a1ff51bf6f66e582",
    RUNTIME_WORKFLOW: "492f53e365cea871fb1d9bfad9c3019e9f6bfcc7",
}
DB_ARCHIVE_SHA = "c9a56ab96bee5486a9eedb395cc92fe0e29d7487d1d07baac00d94d2daa9de3b"
MAX_ARCHIVE = 2 << 30

# x86_64 Linux syscall ABI, kernel asm/unistd_64.h. This phase has no inherited
# socket and cannot create/use one (including pathname AF_UNIX), transfer a
# descriptor from another process via pidfd or reach alternate io_uring ops.
# A seccomp filter is a kernel syscall boundary, not a mount namespace.
DENY = (41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55,
        101, 288, 299, 307, 310, 311, 425, 426, 427, 438)

class SockFilter(ctypes.Structure):
    _fields_ = [("code", ctypes.c_ushort), ("jt", ctypes.c_ubyte),
                ("jf", ctypes.c_ubyte), ("k", ctypes.c_uint32)]


class SockProgram(ctypes.Structure):
    _fields_ = [("len", ctypes.c_ushort), ("filter", ctypes.POINTER(SockFilter))]


def isolated():
    # Child only, using POD prebuilt in the parent and no inherited extra fds.
    # Reject compatibility syscall ABIs rather than allowing a filter gap.
    p = libc.prctl
    if p(38, 1, 0, 0, 0) != 0 or p(22, 2, ctypes.byref(FILTER), 0, 0) != 0:
        os._exit(125)


def filter_program():
    program = [(0x20, 0, 0, 4), (0x15, 1, 0, 0xc000003e), (0x06, 0, 0, 0x80000000),
               (0x20, 0, 0, 0), (0x45, 0, 1, 0x40000000), (0x06, 0, 0, 0x80000000)]
    for call in DENY:
        program.extend(((0x15, 0, 1, call), (0x06, 0, 0, 0x00050000 | errno.EACCES)))
    program.append((0x06, 0, 0, 0x7fff0000))
    return (SockFilter * len(program))(*(SockFilter(*row) for row in program))


FILTER_BODY = filter_program()
FILTER = SockProgram(len(FILTER_BODY), FILTER_BODY)
libc = ctypes.CDLL(None, use_errno=True)

# Same pre-exec filter used for probe and every scanner process. No destination
# is accessed: the kernel must reject socket creation itself.
PROBE = """
import ctypes, errno, os, socket
with open('/proc/self/status', encoding='ascii') as file:
    status = dict(line.split(':', 1) for line in file if ':' in line)
if status.get('Seccomp', '').strip() != '2' or status.get('NoNewPrivs', '').strip() != '1':
    raise SystemExit(1)
for fd in range(3, 64):
    try:
        os.fstat(fd)
    except OSError as exc:
        if exc.errno != errno.EBADF:
            raise
    else:
        raise SystemExit(1)
kernel = ctypes.CDLL(None, use_errno=True)
if kernel.syscall(425, 0, 0) != -1 or ctypes.get_errno() != errno.EACCES:
    raise SystemExit(1)
for family, typ in ((socket.AF_INET, socket.SOCK_STREAM),
                    (socket.AF_INET6, socket.SOCK_DGRAM),
                    (socket.AF_UNIX, socket.SOCK_STREAM)):
    try:
        endpoint = socket.socket(family, typ)
    except OSError as exc:
        if exc.errno != errno.EACCES:
            raise
    else:
        endpoint.close()
        raise SystemExit(1)
try:
    sockets = socket.socketpair()
except OSError as exc:
    if exc.errno != errno.EACCES:
        raise
else:
    for endpoint in sockets:
        endpoint.close()
    raise SystemExit(1)
"""


def offline(argv, cwd, env, timeout, capture=False):
    need(sys.platform == "linux" and platform.machine() == "x86_64"
         and ctypes.sizeof(ctypes.c_void_p) == 8, "scanner-isolation")
    with tempfile.TemporaryFile(dir=env.get("TMPDIR")) as output:
        try:
            p = subprocess.Popen(argv, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                                 stdout=output if capture else subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL, close_fds=True, start_new_session=True,
                                 preexec_fn=isolated)
            try:
                code = p.wait(timeout=timeout)
            except BaseException as exc:
                try:
                    os.killpg(p.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                p.wait()
                if isinstance(exc, subprocess.TimeoutExpired):
                    raise Refusal("scanner-timeout") from None
                raise
        except (OSError, subprocess.SubprocessError):
            raise Refusal("scanner-isolation") from None
        output.seek(0)
        buf = output.read(32769)
        need(len(buf) <= 32768, "scanner-diagnostic-volume")
        return code, buf


def one_line(argv, cwd):
    try:
        result = subprocess.run(GIT + argv, cwd=cwd, env=GIT_ENV, timeout=10,
                                check=True, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                stdout=subprocess.PIPE)
    except (OSError, subprocess.SubprocessError):
        raise Refusal("scan-source-custody") from None
    return result.stdout.decode("ascii").strip()


def require_context(env, here):
    context = {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted", "RUNNER_OS": "Linux",
               "RUNNER_ARCH": "X64", "ImageOS": "ubuntu22", "GITHUB_REPOSITORY": REPO,
               "GITHUB_REF": "refs/heads/main", "GITHUB_EVENT_NAME": "push", "GITHUB_RUN_ATTEMPT": "1",
               "GITHUB_WORKFLOW_REF": REPO + "/" + WORKFLOW + "@refs/heads/main"}
    need(all(env.get(k) == v for k, v in context.items()) and os.getuid() == os.geteuid() != 0
         and platform.machine() == "x86_64" and IMAGE_VERSION.fullmatch(env.get("ImageVersion", "")),
         "hosted-scan-context")
    sha = env.get("GITHUB_SHA", "")
    need(re.fullmatch("[0-9a-f]{40}", sha) and sha == env.get("GITHUB_WORKFLOW_SHA")
         and re.fullmatch(r"[1-9][0-9]{0,19}", env.get("GITHUB_RUN_ID", "")), "hosted-scan-context")
    ws = Path(env["GITHUB_WORKSPACE"]).resolve(strict=True)
    need(here == ws / RUNNER and one_line(["rev-list", "--parents", "-n", "1", "HEAD"], ws) == sha + " " + PARENT
         and not one_line(["status", "--porcelain", "--untracked-files=normal"], ws)
         and one_line(["diff-tree", "--no-commit-id", "--name-status", "-r", "HEAD"], ws).splitlines()
         == ["M\t" + WORKFLOW, "M\t" + RUNNER], "scan-source-custody")
    with Path(env["GITHUB_EVENT_PATH"]).open("rb") as f:
        raw = f.read(262145)
    need(0 < len(raw) <= 262144, "exact-scan-event")
    event = record(parse(raw), "exact-scan-event")
    need((event.get("before"), event.get("after"), event.get("ref")) == (PARENT, sha, "refs/heads/main")
         and all(event.get(k) is False for k in ("created", "deleted", "forced")), "exact-scan-event")
    for entry, pin in [(BOOTSTRAP, BOOTSTRAP_BYTES), (BUILD_HELPER, ARCHIVE_HELPER_BYTES)]:
        need(one_line(["hash-object", "--", entry], ws) == pin, "scan-source-custody")
    for entry, pin in RUNTIME_INPUTS.items():
        need(one_line(["rev-parse", "--verify", FROZEN_SOURCE + ":" + entry], ws) == pin,
             "scan-source-custody")
    refuse_env = {"http_proxy", "https_proxy", "all_proxy", "no_proxy", "proxy", "ssl_cert_file", "ssl_cert_dir",
                  "requests_ca_bundle", "curl_ca_bundle", "ld_preload", "ld_library_path"}
    need(not any(v and (k.lower() in refuse_env or k.lower().startswith(("sigstore_", "tuf_", "grype_", "syft_")))
                 for k, v in env.items()), "scanner-custom-environment")
    return ws, env["GITHUB_RUN_ID"] + "-1"


def bootstrap_module(ws):
    spec = importlib.util.spec_from_file_location("exact_bootstrap", ws / BOOTSTRAP)
    need(spec and spec.loader, "scan-source-custody")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    need((m.VERSION, m.DB_SCHEMA, m.DB_BUILT, m.DB_SHA) == (GRYPE, DB_SCHEMA, DB_BUILT, DB_ARCHIVE_SHA),
         "scan-source-custody")
    vendor_command = m.command

    def command(argv, cwd, env, category, timeout, limit=32768):
        # Official Cosign performs publisher trust verification before any
        # Grype exec. All Grype operations, including version and DB status,
        # use the exact same isolation as the one local archive target.
        if Path(argv[0]) == cwd / "cosign-linux-amd64" and category == "scanner-signature":
            return vendor_command(argv, cwd, env, category, timeout, limit)
        need(Path(argv[0]) == cwd / "grype" and category in
             ("scanner-version", "database-import", "database-import-status"), "bootstrap-command-scope")
        code, data = offline(argv, cwd, env, timeout, capture=True)
        need(code == 0 and len(data) <= limit, category)
        return data

    m.command = command
    return m


def archive_identity(work):
    need(work.is_absolute() and work.resolve(strict=True) == work, "scan-archive-custody")
    fd = os.open(work, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
    try:
        parent = os.fstat(fd)
        need(parent.st_uid == os.getuid() and stat.S_IMODE(parent.st_mode) == 0o700, "scan-archive-custody")
        mode = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC
        with os.fdopen(os.open("api-image.tar", mode, dir_fd=fd), "rb") as f:
            def stamp(s):
                return s.st_dev, s.st_ino, s.st_size, s.st_ctime_ns, s.st_mtime_ns
            st = os.fstat(f.fileno())
            need(stat.S_ISREG(st.st_mode) and st.st_uid == os.getuid() and st.st_nlink == 1
                 and stat.S_IMODE(st.st_mode) == 0o600 and 0 < st.st_size <= MAX_ARCHIVE, "scan-archive-custody")
            sha = hashlib.sha256()
            n = 0
            while block := f.read(1 << 20):
                n += len(block)
                need(n <= MAX_ARCHIVE, "scan-archive-custody")
                sha.update(block)
            end = os.fstat(f.fileno())
            entry = os.stat("api-image.tar", dir_fd=fd, follow_symlinks=False)
            need(n == st.st_size and stamp(st) == stamp(end) == stamp(entry), "scan-archive-custody")
            return stamp(st), "sha256:" + sha.hexdigest(), n
    finally:
        os.close(fd)


def archive_module(ws):
    # The canonical helper checks structural identity; its output's historical
    # source labels are not a claim about the additive Boot 4 build.
    spec = importlib.util.spec_from_file_location("canonical_archive", ws / BUILD_HELPER)
    need(spec and spec.loader, "scan-source-custody")
    helper = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(helper)
    return helper


def boot4_archive_observation(helper, work, iid, existing):
    try:
        result = record(helper.run(str(work), iid), "reviewed-archive-observation")
    except (OSError, ValueError, TypeError, KeyError, RecursionError, EOFError, helper.tarfile.TarError):
        raise Refusal("reviewed-archive-observation") from None
    need(result.get("scope") == "private-api-transport-only"
         and (result.get("iid"), result.get("platform")) == (iid, "linux/amd64")
         and result.get("scanPerformed") is False
         and (result.get("archiveSha256"), result.get("archiveSize")) == existing[1:],
         "reviewed-archive-observation")
    leaf = record(result.get("witness"), "reviewed-archive-observation")
    need(leaf.get("layout") == "docker-save-oci-single-image-v1"
         and leaf.get("layers") == 8 and leaf.get("verifiedClassicV1CompatibilityConfigs") == 8
         and leaf.get("orderedLayerDiffIdsVerified") is True
         and leaf.get("compressionCounts") == {"plain": 8, "gzip": 0},
         "reviewed-archive-observation")


def scan_one(boot, work, iid, run_key, helper):
    existing = archive_identity(work)
    boot4_archive_observation(helper, work, iid, existing)
    need(archive_identity(work) == existing, "scan-archive-custody")

    temporary = None
    proof = None
    try:
        with tempfile.TemporaryDirectory(prefix="scanner.", dir=work) as folder:
            temporary = folder
            root = Path(folder)
            probe_rc, _ = offline([PYTHON, "-B", "-I", "-c", PROBE], root, GIT_ENV, 10)
            need(probe_rc == 0, "scanner-isolation")
            try:
                auth = boot.bootstrap(root, datetime.now(timezone.utc))
            except boot.Unqualified:
                raise Refusal("signed-bootstrap") from None
            need(auth.get("checksumSignatureVerified") is True and auth.get("scanTargets") == 0 and
                 (auth.get("grypeVersion"), auth.get("databaseArchiveSha256")) == (GRYPE, DB_ARCHIVE_SHA) and
                 record(auth.get("database"), "signed-bootstrap").get("dbStatusValid") is True,
                 "signed-bootstrap")
            env = boot.tool_env(root)
            env.update({"GRYPE_MATCH_UPSTREAM_KERNEL_HEADERS": "true", "GRYPE_DB_REQUIRE_UPDATE_CHECK": "false",
                        "GRYPE_SEARCH_INDEXED_ARCHIVES": "true"})
            # Explicit configuration file bypasses ambient config auto-discovery.
            config = root / "private-grype.yaml"
            with config.open("x", encoding="ascii") as f:
                f.write("{}\n")
            grype = root / "grype"
            with boot.input_dir(str(root)) as fd, boot.local_file(fd, "grype", 160 << 20) as fp:
                observed_bin, _ = boot.hash_stream(fp, 160 << 20)
            need(observed_bin == auth.get("grypeBinarySha256"), "signed-binary-custody")
            need(archive_identity(work) == existing, "scan-archive-custody")
            try:
                boot.database_feed({"status": "active", "schemaVersion": DB_SCHEMA, "built": DB_BUILT,
                                    "path": boot.DB_NAME, "checksum": "sha256:" + DB_ARCHIVE_SHA},
                                   datetime.now(timezone.utc))
            except boot.Unqualified:
                raise Refusal("database-age") from None
            need(not any(os.path.lexists(root / leaf) for leaf in ("api.grype.json", "api.cdx.json")), "report-files")
            argv = [grype, "--config", str(config), "--scope", "squashed", "--platform", "linux/amd64", "--name",
                    "eduverse-api-boot4-synthetic-" + run_key, "--fail-on", "high",
                    "-o", "json=" + str(root / "api.grype.json"), "-o", "cyclonedx-json=" + str(root / "api.cdx.json"),
                    "docker-archive:" + str(work / "api-image.tar")]
            code, _ = offline(argv, root, env, 240)
            need(code in (0, 2), "scanner-execution")
            need(archive_identity(work) == existing, "scan-archive-custody")
            with boot.input_dir(str(root)) as fd, boot.local_file(fd, "grype", 160 << 20) as fp:
                final_bin, _ = boot.hash_stream(fp, 160 << 20)
            need(final_bin == observed_bin, "signed-binary-custody")
            proof = inspect(str(root), iid, run_key, code, datetime.now(timezone.utc))
    finally:
        if temporary is not None:
            need(not os.path.lexists(temporary), "scanner-private-cleanup")
    out = {"scope": "frozen-synthetic-boot42-api-image", "packageCoverage": proof["packageCoverage"],
           "matchCounts": proof["matchCounts"], "blockingAttribution": proof["blockingAttribution"],
           "blockingJavaFamilies": proof["blockingJavaFamilies"],
           "highCriticalBlocking": proof["blocked"],
           "scannerNetworkAndSocketSyscallsDenied": True, "privateScannerReportsRemoved": True}
    return out


def stop(_signum, _frame):
    raise Refusal("scanner-interrupted")


def main():
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    try:
        need(len(sys.argv) == 3 and DIGEST.fullmatch(sys.argv[2]), "fixed-scope")
        ws, run_key = require_context(os.environ, Path(__file__).resolve(strict=True))
        os.umask(0o077)
        work = Path(sys.argv[1])
        out = scan_one(bootstrap_module(ws), work, sys.argv[2], run_key, archive_module(ws))
        print(json.dumps(out, sort_keys=True, separators=(",", ":")))
        return 2 if out["highCriticalBlocking"] else 0
    except Refusal as exc:
        print("API image scan refused: " + str(exc) + ".", file=sys.stderr)
    except (OSError, ValueError, TypeError, KeyError, RecursionError, subprocess.SubprocessError, KeyboardInterrupt):
        print("API image scan refused: unavailable-or-malformed.", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
