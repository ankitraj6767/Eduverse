# Private fictional demo: read-only local smoke

Run this after following the [local setup](../README.md#run-locally), seeding the fictional `cedar-school`, and starting Web on loopback. This is for the root Compose demo, not the managed staging template or the protected live test launcher.

The check uses only fixed loopback `GET` requests, with no credentials, proxy, redirect following, response-body output or infrastructure changes. It expects the local Keycloak issuer, API aggregate status `UP`, the exact fictional school slug, and an HTTP 200 HTML response from the Web workspace. An HTTP redirect or 4xx/5xx response is not a pass. Run from a terminal with Python 3:

```sh
python3 -I - <<'PY'
import http.client
import json
import sys

checks = (
    ("Keycloak discovery", 8081, "/realms/eduverse/.well-known/openid-configuration",
     {"issuer": "http://localhost:8081/realms/eduverse"}),
    ("API health", 8080, "/actuator/health", {"status": "UP"}),
    ("API fictional school", 8080, "/api/v1/public/schools/cedar-school",
     {"slug": "cedar-school"}),
    ("Web workspace", 3000, "/workspace", None),
)

def check(port, path, expected):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=4)
    try:
        accepted = ("text/html",) if expected is None else ("application/json",)
        if path == "/actuator/health":
            accepted += ("application/vnd.spring-boot.actuator.v3+json",)
        conn.request("GET", path, headers={"Host": f"localhost:{port}", "Accept": ", ".join(accepted)})
        with conn.getresponse() as reply:
            media = reply.getheader("Content-Type", "").split(";")[0].strip().lower()
            if reply.status != 200 or reply.getheader("Location") is not None or media not in accepted:
                return False
            if expected is None:
                return True
            body = reply.read(65537)
            if not 0 < len(body) <= 65536:
                return False
            data = json.loads(body)
            return isinstance(data, dict) and all(data.get(key) == value for key, value in expected.items())
    except (OSError, ValueError, http.client.HTTPException):
        return False
    finally:
        conn.close()

all_ok = True
for label, port, path, expected in checks:
    ok = check(port, path, expected)
    print(f"{label}: {'OK' if ok else 'not verified'}")
    all_ok = all_ok and ok
sys.exit(0 if all_ok else 1)
PY
```

Only fixed labels are printed. A nonzero exit means at least one check was not verified. Each connection has a four-second socket timeout, not a four-second total deadline. A pass is only a local HTTP smoke result: it does not prove authenticated sign-in, migrations or grants beyond the sampled read, tenant isolation, network isolation, mobile access, staging readiness or that anything was deployed.
