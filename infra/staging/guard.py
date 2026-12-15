#!/usr/bin/env python3
"""Offline configuration preflight. Never opens a network connection or runs Compose."""

import argparse
import base64
import os
import re
import ssl
import stat
import sys
from pathlib import Path
from urllib.parse import urlsplit


FILES = {
    "STAGE_SESSION_KEY_FILE": 1000,
    "STAGE_OIDC_SECRET_FILE": 1000,
    "STAGE_DB_PASSWORD_FILE": 10001,
    "STAGE_DB_CA_FILE": 10001,
}
KEYS = {
    "STAGE_SCOPE", "STAGE_PLATFORM", "STAGE_WEB_IMAGE", "STAGE_API_IMAGE", "STAGE_WEB_ORIGIN",
    "STAGE_OIDC_ISSUER", "STAGE_OIDC_CLIENT_ID", "STAGE_OIDC_AUDIENCE",
    "STAGE_DB_HOST", *FILES,
}
# Match Docker Distribution repository components, not just their alphabet.
IMAGE_COMPONENT = r"[a-z0-9]+(?:(?:\.|_{1,2}|-+)[a-z0-9]+)*"
IMAGE = re.compile(r"(?P<registry>[a-z0-9.-]+)(?::(?P<port>[0-9]{1,5}))?/"
                   rf"{IMAGE_COMPONENT}(?:/{IMAGE_COMPONENT})*@sha256:(?P<hash>[0-9a-f]{{64}})")
LABEL = re.compile(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?")
CHECKOUT = Path(__file__).resolve().parents[2]
MAX_MOUNT_BYTES = 131072
MAX_CONFIG_BYTES = 32768
PLATFORMS = frozenset({"linux/amd64", "linux/arm64"})


class ConfigurationError(ValueError):
    """A diagnostic written without displaying operator values."""


def fail(name, rule):
    raise ConfigurationError(f"{name}: {rule}")


def config(path):
    if not path.is_absolute():
        path = Path.cwd() / path
    if path.anchor != "/" or ".." in path.parts or not path.name or path.is_relative_to(CHECKOUT):
        fail("config", "use a non-symlink file outside the checkout")
    try:
        with os.fdopen(open_mount(path), "rb") as handle:
            info = os.fstat(handle.fileno())
            if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= MAX_CONFIG_BYTES:
                fail("config", "expected a nonempty regular file up to 32 KiB")
            data = handle.read(MAX_CONFIG_BYTES + 1)
            if len(data) != info.st_size or mount_version(os.fstat(handle.fileno())) != mount_version(info):
                fail("config", "file changed during inspection")
    except OSError:
        fail("config", "cannot inspect non-symlink env file")

    result = {}
    lines = data.decode("utf-8").replace("\r\n", "\n").split("\n")
    for number, line in enumerate(lines, 1):
        if any(ord(ch) < 32 or 127 <= ord(ch) <= 159 or ch in "\u2028\u2029" for ch in line):
            fail(f"config line {number}", "use LF or CRLF line endings and no control characters")
        if not line or line.startswith("#"):
            continue
        key, eq, value = line.partition("=")
        if eq != "=" or key not in KEYS or key in result:
            fail(f"config line {number}", "unknown, malformed, or repeated setting")
        if not re.fullmatch(r"[A-Za-z0-9_.:/@-]+", value):
            fail(key, "expected a nonempty literal; unset values, whitespace, and expansions are rejected")
        result[key] = value
    if missing := KEYS.difference(result):
        fail("config", "missing settings: " + ", ".join(sorted(missing)))
    return result


def fqdn(host):
    labels = host.split(".")
    return (len(host) <= 253 and len(labels) > 1 and labels[-1][0:1].isalpha()
            and labels[-1] not in {"local", "localhost", "test", "invalid", "example"}
            and all(LABEL.fullmatch(label) for label in labels))


def https_url(key, value, allow_path):
    parsed = urlsplit(value)
    if (parsed.scheme != "https" or not fqdn(parsed.netloc)
            or (parsed.path != "" and not allow_path)
            or (allow_path and parsed.path and
                not all(re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9_.-]*", segment)
                        for segment in parsed.path[1:].split("/")))):
        fail(key, "expected a canonical HTTPS DNS origin or issuer without custom ports or credentials")
    return parsed.netloc


def open_mount(path):
    # Open each directory relative to its checked parent, without following
    # symlinks. O_PATH on Linux does not require directory read permission.
    directory = (getattr(os, "O_PATH", os.O_RDONLY) | os.O_DIRECTORY
                 | os.O_NOFOLLOW | os.O_CLOEXEC)
    parent = os.open("/", directory)
    try:
        for part in path.parts[1:-1]:
            child = os.open(part, directory, dir_fd=parent)
            os.close(parent)
            parent = child
        return os.open(path.name, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK,
                       dir_fd=parent)
    finally:
        os.close(parent)


def mount_version(info):
    return (info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_nlink,
            info.st_size, info.st_mtime_ns, info.st_ctime_ns)


