"""Create two distinct verified synthetic guardian identities in a disposable realm only."""
import json
import os
import re
import urllib.parse
import urllib.request
import uuid

ROOT = "http://127.0.0.1:8081"
USERS = "/admin/realms/eduverse/users"
ACTORS = (("synthetic-cedar-guardian", "cedar-guardian@example.test", "EDUVERSE_SMOKE_CEDAR_GUARDIAN_PASSWORD"),
          ("synthetic-willow-guardian", "willow-guardian@example.test", "EDUVERSE_SMOKE_WILLOW_GUARDIAN_PASSWORD"))


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, msg, headers, new_url):
        return None


def provision():
    passwords = [os.environ[actor[2]] for actor in ACTORS]
    bootstrap = os.environ["KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD"]
    if len(set(passwords)) != 2 or any(not re.fullmatch("[0-9a-f]{40}", p) for p in passwords) or not re.fullmatch("[0-9a-f]{64}", bootstrap):
        raise ValueError("Expected freshly generated disposable independent fixture credentials.")
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

    def request(path, content=None, kind=None, token=None):
        headers = {} if kind is None else {"Content-Type": kind}
        if token:
            headers["Authorization"] = "Bearer " + token
        with opener.open(urllib.request.Request(ROOT + path, data=content, headers=headers), timeout=8) as reply:
            body = reply.read(16385)
            if len(body) > 16384:
                raise ValueError("Unexpected fixture response size.")
            return reply.status, json.loads(body) if body else None

    _, auth = request("/realms/master/protocol/openid-connect/token", urllib.parse.urlencode({
        "client_id": "admin-cli", "grant_type": "password", "username": "local-bootstrap",
        "password": bootstrap,
    }).encode(), "application/x-www-form-urlencoded")
    token = auth["access_token"]
    if not isinstance(token, str) or not token:
        raise ValueError("Missing disposable bootstrap token.")
    subjects = []
    for (username, email, _), password in zip(ACTORS, passwords):
        result, _ = request(USERS, json.dumps({
            "username": username, "email": email, "emailVerified": True, "enabled": True,
            "firstName": "Synthetic", "lastName": "Guardian",
            "credentials": [{"type": "password", "value": password, "temporary": False}],
        }).encode(), "application/json", token)
        if result != 201:
            raise ValueError("Could not create the isolated guardian.")
        _, rows = request(USERS + "?" + urllib.parse.urlencode({"username": username, "exact": "true"}), token=token)
        if not isinstance(rows, list) or len(rows) != 1:
            raise ValueError("Could not verify the one isolated guardian.")
        row = rows[0]
        if row["username"] != username or row["email"] != email or row["emailVerified"] is not True or row["enabled"] is not True:
            raise ValueError("Guardian identity was not the exact enabled fixture.")
        if str(uuid.UUID(row["id"])) != row["id"]:
            raise ValueError("Unexpected guardian subject.")
        subjects.append(row["id"])
    if len(set(subjects)) != 2:
        raise ValueError("Expected two distinct guardian subjects.")
    print(*subjects)



if __name__ == "__main__":
    try:
        provision()
    except Exception:
        raise SystemExit("Two-guardian fixture could not be verified.") from None
