"""Offline shape check for proposed release callback metadata, not OS or TLS proof.

Use only bounded, redacted synthetic inputs or separately approved public
association files. No network, application signing, realm changes or enablement.
"""

import argparse
import json
import re
import sys
from pathlib import Path
from urllib.parse import urlsplit

PACKAGE = "com.eduverse.eduverse_mobile"
BUNDLE = "com.eduverse.eduverseMobile"
PATH = "/oauth2redirect"
RELATION = "delegate_permission/common.handle_all_urls"
LIMIT = 128 * 1024


class InvalidCallback(ValueError):
    pass


def require(condition, reason):
    if not condition:
        raise InvalidCallback(reason)


def unique(pairs):
    result = {}
    for name, value in pairs:
        require(name not in result, "duplicate JSON field")
        result[name] = value
    return result


def invalid_constant(_):
    raise InvalidCallback("invalid JSON constant")


def read_json(path):
    with path.open("rb") as stream:
        raw = stream.read(LIMIT + 1)
    require(0 < len(raw) <= LIMIT, "input length invalid")
    return json.loads(raw.decode("utf-8"), object_pairs_hook=unique,
                      parse_constant=invalid_constant)


def check_callback(callback):
    # Review a single host, lowercase ASCII DNS name and no explicit port,
    # userinfo, escaping, trailing slash, query, fragment or wildcard.
    parsed = urlsplit(callback)
    host = parsed.hostname or ""
    labels = host.split(".")
    require(parsed.scheme == "https" and len(host) <= 253 and len(labels) >= 2
            and all(re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label)
                    for label in labels)
            and re.fullmatch(r"[a-z][a-z0-9-]*", labels[-1])
            and callback == f"https://{host}{PATH}",
            "callback is not an exact HTTPS DNS host and path")


def check_associations(android, ios, *, fingerprint, team):
    require(re.fullmatch(r"(?:[0-9A-F]{2}:){31}[0-9A-F]{2}", fingerprint),
            "expected Android fingerprint is not exact SHA-256")
    require(re.fullmatch(r"[A-Z0-9]{10}", team),
            "expected iOS application identifier prefix is malformed")
    # Narrow dedicated-host template; do not accept additional app or
    # relation statements without review. Android's installed manifest
    # and OS verification must separately restrict the exact callback path.
    require(android == [{
        "relation": [RELATION],
        "target": {
            "namespace": "android_app",
            "package_name": PACKAGE,
            "sha256_cert_fingerprints": [fingerprint],
        },
    }], "Android association does not match the reviewed exact app and certificate")
    require(ios == {"applinks": {"details": [{
        "appIDs": [team + "." + BUNDLE],
        "components": [{"/": PATH}],
    }]}}, "iOS association does not match the reviewed exact app and path")


def check_oidc(client, *, callback, client_id):
    check_callback(callback)
    require(re.fullmatch(r"[A-Za-z0-9_-]{1,80}", client_id)
            and client_id not in ("eduverse-mobile", "eduverse-web", "eduverse-api"),
            "release client must be separately identified")
    # This is an explicitly redacted projection of the approved client,
    # not a raw realm export. Exact shape prevents secrets, wildcard
    # redirects and unexpected retained authorities from entering evidence.
    expected = {
        "clientId": client_id,
        "protocol": "openid-connect",
        "enabled": True,
        "publicClient": True,
        "standardFlowEnabled": True,
        "implicitFlowEnabled": False,
        "directAccessGrantsEnabled": False,
        "serviceAccountsEnabled": False,
        "redirectUris": [callback],
        "attributes": {
            "pkce.code.challenge.method": "S256",
            "post.logout.redirect.uris": callback,
        },
        "protocolMappers": [{
            "protocol": "openid-connect",
            "protocolMapper": "oidc-audience-mapper",
            "config": {
                "included.custom.audience": "eduverse-api",
                "access.token.claim": "true",
                "id.token.claim": "false",
            },
        }],
    }
    require(type(client) is dict and client.keys() == expected.keys(),
            "unexpected or incomplete redacted OIDC fields")
    # Python compares 1 == True; insist on literal JSON booleans.
    require(all(type(client[key]) is bool for key, value in expected.items()
                if type(value) is bool), "OIDC boolean field has wrong type")
    require(client == expected, "OIDC client does not match exact callback and security policy")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--callback", required=True)
    parser.add_argument("--android-fingerprint", required=True)
    parser.add_argument("--ios-application-prefix", required=True)
    parser.add_argument("--client-id", required=True)
    parser.add_argument("--assetlinks", type=Path, required=True)
    parser.add_argument("--aasa", type=Path, required=True)
    parser.add_argument("--oidc-projection", type=Path, required=True)
    args = parser.parse_args()
    try:
        check_callback(args.callback)
        check_associations(read_json(args.assetlinks), read_json(args.aasa),
                           fingerprint=args.android_fingerprint,
                           team=args.ios_application_prefix)
        check_oidc(read_json(args.oidc_projection), callback=args.callback,
                   client_id=args.client_id)
    except (OSError, ValueError, RecursionError) as error:
        reason = str(error) if isinstance(error, InvalidCallback) else "unreadable or malformed input"
        print(f"FAIL release callback metadata: {reason}", file=sys.stderr)
        return 1
    print("PASS offline release callback metadata shape; not host ownership, signing, OIDC or device proof")
    return 0


if __name__ == "__main__":
    sys.exit(main())
