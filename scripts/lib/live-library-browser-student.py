"""Set the optional library browser learner's password on disposable localhost Keycloak.

Call after live-report-card-fixtures.py, passing random 64-hex
EDUVERSE_SMOKE_LIBRARY_STUDENT_PASSWORD in the environment. The browser uses the
same key. No secrets are printed. Don't use this against a shared realm.
"""
import json
import os
import re
import urllib.parse
import urllib.request
import uuid

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, msg, headers, new_url):
        return None

opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
base = "http://127.0.0.1:8081"

def request(path, method="GET", data=None, headers=None):
    req = urllib.request.Request(base + path, data=data, headers=headers or {}, method=method)
    with opener.open(req, timeout=8) as response:
        raw = response.read()
        return json.loads(raw) if raw else None

password = os.environ["EDUVERSE_SMOKE_LIBRARY_STUDENT_PASSWORD"]
if not re.fullmatch("[a-f0-9]{64}", password):
    raise RuntimeError("A generated 64-hex synthetic learner credential is required")
form = urllib.parse.urlencode({
    "client_id": "admin-cli", "grant_type": "password", "username": "local-bootstrap",
    "password": os.environ["KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD"],
}).encode()
token = request("/realms/master/protocol/openid-connect/token", "POST", data=form)["access_token"]
headers = {"Authorization": "Bearer " + token}
query = urllib.parse.urlencode({"username": "synthetic-report-card-student", "exact": "true"})
users = "/admin/realms/eduverse/users"
student = str(uuid.UUID(request(users + "?" + query, headers=headers)[0]["id"]))
request(users + "/" + student + "/reset-password", "PUT", headers={**headers, "Content-Type": "application/json"},
        data=json.dumps({"type": "password", "value": password, "temporary": False}).encode())
