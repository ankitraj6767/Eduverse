"""Prepare identities and exact JWT controls for the disposable live suite."""
import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

# The optional mode selects the exact separate host-side loopback port only.
# Neither mode accepts an arbitrary provider origin.
verified_status = sys.argv[2:] == ["--verified-applicant-status"]
admission_lifecycle = sys.argv[2:] == ["--admission-lifecycle"]
transport_lifecycle = sys.argv[2:] == ["--standard-transport-lifecycle"]
if len(sys.argv) != (3 if verified_status or admission_lifecycle or transport_lifecycle else 2):
    raise SystemExit("Expected a local fixture path and optional known fixture mode.")
root = "http://127.0.0.1:18081" if verified_status else "http://127.0.0.1:8081"
realms = "/admin/realms/eduverse"

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, msg, headers, new_url):
        return None

opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

def request(path, data=None, token=None):
    headers = {}
    if isinstance(data, (dict, list)):
        data = json.dumps(data).encode()
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = "Bearer " + token
    with opener.open(urllib.request.Request(root + path, data=data, headers=headers), timeout=8) as result:
        raw = result.read()
        return json.loads(raw) if raw else None

form = urllib.parse.urlencode({
    "client_id": "admin-cli",
    "grant_type": "password",
    "username": "local-bootstrap",
    "password": os.environ["KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD"],
}).encode()
token = request("/realms/master/protocol/openid-connect/token", form)["access_token"]

def create(username, email, password):
    request(realms + "/users", {
        "username": username, "enabled": True, "email": email, "emailVerified": not (verified_status and username == "synthetic-platform-operator"),
        "firstName": "Synthetic", "lastName": "Acceptance",
        "credentials": [{"type": "password", "value": password, "temporary": False}],
    }, token)
    lookup = urllib.parse.urlencode({"username": username, "exact": "true"})
    users = request(realms + "/users?" + lookup, token=token)
    return str(uuid.UUID(users[0]["id"]))

registrar = create("synthetic-registrar", "registrar@example.test", os.environ["EDUVERSE_SMOKE_PASSWORD"])
create("synthetic-new-member", "new-member@example.test", os.environ["EDUVERSE_SMOKE_INVITE_PASSWORD"])
operator = create("synthetic-platform-operator", "platform@example.test", os.environ["EDUVERSE_SMOKE_OPERATOR_PASSWORD"])
create("synthetic-school-owner", "school-owner@example.test", os.environ["EDUVERSE_SMOKE_OWNER_PASSWORD"])
if not transport_lifecycle:
    role = request(realms + "/roles/eduverse-platform-admin", token=token)
    request(realms + "/users/" + operator + "/role-mappings/realm", [role], token)
if verified_status or admission_lifecycle or transport_lifecycle:
    # These lanes use only genuine short-lived tokens from the disposable
    # realm's signing service. It does not install the browser matrix key.
    print(registrar, operator)
    raise SystemExit(0)
# Willow has its own, non-interactive synthetic identity.
willow = create("synthetic-willow-registrar", "willow-registrar@example.test", uuid.uuid4().hex)

def openssl(*args, **kwargs):
    return subprocess.run(["openssl", *args], check=True, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, timeout=12, **kwargs).stdout

def encoded(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")

def compact(value):
    return encoded(json.dumps(value, separators=(",", ":")).encode())

def rsa_key():
    key = tempfile.TemporaryFile()
    key.write(openssl("genpkey", "-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:2048"))
    key.flush()
    key.seek(0)
    return key

issuer = "http://localhost:8081/realms/eduverse"
with rsa_key() as trusted, rsa_key() as untrusted:
    # Register only with this disposable Keycloak, not the repository import or
    # any real identity provider. Browser logins continue using Keycloak discovery.
    realm_id = request(realms, token=token)["id"]
    request(realms + "/components", {
        "name": "synthetic-jwt-matrix",
        "parentId": realm_id,
        "providerId": "rsa",
        "providerType": "org.keycloak.keys.KeyProvider",
        "config": {"priority": ["2000"], "enabled": ["true"], "active": ["true"],
                   "algorithm": ["RS256"], "privateKey": [trusted.read().decode("ascii")]},
    }, token)
    key_path = f"/proc/self/fd/{trusted.fileno()}"
    trusted.seek(0)
    modulus_output = openssl("rsa", "-in", key_path, "-noout", "-modulus", pass_fds=(trusted.fileno(),))
    modulus = encoded(bytes.fromhex(modulus_output.decode("ascii").strip().split("=", 1)[1]))
    kid = None
    for _ in range(12):
        keys = request("/realms/eduverse/protocol/openid-connect/certs")["keys"]
        kid = next((key["kid"] for key in keys if key.get("n") == modulus and key.get("alg") == "RS256"), None)
        if kid:
            break
        time.sleep(1)
    if not kid:
        raise RuntimeError("Synthetic RSA key is absent from realm JWKS")

    now = int(time.time())
    default_claims = {"sub": registrar, "iss": issuer, "aud": "eduverse-api", "iat": now - 600, "exp": now + 1200}

    def sign(key=trusted, **claims):
        plain = (compact({"alg": "RS256", "typ": "JWT", "kid": kid}) + "." +
                 compact(default_claims | claims)).encode("ascii")
        key.seek(0)
        signature = openssl("dgst", "-sha256", "-sign", f"/proc/self/fd/{key.fileno()}",
                            pass_fds=(key.fileno(),), input=plain)
        return plain.decode("ascii") + "." + encoded(signature)

    variants = {
        "cedar": sign(),
        "willow": sign(sub=willow),
        "wrongSignature": sign(key=untrusted),
        "wrongIssuer": sign(iss="https://different-issuer.example.test/realms/eduverse"),
        "wrongAudience": sign(aud="not-eduverse-api"),
        "expired": sign(exp=now - 300),  # comfortably beyond the validator's clock skew
    }
    with os.fdopen(os.open(Path(sys.argv[1]), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w", encoding="ascii") as fixture:
        json.dump(variants, fixture)
print(registrar, operator, willow)
