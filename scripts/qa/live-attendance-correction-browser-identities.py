"""Read only four expected disposable realm user IDs. Never emit tokens or credentials."""
import json
import os
import re
import sys
import urllib.parse
import urllib.request
import uuid

if len(sys.argv) != 1:
    raise SystemExit("No external arguments accepted")
root = "http://127.0.0.1:8081"

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, msg, headers, new_url):
        return None

local = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

def read(path, data=None, bearer=None):
    headers = {"Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    if bearer is not None:
        headers["Authorization"] = "Bearer " + bearer
    with local.open(urllib.request.Request(root + path, headers=headers, data=data), timeout=8) as result:
        if result.status != 200:
            raise ValueError("Unexpected response")
        raw = result.read(65537)
        if len(raw) > 65536:
            raise ValueError("Oversized private identity response")
        return json.loads(raw)

try:
    password = os.environ["KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD"]
    if not re.fullmatch(r"[a-f0-9]{64}", password):
        raise ValueError("Expected disposable bootstrap credential")
    body = urllib.parse.urlencode({"client_id":"admin-cli","grant_type":"password",
        "username":"local-bootstrap","password":password}).encode("ascii")
    token = read("/realms/master/protocol/openid-connect/token", body)["access_token"]
    expected = (("synthetic-registrar","registrar@example.test"),
        ("synthetic-platform-operator","platform@example.test"),
        ("synthetic-new-member","new-member@example.test"),
        ("synthetic-school-owner","school-owner@example.test"))
    identities = []
    for username, email in expected:
        query = urllib.parse.urlencode({"username":username,"exact":"true"})
        rows = read("/admin/realms/eduverse/users?" + query, bearer=token)
        if not isinstance(rows,list) or len(rows) != 1:
            raise ValueError("Expected one exact synthetic user")
        subject = rows[0]
        if subject.get("username") != username or subject.get("email") != email or subject.get("enabled") is not True or subject.get("emailVerified") is not True:
            raise ValueError("Expected verified synthetic identity")
        raw = subject["id"]
        parsed = str(uuid.UUID(raw))
        if raw != parsed or parsed == "00000000-0000-0000-0000-000000000000":
            raise ValueError("Expected canonical synthetic subject")
        identities.append(parsed)
    if len(set(identities)) != 4:
        raise ValueError("Expected isolated identities")
    print(*identities)  # private launcher capture only
except Exception:
    raise SystemExit("Exact disposable attendance correction identities unavailable") from None
