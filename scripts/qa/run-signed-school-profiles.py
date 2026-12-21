#!/usr/bin/env python3
"""Run three-school API acceptance with disposable, loopback Keycloak only."""

import json
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlencode
from urllib.request import build_opener, HTTPRedirectHandler, ProxyHandler, Request
from xml.etree import ElementTree
import uuid

VERSION = "26.8.2"
USERS = ("river", "sky", "grove", "curriculum-reviewer")
REALM = "synthetic-school-profiles"
CLIENT = "profile-fixture"
AUDIENCE = "eduverse-api"
class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, response, code, message, headers, url):
        return None


OPENER = build_opener(ProxyHandler({}), NoRedirect())


def fail(message):
    raise SystemExit(f"Signed school profiles: {message}")


def receive(url, *, data=None):
    with OPENER.open(Request(url, data=data), timeout=4) as response:
        payload = response.read(32769)
    if len(payload) > 32768:
        fail("fixture response exceeded its size bound")
    return json.loads(payload)


def run(keycloak, maven_args):
    repo = Path(__file__).resolve().parents[2]
    java_home = Path(os.environ.get("JAVA_HOME", "/unavailable"))
    if not (java_home / "bin" / "javac").is_file():
        fail("Java 21 JDK must be selected explicitly")
    if not (keycloak / "bin" / "kc.sh").is_file() or (keycloak / "version.txt").read_text().strip() != f"Keycloak - Version {VERSION}":
        fail(f"an approved Keycloak {VERSION} extraction is required")
    if not re.fullmatch(r"jdbc:postgresql://127\.0\.0\.1:[1-9][0-9]{0,4}/eduverse_test", os.environ.get("EDU_DB_URL", "")):
        fail("requires a fresh disposable loopback eduverse_test database")
    if os.environ.get("EDU_RUN_PG_TESTS") != "true" or os.environ.get("EDU_DB_USER") != "edu_app" \
            or os.environ.get("EDU_MIGRATION_USER") != "edu_migrate":
        fail("requires synthetic PostgreSQL fixture credentials and the native PG test gate")
    if not os.environ.get("EDU_DB_PASSWORD") or not os.environ.get("EDU_MIGRATION_PASSWORD"):
        fail("fixture database passwords are missing")

    with tempfile.TemporaryDirectory(prefix="eduverse-school-profiles-") as directory:
        private = Path(directory)
        runtime = private / "keycloak"
        shutil.copytree(keycloak, runtime, ignore=shutil.ignore_patterns("data"))
        imports = runtime / "data" / "import"
        imports.mkdir(parents=True)
        passwords = {key: secrets.token_urlsafe(32) for key in USERS}
        members = [{
            "id": str(uuid.UUID(int=0xd15c2010000040008000000000000080 + index)),
            "username": key, "enabled": True, "firstName": "Synthetic", "lastName": key,
            "email": key + "@example.invalid", "emailVerified": True, "credentials": [
                {"type": "password", "value": passwords[key], "temporary": False}
            ]
        } for index, key in enumerate(USERS, 1)]
        definition = {
            "realm": REALM, "enabled": True, "sslRequired": "none",
            "registrationAllowed": False, "accessTokenLifespan": 600,
            "users": members,
            "clients": [{
                "clientId": CLIENT, "protocol": "openid-connect", "publicClient": True,
                "standardFlowEnabled": False, "directAccessGrantsEnabled": True,
                "protocolMappers": [{
                    "name": "Synthetic API audience", "protocol": "openid-connect",
                    "protocolMapper": "oidc-audience-mapper",
                    "config": {"included.custom.audience": AUDIENCE, "access.token.claim": "true"}
                }]
            }]
        }
        (imports / (REALM + "-realm.json")).write_text(json.dumps(definition), encoding="utf-8")
        with socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
        hostname = f"http://127.0.0.1:{port}"
        issuer = hostname + "/realms/" + REALM
        key_env = {"PATH": os.environ["PATH"], "JAVA_HOME": str(java_home), "HOME": directory,
                   "JAVA_OPTS_APPEND": "-XX:ActiveProcessorCount=2 -Xmx512m"}
        with (private / "keycloak.log").open("w", encoding="utf-8") as log:
            process = subprocess.Popen([str(runtime / "bin" / "kc.sh"), "start-dev", "--import-realm",
                                        "--http-host=127.0.0.1", f"--http-port={port}", f"--hostname={hostname}"],
                                       env=key_env, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
            try:
                for _ in range(65):
                    if process.poll() is not None:
                        fail(f"disposable Keycloak exited before discovery (status {process.returncode})")
                    try:
                        config = receive(issuer + "/.well-known/openid-configuration")
                        break
                    except (OSError, ValueError):
                        time.sleep(2)
                else:
                    fail("disposable Keycloak discovery timed out")
                if config.get("issuer") != issuer or config.get("jwks_uri") != issuer + "/protocol/openid-connect/certs":
                    fail("discovery returned an unexpected fixture issuer")
                tokens = {}
                try:
                    for key in USERS:
                        data = urlencode({"client_id": CLIENT, "grant_type": "password",
                                          "username": key, "password": passwords[key]}).encode()
                        tokens[key] = receive(issuer + "/protocol/openid-connect/token", data=data)["access_token"]
                except (OSError, ValueError, KeyError):
                    fail("Keycloak did not issue all four fixture bearers")
                token_file = private / "bearers.json"
                token_file.write_text(json.dumps(tokens), encoding="utf-8")
                env = dict(os.environ, EDU_OIDC_ISSUER=issuer, EDU_OIDC_AUDIENCE=AUDIENCE,
                           EDUVERSE_QA_PROFILE_SIGNED="true", EDUVERSE_QA_PROFILE_TOKEN_FILE=str(token_file))
                print("Signed school profiles: Keycloak issued four disposable access tokens.", flush=True)
                report = repo / "apps/api/target/surefire-reports/TEST-com.eduverse.SchoolProfilesPostgresTest.xml"
                started = time.time_ns()
                subprocess.run(maven_args + ["-f", "apps/api/pom.xml", "-Dtest=SchoolProfilesPostgresTest",
                                             "-Dsurefire.failIfNoSpecifiedTests=true", "test"],
                               env=env, cwd=repo, check=True, timeout=300)
                if not report.is_file() or report.stat().st_mtime_ns < started or report.stat().st_size > 2_000_000:
                    fail("fresh bounded Surefire report not found")
                suite = ElementTree.parse(report).getroot()
                cases = suite.findall("testcase")
                if (suite.get("tests") != "1" or any(suite.get(k) != "0" for k in ("errors", "failures", "skipped"))
                    or len(cases) != 1 or cases[0].get("name") != "threeProfilesIsolateMembershipModulesAndLearnersInOneApplication"
                    or any(child.tag in {"skipped", "failure", "error"} for child in cases[0])):
                    fail("required signed acceptance did not complete")

            finally:
                if process.poll() is None:
                    os.killpg(process.pid, signal.SIGTERM)
                    try:
                        process.wait(timeout=12)
                    except subprocess.TimeoutExpired:
                        os.killpg(process.pid, signal.SIGKILL)
                        process.wait()


if __name__ == "__main__":
    if len(sys.argv) < 3:
        fail("usage: run-signed-school-profiles.py KEYCLOAK_DIR MVN [MAVEN_OPTIONS...]")
    os.umask(0o077)
    run(Path(sys.argv[1]).resolve(strict=True), sys.argv[2:])
