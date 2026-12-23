#!/usr/bin/env python3
"""Exact same-learner student lifecycle signed rehearsal; disposable loopback only."""

import argparse
import base64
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
USERS = ("river", "sky", "grove", "curriculum-reviewer", "learner", "peer")
REALM = "synthetic-school-profiles"
CLIENT = "profile-fixture"
AUDIENCE = "eduverse-api"
class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, response, code, message, headers, url):
        return None


OPENER = build_opener(ProxyHandler({}), NoRedirect())


def fail(message):
    raise SystemExit(f"Signed student lifecycle: {message}")


def receive(url, *, data=None):
    with OPENER.open(Request(url, data=data), timeout=4) as response:
        payload = response.read(32769)
    if len(payload) > 32768:
        fail("fixture response exceeded its size bound")
    return json.loads(payload)


TEST = "SignedStudentLifecycleTest"
CASE = "exactAdmittedLearnerReachesReleasedReportWithoutPeerOrHistoricalMutation"
PINS = {
    "apps/api/src/test/java/com/eduverse/SignedStudentLifecycleTest.java": "215a860db764230ef26cfdd9998547e600836417",
    "scripts/qa/run-signed-school-profiles.py": "002d9af4f7e7470497266e86fdb5c5bdbafa41ee",
    "infra/postgres/01-role.sh": "7057d4cd9ae045bd2fc90935f2c947faa53406ff",
}


def git(repo, *args):
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null",
               GIT_NO_REPLACE_OBJECTS="1", GIT_TERMINAL_PROMPT="0", LC_ALL="C")
    return subprocess.run(["/usr/bin/git", "-C", str(repo), "-c", "core.hooksPath=/dev/null", *args],
                          env=env, capture_output=True, check=True, timeout=15).stdout


def require_checkout(repo, head, api_tree):
    if not all(re.fullmatch(r"[0-9a-f]{40}", p) for p in (head, api_tree)):
        fail("full reviewed immutable source and API tree pins required")
    try:
        if (git(repo, "rev-parse", "--verify", "HEAD").decode().strip() != head
                or git(repo, "rev-parse", head + ":apps/api").decode().strip() != api_tree
                or git(repo, "status", "--porcelain=v1", "--untracked-files=all")):
            fail("approved checkout or API tree differs")
        for path, pin in PINS.items():
            if git(repo, "rev-parse", head + ":" + path).decode().strip() != pin:
                fail("retained reviewed input changed")
    except (OSError, subprocess.SubprocessError, UnicodeError):
        fail("source verification failed")


def require_db(env):
    url = re.fullmatch(r"jdbc:postgresql://127\.0\.0\.1:([1-9][0-9]{0,4})/eduverse_test", env.get("EDU_DB_URL", ""))
    if (not url or not 1 <= int(url.group(1)) <= 65535
            or env.get("EDU_RUN_PG_TESTS") != "true" or env.get("EDU_DB_USER") != "edu_app"
            or env.get("EDU_MIGRATION_USER") != "edu_migrate"
            or not env.get("EDU_DB_PASSWORD") or not env.get("EDU_MIGRATION_PASSWORD")):
        fail("fresh disposable PostgreSQL fixture required")
    psql = shutil.which("psql")
    if not psql:
        fail("local PostgreSQL client unavailable")
    def probe(role, password, query):
        command = [psql, "-X", "-qAt", "-w", "-h", "127.0.0.1", "-p", url.group(1),
                   "-d", "eduverse_test", "-U", role, "-v", "ON_ERROR_STOP=1", "-c", query]
        try:
            result = subprocess.run(command, env={"PATH": env["PATH"], "LC_ALL": "C", "PGPASSWORD": password,
                                                   "PGCONNECT_TIMEOUT": "3", "PGSSLMODE": "disable"},
                                    capture_output=True, check=True, timeout=8)
            return result.stdout.decode("ascii").strip()
        except (OSError, UnicodeError, subprocess.SubprocessError):
            fail("disposable database preflight failed")
    if probe("edu_migrate", env["EDU_MIGRATION_PASSWORD"], """
        select current_database()||'|'||current_user||'|'||current_setting('server_version_num')||'|'||
            (select count(*) from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid=c.relnamespace
             where n.nspname not in ('pg_catalog','information_schema') and n.nspname not like 'pg_toast%'
               and c.relkind in ('r','p','v','m','f'))
        """) != "eduverse_test|edu_migrate|170012|0":
        fail("database is not the approved empty PostgreSQL 17.12 fixture")
    if probe("edu_app", env["EDU_DB_PASSWORD"], """
        select current_user||'|'||session_user||'|'||rolsuper::text||'|'||rolbypassrls::text||'|'||pg_has_role(current_user,'edu_migrate','MEMBER')::text
        from pg_roles where rolname=current_user
        """) != "edu_app|edu_app|false|false|false":
        fail("runtime role is not the separate application role")


