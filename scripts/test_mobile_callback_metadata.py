"""Synthetic tests only. No packaged artifacts, tools or devices required."""

import copy
import json
from pathlib import Path
import plistlib
import unittest

from check_mobile_callback_metadata import InvalidMetadata, check_android, check_ios

_SCHEME = "com.eduverse.mobile"
_RECEIVER = "net.openid.appauth.RedirectUriReceiverActivity"
_INTENT = f"""
<intent-filter>
  <action android:name="android.intent.action.VIEW"/>
  <category android:name="android.intent.category.DEFAULT"/>
  <category android:name="android.intent.category.BROWSABLE"/>
  <data android:scheme="{_SCHEME}"/>
</intent-filter>
"""
_CALLBACK = f'<activity android:name="{_RECEIVER}" android:exported="true">{_INTENT}</activity>'


def android(contents="", debuggable="false", package="com.eduverse.eduverse_mobile"):
    return f"""<manifest xmlns:android="http://schemas.android.com/apk/res/android"
      xmlns:tools="http://schemas.android.com/tools" package="{package}">
      <application android:debuggable="{debuggable}">{contents}</application>
      </manifest>""".encode()


def ios(schemes=(), bundle="com.eduverse.eduverseMobile", *, binary=False):
    info = {"CFBundleIdentifier": bundle}
    if schemes:
        info["CFBundleURLTypes"] = [{"CFBundleURLSchemes": list(schemes)}]
    return plistlib.dumps(info, fmt=plistlib.FMT_BINARY if binary else plistlib.FMT_XML)


class CallbackMetadataTest(unittest.TestCase):
    def test_android_debug_requires_exact_receiver_filter(self):
        check_android(android(_CALLBACK, "true"), "debug")
        for broken in [
            android(_CALLBACK),
            android("", "true"),
            android(_CALLBACK.replace('android:exported="true"', 'android:exported="false"'), "true"),
            android(_CALLBACK.replace("android.intent.category.BROWSABLE", "eduverse.other"), "true"),
            android(_CALLBACK * 2, "true"),
            android(_CALLBACK.replace(_RECEIVER, ".WrongHandler"), "true"),
            android(_CALLBACK.replace(_SCHEME, _SCHEME.upper()), "true"),
        ]:
            with self.subTest(broken=broken), self.assertRaises(InvalidMetadata):
                check_android(broken, "debug")

    def test_android_non_debug_rejects_receiver_alias_and_any_scheme_handler(self):
        for variant in ["profile", "release"]:
            check_android(android(), variant)
            for broken in [
                android(_CALLBACK),
                android(f'<activity android:name="{_RECEIVER}" android:enabled="false"/>'),
                android(f'<activity-alias android:name=".Alias" android:targetActivity="{_RECEIVER}"/>'),
                android(f'<activity android:name=".Other">{_INTENT}</activity>'),
            ]:
                with self.subTest(variant=variant, broken=broken), self.assertRaises(InvalidMetadata):
                    check_android(broken, variant)

    def test_android_profile_may_inherit_debuggable_without_inheriting_callback(self):
        check_android(android(debuggable="true"), "profile")
        with self.assertRaises(InvalidMetadata):
            check_android(android(_CALLBACK, "true"), "profile")
        with self.assertRaises(InvalidMetadata):
            check_android(android(debuggable="true"), "release")

    def test_android_rejects_source_merge_overlay_and_wrong_package(self):
        for broken in [
            android(f'<activity android:name="{_RECEIVER}" tools:node="remove"/>'),
            android(package="wrong.package"),
        ]:
            with self.assertRaises(InvalidMetadata):
                check_android(broken, "release")

    def test_ios_exact_variants_including_binary_plist(self):
        check_ios(ios([_SCHEME], binary=True), "debug")
        duplicate = ios([_SCHEME]).replace(b"</dict>\n</plist>", b""
                                   b"<key>CFBundleURLTypes</key><array/>\n</dict>\n</plist>")
        with self.assertRaises(InvalidMetadata):
            check_ios(duplicate, "release")
        for variant in ["profile", "release"]:
            check_ios(ios(), variant)
            for schemes in [[_SCHEME], [_SCHEME.upper()]]:
                with self.subTest(variant=variant, schemes=schemes), self.assertRaises(InvalidMetadata):
                    check_ios(ios(schemes), variant)
        for broken in [
            ios(),
            ios([_SCHEME] * 2),
            ios([_SCHEME.upper()]),
            ios([_SCHEME], bundle="$(PRODUCT_BUNDLE_IDENTIFIER)"),
        ]:
            with self.assertRaises(InvalidMetadata):
                check_ios(broken, "debug")


