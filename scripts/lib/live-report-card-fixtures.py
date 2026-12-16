"""Mint real tokens for the optional report-card acceptance in disposable Keycloak.

On a fresh localhost:8081 test realm, run after live-keycloak-fixtures.py with
the same generated bootstrap/fixture credentials. Pass a new private output
path. Stdout contains registrar, reviewer, publisher, guardian, student subject
UUIDs in that order for infra/postgres/live-report-card.sql. Set
EDUVERSE_SMOKE_REPORT_CARD_FIXTURE to the output path and run Playwright with
apps/web/playwright.report-card.config.ts. Never run against a shared realm.
"""
import json
import os
import secrets
import sys
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

# The optional mode selects the exact separate host-side loopback port only.
# Neither mode accepts an arbitrary provider origin.
verified_status = sys.argv[2:] == ["--verified-applicant-status"]
if len(sys.argv) != (3 if verified_status else 2):
    raise SystemExit("Expected a new local fixture path and optional verified-applicant-status mode.")
root = "http://127.0.0.1:18081" if verified_status else "http://127.0.0.1:8081"
realm = "/admin/realms/eduverse"

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, msg, headers, new_url):
        return None

local = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

def request(path, *, data=None, token=None, method=None):
    headers = {}
    if token:
        headers["Authorization"] = "Bearer " + token
    if isinstance(data, dict):
        headers["Content-Type"] = "application/json"
        data = json.dumps(data).encode()
    with local.open(urllib.request.Request(root + path, data=data, headers=headers, method=method), timeout=8) as result:
        raw = result.read()
        return json.loads(raw) if raw else None

def form(**fields):
    return urllib.parse.urlencode(fields).encode()

def subject(username, token):
    query = urllib.parse.urlencode({"username": username, "exact": "true"})
    users = request(realm + "/users?" + query, token=token)
    if (not isinstance(users, list) or len(users) != 1 or not isinstance(users[0], dict)
            or users[0].get("username") != username or users[0].get("enabled") is not True):
        raise ValueError("Expected one exact enabled synthetic actor.")
    return str(uuid.UUID(users[0]["id"]))

admin = request("/realms/master/protocol/openid-connect/token", data=form(
    client_id="admin-cli", grant_type="password", username="local-bootstrap",
    password=os.environ["KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD"],
))["access_token"]
student_password = secrets.token_hex(24)
student = "synthetic-report-card-student"
request(realm + "/users", token=admin, data={
    "username": student, "enabled": True, "email": student + "@example.test",
    "emailVerified": True, "firstName": "Synthetic", "lastName": "Student",
    "credentials": [{"type": "password", "value": student_password, "temporary": False}],
})
actors = {
    "registrar": ("synthetic-registrar", os.environ["EDUVERSE_SMOKE_PASSWORD"]),
    "reviewer": ("synthetic-platform-operator", os.environ["EDUVERSE_SMOKE_OPERATOR_PASSWORD"]),
    "publisher": ("synthetic-school-owner", os.environ["EDUVERSE_SMOKE_OWNER_PASSWORD"]),
    "guardian": ("synthetic-new-member", os.environ["EDUVERSE_SMOKE_INVITE_PASSWORD"]),
    "student": (student, student_password),
}
client_id = "synthetic-report-card-" + secrets.token_hex(8)
client_secret = secrets.token_hex(32)
request(realm + "/clients", token=admin, data={
    "clientId": client_id, "protocol": "openid-connect", "enabled": True,
    "standardFlowEnabled": False, "implicitFlowEnabled": False,
    "directAccessGrantsEnabled": True, "serviceAccountsEnabled": False,
    "publicClient": False, "secret": client_secret, "clientAuthenticatorType": "client-secret",
    "protocolMappers": [{
        "name": "synthetic-api-audience", "protocol": "openid-connect",
        "protocolMapper": "oidc-audience-mapper",
        "config": {"included.custom.audience": "eduverse-api", "access.token.claim": "true"},
    }],
})
match = request(realm + "/clients?" + urllib.parse.urlencode({"clientId": client_id}), token=admin)
client_uuid = str(uuid.UUID(match[0]["id"]))
try:
    subjects = {label: subject(username, admin) for label, (username, _) in actors.items()}
    if len(set(subjects.values())) != len(actors):
        raise ValueError("Synthetic actor subjects must be distinct.")
    tokens = {label: request("/realms/eduverse/protocol/openid-connect/token", data=form(
        client_id=client_id, client_secret=client_secret, grant_type="password", username=username, password=password,
    ))["access_token"] for label, (username, password) in actors.items()}
    with os.fdopen(os.open(Path(sys.argv[1]), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w", encoding="ascii") as output:
        json.dump({"tokens": tokens, "guardianSubject": subjects["guardian"]}, output)
finally:
    request(realm + "/clients/" + client_uuid, token=admin, method="DELETE")
print(*subjects.values())
