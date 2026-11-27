"""Create one net-new verified learner in the disposable V101/V102 loopback realm.

Run with that runner's random bootstrap password and a new output path in its owned
0700 directory. Stdout is only the synthetic subject UUID for the owner-only V103 SQL.
Existing signed V101/V102 fixtures are not changed. Never run against a shared realm.
"""
import json
import os
from pathlib import Path
import secrets
import stat
import sys
import urllib.parse
import urllib.request
import uuid

ROOT = "http://127.0.0.1:8081"
ADMIN_REALM = "/admin/realms/eduverse"
TOKEN = "/realms/eduverse/protocol/openid-connect/token"
LIMIT = 64 * 1024


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, new_url):
        return None


LOCAL = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())


def call(path, data=None, token=None, method=None):
    if not path.startswith("/") or path.startswith("//"):
        raise ValueError("local path required")
    headers = {"Authorization": "Bearer " + token} if token else {}
    if isinstance(data, dict):
        headers["Content-Type"] = "application/json"
        data = json.dumps(data).encode("ascii")
    elif data is not None:
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    req = urllib.request.Request(ROOT + path, data=data, headers=headers, method=method)
    with LOCAL.open(req, timeout=8) as response:
        raw = response.read(LIMIT + 1)
        if len(raw) > LIMIT:
            raise ValueError("oversized fixture response")
        return json.loads(raw) if raw else None


def form(**fields):
    return urllib.parse.urlencode(fields).encode("ascii")


def exact_path(argument):
    chosen = Path(argument).absolute()
    parent = chosen.parent
    info = parent.stat(follow_symlinks=False)
    if (not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077
            or parent.resolve(strict=True) != parent or chosen.exists() or chosen.is_symlink()):
        raise ValueError("new private fixture path required")
    return chosen


def find_one(collection, key, value, admin):
    params = urllib.parse.urlencode({key: value, "exact": "true"})
    answer = call(ADMIN_REALM + "/" + collection + "?" + params, token=admin)
    matches = [item for item in answer if item.get(key) == value]
    if len(matches) != 1:
        raise ValueError("one fixture record required")
    return str(uuid.UUID(matches[0]["id"]))


def run(argument):
    if os.getuid() == 0:
        raise ValueError("non-root disposable runner required")
    output = exact_path(argument)
    admin = call("/realms/master/protocol/openid-connect/token", form(
        client_id="admin-cli", grant_type="password", username="local-bootstrap",
        password=os.environ["KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD"],
    ))["access_token"]
    username = "synthetic-v103-learner-" + secrets.token_hex(6)
    password = secrets.token_hex(24)
    call(ADMIN_REALM + "/users", {
        "username": username, "enabled": True, "email": username + "@example.test",
        "emailVerified": True, "firstName": "Synthetic", "lastName": "Learner",
        "credentials": [{"type": "password", "value": password, "temporary": False}],
    }, token=admin)
    client = "synthetic-v103-homework-" + secrets.token_hex(6)
    secret = secrets.token_hex(32)
    call(ADMIN_REALM + "/clients", {
        "clientId": client, "protocol": "openid-connect", "enabled": True,
        "standardFlowEnabled": False, "implicitFlowEnabled": False, "directAccessGrantsEnabled": True,
        "serviceAccountsEnabled": False, "publicClient": False, "secret": secret,
        "clientAuthenticatorType": "client-secret",
        "protocolMappers": [{
            "name": "synthetic-api-audience", "protocol": "openid-connect", "protocolMapper": "oidc-audience-mapper",
            "config": {"included.custom.audience": "eduverse-api", "access.token.claim": "true"},
        }],
    }, token=admin)
    client_uuid = find_one("clients", "clientId", client, admin)
    try:
        subject = find_one("users", "username", username, admin)
        signed = call(TOKEN, form(client_id=client, client_secret=secret, grant_type="password",
                                  username=username, password=password))["access_token"]
    finally:
        call(ADMIN_REALM + "/clients/" + client_uuid, token=admin, method="DELETE")
    with os.fdopen(os.open(output, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600), "w",
                   encoding="ascii") as handle:
        json.dump({"tokens": {"learner": signed}}, handle)
    print(subject)


if __name__ == "__main__":
    try:
        if len(sys.argv) != 2:
            raise ValueError("a new private output path is required")
        run(sys.argv[1])
    except Exception:
        # Never print server replies, token values, passwords, user profiles or client secrets.
        raise SystemExit("Could not create the isolated verified learner signer.") from None