def checked_file(key, value, uid):
    path = Path(value)
    if (path.anchor != "/" or str(path) != value or ".." in path.parts or not path.name
            or path.is_relative_to(CHECKOUT)):
        fail(key, "use a canonical absolute non-symlink path outside the checkout")
    try:
        with os.fdopen(open_mount(path), "rb") as handle:
            info = os.fstat(handle.fileno())
            if (not stat.S_ISREG(info.st_mode) or info.st_uid != uid
                    or stat.S_IMODE(info.st_mode) != 0o400 or info.st_nlink != 1):
                fail(key, f"expected a regular mode-0400 file owned by container UID {uid} (unmapped Linux host)")
            if not 0 < info.st_size <= MAX_MOUNT_BYTES:
                fail(key, "unexpected file size")
            data = handle.read(MAX_MOUNT_BYTES + 1)
            if len(data) != info.st_size or mount_version(os.fstat(handle.fileno())) != mount_version(info):
                fail(key, "mounted file changed during inspection")
    except OSError:
        fail(key, "cannot inspect non-symlink mounted file (check path and host access)")
    return data, (info.st_dev, info.st_ino)


def check_credential(key, payload):
    data = payload.removesuffix(b"\n")
    if key == "STAGE_SESSION_KEY_FILE":
        if (not re.fullmatch(rb"[A-Za-z0-9_-]{43}", data)
                or base64.urlsafe_b64encode(base64.urlsafe_b64decode(data + b"=")).rstrip(b"=") != data
                or len(set(data)) < 12):
            fail(key, "use a freshly generated 32-byte key, encoded as unpadded base64url")
    elif not re.fullmatch(rb"[!-~]{24,1024}", data) or len(set(data)) < 12:
        fail(key, "use a unique generated credential, one printable line of 24–1024 bytes")
    return data


def validate(path):
    env = config(path)
    if env["STAGE_SCOPE"] != "synthetic-staging-only":
        fail("STAGE_SCOPE", "only synthetic-staging-only is allowed")
    if env["STAGE_PLATFORM"] not in PLATFORMS:
        fail("STAGE_PLATFORM", "use the reviewed image-pair platform: linux/amd64 or linux/arm64")
    for key in ("STAGE_WEB_IMAGE", "STAGE_API_IMAGE"):
        image = IMAGE.fullmatch(env[key])
        if (not image or not fqdn(image["registry"])
                or len(set(image["hash"])) < 8):
            fail(key, "use a registry-qualified untagged image pinned to a reviewed SHA-256 digest")
        port = image["port"]
        if port is not None and not 1 <= int(port) <= 65535:
            fail(key, "registry port must be between 1 and 65535")
    if env["STAGE_WEB_IMAGE"].split("@")[1] == env["STAGE_API_IMAGE"].split("@")[1]:
        fail("images", "expected separate reviewed web and API image digests")

    web = https_url("STAGE_WEB_ORIGIN", env["STAGE_WEB_ORIGIN"], allow_path=False)
    issuer = https_url("STAGE_OIDC_ISSUER", env["STAGE_OIDC_ISSUER"], allow_path=True)
    database = env["STAGE_DB_HOST"]
    if not fqdn(database) or len({web, issuer, database}) != 3:
        fail("hosts", "web, OIDC, and managed DB must use three distinct DNS hostnames")
    if not all(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}", env[key])
               for key in ("STAGE_OIDC_CLIENT_ID", "STAGE_OIDC_AUDIENCE")):
        fail("OIDC", "invalid staging client ID or token audience")
    if env["STAGE_OIDC_CLIENT_ID"] == env["STAGE_OIDC_AUDIENCE"]:
        fail("OIDC", "the web client and the API audience must be separate")

    files = {key: checked_file(key, env[key], uid) for key, uid in FILES.items()}
    if len({inode for _, inode in files.values()}) != len(FILES):
        fail("secret files", "each mount needs its own file")
    credentials = [check_credential(key, payload)
                   for key, (payload, _) in files.items() if key != "STAGE_DB_CA_FILE"]
    if len(set(credentials)) != len(credentials):
        fail("secret files", "credentials must not be reused")
    try:
        pem = files["STAGE_DB_CA_FILE"][0]
        if not re.fullmatch(rb"(?:\s*-----BEGIN CERTIFICATE-----\r?\n"
                            rb"[A-Za-z0-9+/=\r\n]+-----END CERTIFICATE-----\s*)+", pem):
            fail("STAGE_DB_CA_FILE", "expected a PEM bundle containing certificates only")
        trust = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        trust.load_verify_locations(cadata=pem.decode("ascii"))
        stats = trust.cert_store_stats()
        if not stats["x509_ca"] or stats["x509"] != stats["x509_ca"]:
            fail("STAGE_DB_CA_FILE", "expected CA certificates only, not endpoint certificates")
    except (OSError, ssl.SSLError):
        fail("STAGE_DB_CA_FILE", "invalid CA bundle")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--env-file", required=True, type=Path)
    path = parser.parse_args().env_file
    try:
        validate(path)
    except ConfigurationError as err:
        print(f"Staging configuration refused: {err}", file=sys.stderr)
        return 1
    except ValueError:
        print("Staging configuration refused: invalid encoding or configuration value", file=sys.stderr)
        return 1
    except OSError:
        print("Staging configuration refused: cannot read env file", file=sys.stderr)
        return 1
    print("Synthetic staging inputs passed offline checks. No build, connection, or deployment was made.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