def stop(process):
    # Each child was started in its own new session. Clean the owned whole
    # process group even if its leader has already exited (e.g. a lingering
    # forked test JVM). Reap the leader and require the group to disappear.
    pgid = process.pid
    for sig, grace in ((signal.SIGTERM, 12), (signal.SIGKILL, 5)):
        try:
            os.killpg(pgid, sig)
        except ProcessLookupError:
            process.wait(timeout=2)
            return
        deadline = time.monotonic() + grace
        while time.monotonic() < deadline:
            process.poll()
            try:
                os.killpg(pgid, 0)
            except ProcessLookupError:
                process.wait(timeout=2)
                return
            time.sleep(0.05)
    fail("owned fixture process group survived cleanup")


def require_report(report, started):
    if not report.is_file() or report.stat().st_mtime_ns < started or report.stat().st_size > 2_000_000:
        fail("fresh bounded Surefire report not found")
    suite = ElementTree.parse(report).getroot()
    cases = suite.findall("testcase")
    if (suite.tag != "testsuite" or suite.get("tests") != "1" or any(suite.get(k) != "0" for k in ("errors", "failures", "skipped"))
        or suite.get("name") != "com.eduverse." + TEST
        or len(cases) != 1 or cases[0].get("name") != CASE
        or cases[0].get("classname") != "com.eduverse." + TEST
        or any(child.tag not in {"properties", "testcase", "system-out", "system-err"} for child in suite)
        or any(child.tag not in {"system-out", "system-err"} for child in cases[0])
        or any(suite.get(attr, "0") != "0" for attr in ("flakes", "reruns", "flaky"))):
        fail("required signed acceptance did not complete")