class DevelopmentMobileClientContractTest(unittest.TestCase):
    def load_development_realm(self):
        fixture = Path(__file__).resolve().parents[1] / "infra/keycloak/eduverse-realm.json"
        # A repeated JSON key must not silently choose the last configured scope.
        def unique_fields(pairs):
            value = {}
            for key, item in pairs:
                self.assertTrue(key not in value, "duplicate development fixture field")
                value[key] = item
            return value

        return json.loads(fixture.read_text(encoding="utf-8"), object_pairs_hook=unique_fields)

    def assert_debug_mobile_client(self, realm):
        clients = realm["clients"]
        mobile = [client for client in clients if client["clientId"] == "eduverse-mobile"]
        web = [client for client in clients if client["clientId"] == "eduverse-web"]
        self.assertEqual(len(mobile), 1, "expected one separate development mobile client")
        self.assertEqual(len(web), 1, "expected one development web client")
        client = mobile[0]
        self.assertTrue(web[0].get("publicClient") is False, "development web client posture changed")
        self.assertTrue(client.get("protocol") == "openid-connect", "unexpected development mobile protocol")
        for flag, expected in (
            ("enabled", True), ("publicClient", True), ("standardFlowEnabled", True),
            ("implicitFlowEnabled", False), ("directAccessGrantsEnabled", False),
            ("serviceAccountsEnabled", False),
        ):
            self.assertTrue(client.get(flag) is expected, f"development mobile {flag} changed")
        self.assertTrue("secret" not in client, "development mobile must not have a client secret")
        redirect = _SCHEME + ":/oauth2redirect"
        self.assertTrue(client.get("redirectUris") == [redirect], "unexpected development mobile callback")
        attrs = client["attributes"]
        self.assertTrue(attrs.get("pkce.code.challenge.method") == "S256", "development mobile PKCE changed")
        self.assertTrue(attrs.get("post.logout.redirect.uris") == redirect, "unexpected development mobile logout callback")
        mappings = client["protocolMappers"]
        self.assertEqual(len(mappings), 1, "development mobile mapper count changed")
        mapper = mappings[0]
        self.assertTrue(mapper.get("protocol") == "openid-connect" and
                        mapper.get("protocolMapper") == "oidc-audience-mapper",
                        "unexpected development mobile mapper")
        self.assertTrue(mapper.get("config") == {
            "included.custom.audience": "eduverse-api",
            "access.token.claim": "true",
            "id.token.claim": "false",
        }, "development mobile access-token audience mapping changed")

    def test_checked_in_development_mobile_client_stays_debug_only(self):
        self.assert_debug_mobile_client(self.load_development_realm())

    def test_development_client_contract_rejects_redirect_and_audience_drift(self):
        for variant in ("broad-login", "broad-logout", "pkce", "audience", "id-token", "duplicate-client"):
            with self.subTest(variant=variant):
                realm = self.load_development_realm()
                client = next(item for item in realm["clients"] if item["clientId"] == "eduverse-mobile")
                if variant == "broad-login":
                    client["redirectUris"].append("https://synthetic.invalid/*")
                elif variant == "broad-logout":
                    client["attributes"]["post.logout.redirect.uris"] = "https://synthetic.invalid/*"
                elif variant == "pkce":
                    client["attributes"]["pkce.code.challenge.method"] = "plain"
                elif variant == "audience":
                    client["protocolMappers"][0]["config"]["included.custom.audience"] = "wrong-synthetic-audience"
                elif variant == "id-token":
                    client["protocolMappers"][0]["config"]["id.token.claim"] = "true"
                else:
                    realm["clients"].append(copy.deepcopy(client))
                with self.assertRaises(AssertionError):
                    self.assert_debug_mobile_client(realm)


if __name__ == "__main__":
    unittest.main()
