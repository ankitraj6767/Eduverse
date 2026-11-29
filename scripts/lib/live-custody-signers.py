"""Mint five distinct signed actors for the hosted synthetic custody lane only."""
import json
import os
import re
import stat
import secrets
import sys
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

if len(sys.argv) != 2:
    raise SystemExit("Expected the private custody signer output.")
output_path = Path(sys.argv[1])
workspace = output_path.parent
if (output_path.name != "lifecycle-signers.json" or
        not re.fullmatch(r"/tmp/edu-auth-check\.[A-Za-z0-9]{6}", str(workspace)) or
        workspace.resolve() != workspace):
    raise SystemExit("Invalid custody signer workspace.")
workspace_info = workspace.stat()
if workspace_info.st_uid != os.getuid() or stat.S_IMODE(workspace_info.st_mode) != 0o700:
    raise SystemExit("The custody workspace is not private.")
root = "http://127.0.0.1:8081"
realm = "/admin/realms/eduverse"

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, msg, headers, new_url):
        return None

local = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

def request(path, *, data=None, token=None, method=None):
    headers = {}
    if token:
        headers["Authorization"] = "Bearer " + token
    if isinstance(data, (dict, list)):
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
    if len(users) != 1 or users[0].get("username") != username:
        raise ValueError("Expected one exact synthetic identity.")
    return str(uuid.UUID(users[0]["id"]))

admin = request("/realms/master/protocol/openid-connect/token", data=form(
    client_id="admin-cli", grant_type="password", username="local-bootstrap",
    password=os.environ["KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD"],
))["access_token"]
student_password = secrets.token_hex(24)
student = "synthetic-custody-delivery"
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
subjects = {label: subject(username, admin) for label, (username, _) in actors.items()}
if len(set(subjects.values())) != 5:
    raise ValueError("The custody actors must be distinct.")
scanner_role_name = "eduverse-document-scanner"
request(realm + "/roles", token=admin, data={"name": scanner_role_name})
scanner_role = request(realm + "/roles/" + scanner_role_name, token=admin)
request(realm + "/users/" + subjects["publisher"] + "/role-mappings/realm", token=admin,
        data=[scanner_role], method="POST")
client_id = "synthetic-custody-" + secrets.token_hex(8)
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
    tokens = {label: request("/realms/eduverse/protocol/openid-connect/token", data=form(
        client_id=client_id, client_secret=client_secret, grant_type="password", username=username, password=password,
    ))["access_token"] for label, (username, password) in actors.items()}
    with os.fdopen(os.open(output_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600), "w", encoding="ascii") as output:
        json.dump({"tokens": tokens, "guardianSubject": subjects["guardian"]}, output)
finally:
    request(realm + "/clients/" + client_uuid, token=admin, method="DELETE")
print(*subjects.values())  # Captured privately by the launcher; never print this to CI.