def run(keycloak, cache, head, api_tree):
    if os.environ.get("EDUVERSE_RUN_SIGNED_STUDENT_LIFECYCLE") != "1":
        fail("explicit isolated signed-lane opt-in required")
    repo = Path(__file__).resolve().parents[2]
    require_checkout(repo, head, api_tree)
    java_home = Path(os.environ.get("JAVA_HOME", "/unavailable"))
    if not (java_home / "bin" / "javac").is_file():
        fail("approved Java 21 JDK required")
    java_version = subprocess.run([str(java_home / "bin" / "java"), "-version"],
                                  env={"PATH":os.environ["PATH"],"LC_ALL":"C"},
                                  capture_output=True, check=True, timeout=10).stderr
    if not re.search(rb'^(?:openjdk|java) version "21(?:[.][0-9]+)*(?:[+][0-9]+)?"', java_version):
        fail("approved Java 21 runtime required")
    if (not (keycloak / "bin" / "kc.sh").is_file()
            or (keycloak / "version.txt").read_text().strip() != f"Keycloak - Version {VERSION}"):
        fail(f"approved pristine Keycloak {VERSION} extraction required")
    if not cache.is_dir() or not cache.is_absolute():
        fail("fresh independently prewarmed Maven dependency cache required")
    mvn = shutil.which("mvn")
    if not mvn:
        fail("approved Maven 3.9+ required")
    require_db(os.environ)

    with tempfile.TemporaryDirectory(prefix="eduverse-school-profiles-") as directory:
        private = Path(directory)
        archive = private / "api-source.tar"
        source = private / "source"
        source.mkdir(mode=0o700)
        archive.write_bytes(git(repo, "archive", head, "apps/api"))
        subprocess.run(["/usr/bin/tar", "-xf", str(archive), "-C", str(source),
                        "--no-same-owner", "--no-same-permissions"], check=True, timeout=30,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        archive.unlink()
        settings = private / "settings.xml"
        settings.write_text('<settings xmlns="http://maven.apache.org/SETTINGS/1.2.0"/>', encoding="utf-8")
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
                    fail("Keycloak did not issue all six fixture bearers")
                try:
                    for index, key in enumerate(USERS, 1):
                        token = tokens[key]
                        if not isinstance(token, str) or len(token) > 16384 or not re.fullmatch(r"[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+", token):
                            fail("unexpected disposable token shape")
                        segment = token.split(".")[1]
                        claims = json.loads(base64.urlsafe_b64decode(segment + "=" * (-len(segment) % 4)))
                        audience = claims.get("aud")
                        expected = str(uuid.UUID(int=0xd15c2010000040008000000000000080 + index))
                        if (claims.get("iss") != issuer or claims.get("sub") != expected
                                or claims.get("email") != key + "@example.invalid" or claims.get("email_verified") is not True
                                or not (audience == AUDIENCE or isinstance(audience, list) and AUDIENCE in audience)
                                or type(claims.get("exp")) is not int
                                or not time.time() + 60 < claims["exp"] <= time.time() + 601):
                            fail("unexpected disposable token identity")
                except (TypeError, ValueError, KeyError, AttributeError):
                    fail("invalid disposable token claims")
                token_file = private / "bearers.json"
                token_file.write_text(json.dumps(tokens), encoding="utf-8")
                env = {key: os.environ[key] for key in ("PATH","EDU_RUN_PG_TESTS","EDU_DB_URL",
                       "EDU_DB_USER","EDU_DB_PASSWORD","EDU_MIGRATION_USER","EDU_MIGRATION_PASSWORD")}
                env.update(JAVA_HOME=str(java_home), HOME=directory, TMPDIR=directory, LC_ALL="C",
                           MAVEN_SKIP_RC="1", EDU_OIDC_ISSUER=issuer, EDU_OIDC_AUDIENCE=AUDIENCE,
                           EDUVERSE_QA_PROFILE_SIGNED="true", EDUVERSE_QA_PROFILE_TOKEN_FILE=str(token_file))
                print("Signed student lifecycle: Keycloak issued six disposable synthetic access tokens.", flush=True)
                report = source / "apps/api/target/surefire-reports" / ("TEST-com.eduverse." + TEST + ".xml")
                started = time.time_ns()
                with (private / "maven.log").open("w", encoding="utf-8") as build_log:
                    build = subprocess.Popen([mvn, "-o", "-B", "-s", str(settings), "-gs", str(settings),
                        "-Dmaven.repo.local=" + str(cache), "-f", "apps/api/pom.xml", "-Dtest=" + TEST,
                        "-Dsurefire.failIfNoSpecifiedTests=true", "test"], env=env, cwd=source, stdout=build_log,
                        stderr=subprocess.STDOUT, start_new_session=True)
                    try:
                        if build.wait(timeout=420) != 0:
                            fail("signed student lifecycle Maven case failed")
                    except subprocess.TimeoutExpired:
                        fail("signed student lifecycle case timed out")
                    finally:
                        stop(build)
                require_report(report, started)

            finally:
                stop(process)


if __name__ == "__main__":
    os.umask(0o077)
    def interrupted(_signum, _frame):
        fail("interrupted isolated qualification")
    signal.signal(signal.SIGTERM, interrupted)
    signal.signal(signal.SIGINT, interrupted)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reviewed_commit")
    parser.add_argument("reviewed_api_tree")
    parser.add_argument("keycloak_directory", type=Path)
    parser.add_argument("private_maven_cache", type=Path)
    args = parser.parse_args()
    try:
        run(args.keycloak_directory.resolve(strict=True), args.private_maven_cache.resolve(strict=True),
            args.reviewed_commit, args.reviewed_api_tree)
    except (OSError, ValueError, KeyError, subprocess.SubprocessError, ElementTree.ParseError):
        fail("isolated signed qualification failed")
    print("Signed student lifecycle: one passed, unskipped native case; exact owner assertions and private Keycloak cleanup completed. Caller must remove its disposable PostgreSQL instance.")
