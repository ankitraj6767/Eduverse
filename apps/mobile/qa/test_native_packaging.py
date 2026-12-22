"""Source-only native privacy gate: python3 -B apps/mobile/qa/test_native_packaging.py.

No SDK, build, credentials or network. Inspect merged packages and supported
devices separately; these assertions cover only checked-in configuration.
"""

from pathlib import Path
import plistlib
import re
import unittest
from release_callback_inputs import (InvalidCallback, check_associations, check_callback,
                                     check_oidc, read_json)
from xml.etree import ElementTree

MOBILE = Path(__file__).resolve().parents[1]
ANDROID = MOBILE / "android/app/src"
IOS = MOBILE / "ios"
A = "{http://schemas.android.com/apk/res/android}"
TOOLS = "{http://schemas.android.com/tools}"
CALLBACK = "com.eduverse.mobile"
RECEIVER = "net.openid.appauth.RedirectUriReceiverActivity"


def xml(path):
    return ElementTree.parse(path).getroot()


def plist(path):
    with path.open("rb") as stream:
        return plistlib.load(stream)


class NativePackagingSourceTest(unittest.TestCase):
    def test_android_main_declares_sharedprefs_backup_exclusions(self):
        app = xml(ANDROID / "main/AndroidManifest.xml").find("application")
        self.assertIsNotNone(app)
        self.assertEqual(app.get(A + "allowBackup"), "false")
        self.assertEqual(app.get(A + "fullBackupContent"), "false")
        self.assertEqual(app.get(A + "dataExtractionRules"), "@xml/eduverse_data_extraction")
        extraction = xml(ANDROID / "main/res/xml/eduverse_data_extraction.xml")
        self.assert_unchanged_android_extraction_destinations(extraction)

    def assert_unchanged_android_extraction_destinations(self, extraction):
        self.assertEqual(extraction.tag, "data-extraction-rules")
        self.assertEqual(extraction.attrib, {})
        self.assertFalse((extraction.text or "").strip())
        # Gate exactly the reviewed source declarations. New Android transfer
        # modes or options need review; this is not a merged-package assertion.
        self.assertCountEqual(
            [mode.tag for mode in extraction], ["cloud-backup", "device-transfer"]
        )
        for mode in extraction:
            self.assertEqual(mode.attrib, {})
            self.assertFalse((mode.text or "").strip())
            self.assertFalse((mode.tail or "").strip())
            self.assertEqual(len(mode), 1, "expected exactly one reviewed exclusion")
            row = mode[0]
            self.assertEqual(row.tag, "exclude")
            self.assertEqual(row.attrib, {"domain": "sharedpref", "path": "."})
            self.assertEqual(len(row), 0)
            self.assertFalse((row.text or "").strip())
            self.assertFalse((row.tail or "").strip())

    def test_android_extraction_policy_rejects_unreviewed_destination_or_include(self):
        # Parsed only here; fixture values do not describe any app or device.
        # Android 16 QPR2 documents a separately configured iOS destination.
        for name, parent, fragment in (
            ("cloud include", "cloud-backup", '<include domain="database" path="fixture.db" />'),
            ("device include", "device-transfer", '<include domain="file" path="fixture.txt" />'),
            ("unknown destination", None, "<future-transfer />"),
            ("duplicate destination", None, '<device-transfer><exclude domain="sharedpref" path="." /></device-transfer>'),
            ("iOS transfer", None, (
                '<cross-platform-transfer platform="ios">'
                '<include domain="database" path="fixture.db" />'
                '<platform-specific-params bundleId="invalid.example.fixture" '
                'teamId="FIXTURE000" contentVersion="1" />'
                '</cross-platform-transfer>'
            )),
        ):
            with self.subTest(fixture=name):
                extraction = xml(ANDROID / "main/res/xml/eduverse_data_extraction.xml")
                target = extraction if parent is None else extraction.find(parent)
                target.append(ElementTree.fromstring(fragment))
                with self.assertRaises(AssertionError):
                    self.assert_unchanged_android_extraction_destinations(extraction)

    def test_android_extraction_policy_rejects_unreviewed_rule_shape(self):
        path = ANDROID / "main/res/xml/eduverse_data_extraction.xml"
        for shape, selector in (
            ("root", "."),
            ("cloud", "./cloud-backup"),
            ("cloud exclusion", "./cloud-backup/exclude"),
            ("transfer", "./device-transfer"),
            ("transfer exclusion", "./device-transfer/exclude"),
        ):
            for edit in ("attribute", "text"):
                with self.subTest(shape=shape, edit=edit):
                    extraction = xml(path)
                    node = extraction.find(selector)
                    if edit == "attribute":
                        node.set("fixture-option", "fixture")
                    else:
                        node.text = "fixture"
                    with self.assertRaises(AssertionError):
                        self.assert_unchanged_android_extraction_destinations(extraction)

        for mode in ("cloud-backup", "device-transfer"):
            for edit in ("extra exclusion", "nested element", "trailing text"):
                with self.subTest(destination=mode, edit=edit):
                    extraction = xml(path)
                    destination = extraction.find(mode)
                    row = destination.find("exclude")
                    if edit == "extra exclusion":
                        ElementTree.SubElement(destination, row.tag, row.attrib)
                    elif edit == "nested element":
                        ElementTree.SubElement(row, "fixture")
                    else:
                        row.tail = "fixture"
                    with self.assertRaises(AssertionError):
                        self.assert_unchanged_android_extraction_destinations(extraction)

    def test_android_non_debug_has_no_development_callback_or_cleartext_override(self):
        for variant in ("main", "profile", "release"):
            with self.subTest(variant=variant):
                app = xml(ANDROID / variant / "AndroidManifest.xml").find("application")
                self.assertIsNotNone(app)
                self.assertIn(app.get(A + "usesCleartextTraffic"), (None, "false"))
                self.assertIsNone(app.get(A + "networkSecurityConfig"))
                self.assertNotIn(CALLBACK, (row.get(A + "scheme") for row in app.iter("data")))
                if variant == "main":
                    self.assertEqual(app.get(A + "usesCleartextTraffic"), "false")
                else:
                    for key in ("allowBackup", "fullBackupContent", "dataExtractionRules"):
                        self.assertIsNone(app.get(A + key))
                    receivers = [
                        row for row in app.findall("activity")
                        if row.get(A + "name") == RECEIVER
                    ]
                    self.assertEqual(len(receivers), 1)
                    self.assertEqual(receivers[0].get(TOOLS + "node"), "remove")

    def test_android_debug_cleartext_is_loopback_only(self):
        app = xml(ANDROID / "debug/AndroidManifest.xml").find("application")
        self.assertIsNotNone(app)
        self.assertEqual(app.get(A + "networkSecurityConfig"), "@xml/eduverse_debug_network")
        policy = xml(ANDROID / "debug/res/xml/eduverse_debug_network.xml")
        self.assertEqual(policy.tag, "network-security-config")
        self.assertEqual(len(policy.findall("base-config")), 1)
        self.assertEqual(policy.find("base-config").get("cleartextTrafficPermitted"), "false")
        configs = policy.findall(".//domain-config")
        self.assertEqual(len(configs), 1)
        self.assertEqual(configs[0].get("cleartextTrafficPermitted"), "true")
        domains = configs[0].findall("domain")
        self.assertCountEqual([row.text for row in domains], ("localhost", "127.0.0.1", "10.0.2.2"))
        self.assertTrue(all(row.get("includeSubdomains") in (None, "false") for row in domains))

    def test_ios_runner_target_uses_debug_plist_and_entitlements_only_in_debug(self):
        project = (IOS / "Runner.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
        # Resolve the target-owned IDs; project-wide and RunnerTests configurations
        # have the same names. Fail if Xcode's checked-in source format changes.
        references = re.findall(
            r'buildConfigurationList = ([A-F0-9]{24}) /\* Build configuration list for PBXNativeTarget "Runner" \*/;',
            project,
        )
        self.assertEqual(len(references), 1)

        def object_body(identifier):
            bodies = re.findall(
                rf"^\t\t{identifier} /\* [^\n]+ \*/ = \{{\n(.*?)^\t\t\}};",
                project,
                re.M | re.S,
            )
            self.assertEqual(len(bodies), 1, identifier)
            return bodies[0]

        directory = object_body(references[0])
        self.assertIn("isa = XCConfigurationList;", directory)
        targets = re.findall(
            r"^\t{4}([A-F0-9]{24}) /\* (Debug|Profile|Release) \*/,", directory, re.M
        )
        self.assertCountEqual([name for _, name in targets], ("Debug", "Profile", "Release"))
        for identifier, name in targets:
            with self.subTest(configuration=name):
                target = object_body(identifier)
                self.assertIn("isa = XCBuildConfiguration;", target)
                self.assertIn(f"name = {name};", target)
                plists = re.findall(r"^\t{4}\"?INFOPLIST_FILE[^=\n]*=\s*([^;\n]+);", target, re.M)
                entitlements = re.findall(
                    r"^\t{4}\"?CODE_SIGN_ENTITLEMENTS[^=\n]*=\s*([^;\n]+);", target, re.M
                )
                expected = "Info.Debug.plist" if name == "Debug" else "Info.plist"
                self.assertEqual(plists, [f"Runner/{expected}"])
                self.assertEqual(entitlements, ["Runner/Debug.entitlements"] if name == "Debug" else [])
                if name != "Debug":
                    self.assertNotRegex(target, r"SWIFT_ACTIVE_COMPILATION_CONDITIONS[^=\n]*=[^;\n]*\bDEBUG\b")

    def test_ios_plists_keep_debug_scheme_and_private_scene_wiring_separate(self):
        for filename in ("Info.plist", "Info.Debug.plist"):
            with self.subTest(filename=filename):
                info = plist(IOS / "Runner" / filename)
                self.assertNotIn("NSAppTransportSecurity", info)
                if filename == "Info.plist":
                    self.assertNotIn("CFBundleURLTypes", info)
                else:
                    self.assertEqual(
                        [value for entry in info["CFBundleURLTypes"] for value in entry["CFBundleURLSchemes"]],
                        [CALLBACK],
                    )
                scenes = info["UIApplicationSceneManifest"]
                self.assertIs(scenes["UIApplicationSupportsMultipleScenes"], False)
                windows = scenes["UISceneConfigurations"]["UIWindowSceneSessionRoleApplication"]
                self.assertEqual(len(windows), 1)
                self.assertEqual(
                    windows[0]["UISceneDelegateClassName"],
                    "$(PRODUCT_MODULE_NAME).SceneDelegate",
                )

    def test_native_biometric_packaging_requires_explicit_review(self):
        # Offline attendance is still a memory-only model. Keep new native
        # biometric packaging behind review, not enabled by a build variant.
        # This is a source assertion, not merged-package or hardware evidence.
        biometric = {
            "android.permission.USE_BIOMETRIC",
            "android.permission.USE_FINGERPRINT",
        }
        for variant in ("main", "debug", "profile", "release"):
            with self.subTest(android_variant=variant):
                manifest = xml(ANDROID / variant / "AndroidManifest.xml")
                requested = {
                    child.get(A + "name")
                    for child in manifest
                    if child.tag in ("uses-permission", "uses-permission-sdk-23")
                }
                self.assertFalse(biometric & requested, biometric & requested)

        for filename in ("Info.plist", "Info.Debug.plist"):
            with self.subTest(ios_plist=filename):
                self.assertNotIn("NSFaceIDUsageDescription", plist(IOS / "Runner" / filename))
        for path in (
            IOS / "Runner.xcodeproj/project.pbxproj",
            IOS / "Flutter/Debug.xcconfig",
            IOS / "Flutter/Release.xcconfig",
        ):
            with self.subTest(ios_build_setting=path.name):
                self.assertNotRegex(
                    path.read_text(encoding="utf-8"),
                    r'(?m)^\s*"?INFOPLIST_KEY_NSFaceIDUsageDescription(?:\[[^\]\n]+\])*"?\s*=',
                )



class ProposedReleaseCallbackInputTest(unittest.TestCase):
    """Only synthetic shape fixtures. Production sign-in remains disabled."""

    def setUp(self):
        self.callback = "https://callback.example.test/oauth2redirect"
        self.fingerprint = ":".join(["A1"] * 32)
        self.prefix = "FIXTURE001"
        self.client_id = "synthetic-mobile-release"
        self.android = [{
            "relation": ["delegate_permission/common.handle_all_urls"],
            "target": {
                "namespace": "android_app",
                "package_name": "com.eduverse.eduverse_mobile",
                "sha256_cert_fingerprints": [self.fingerprint],
            },
        }]
        self.ios = {"applinks": {"details": [{
            "appIDs": [self.prefix + ".com.eduverse.eduverseMobile"],
            "components": [{"/": "/oauth2redirect"}],
        }]}}
        self.client = {
            "clientId": self.client_id,
            "protocol": "openid-connect",
            "enabled": True,
            "publicClient": True,
            "standardFlowEnabled": True,
            "implicitFlowEnabled": False,
            "directAccessGrantsEnabled": False,
            "serviceAccountsEnabled": False,
            "redirectUris": [self.callback],
            "attributes": {
                "pkce.code.challenge.method": "S256",
                "post.logout.redirect.uris": self.callback,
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

    def test_exact_fixture_shape_is_accepted(self):
        check_callback(self.callback)
        check_associations(self.android, self.ios, fingerprint=self.fingerprint, team=self.prefix)
        check_oidc(self.client, callback=self.callback, client_id=self.client_id)

    def test_callback_rejects_ambiguous_or_broad_addresses(self):
        for address in (
            "http://callback.example.test/oauth2redirect",
            "https://user@callback.example.test/oauth2redirect",
            "https://callback.example.test:443/oauth2redirect",
            self.callback + "/", self.callback + "?", self.callback + "#",
            "https://callback.example.test/*",
            "https://*.example.test/oauth2redirect",
            "https://127.0.0.1/oauth2redirect",
            "https://callback.example.test./oauth2redirect",
            "https://callback.example.test/%6fauth2redirect",
        ):
            with self.subTest(address=address), self.assertRaises(InvalidCallback):
                check_callback(address)

    def test_associations_reject_wrong_app_certificate_and_wildcard(self):
        import copy
        for variant in ("package", "cert", "extra", "ios-app", "ios-path", "ios-extra"):
            android, ios = copy.deepcopy(self.android), copy.deepcopy(self.ios)
            if variant == "package":
                android[0]["target"]["package_name"] = "other.fixture"
            elif variant == "cert":
                android[0]["target"]["sha256_cert_fingerprints"].append(":".join(["A2"] * 32))
            elif variant == "extra":
                android += copy.deepcopy(android)
            elif variant == "ios-app":
                ios["applinks"]["details"][0]["appIDs"] = ["FIXTURE002.com.eduverse.eduverseMobile"]
            elif variant == "ios-path":
                ios["applinks"]["details"][0]["components"] = [{"/": "*"}]
            else:
                ios["applinks"]["details"][0]["components"].append({"/": "/other"})
            with self.subTest(variant=variant), self.assertRaises(InvalidCallback):
                check_associations(android, ios, fingerprint=self.fingerprint, team=self.prefix)

    def test_oidc_rejects_secret_wildcard_and_grant_drift(self):
        import copy
        for variant in ("secret", "redirect", "logout", "pkce", "password", "audience", "bool"):
            client = copy.deepcopy(self.client)
            if variant == "secret":
                client["secret"] = "invalid-synthetic"
            elif variant == "redirect":
                client["redirectUris"].append("https://callback.example.test/*")
            elif variant == "logout":
                client["attributes"]["post.logout.redirect.uris"] = "*"
            elif variant == "pkce":
                client["attributes"]["pkce.code.challenge.method"] = "plain"
            elif variant == "password":
                client["directAccessGrantsEnabled"] = True
            elif variant == "audience":
                client["protocolMappers"][0]["config"]["included.custom.audience"] = "other"
            else:
                client["enabled"] = 1
            with self.subTest(variant=variant), self.assertRaises(InvalidCallback):
                check_oidc(client, callback=self.callback, client_id=self.client_id)
        with self.assertRaises(InvalidCallback):
            check_oidc(self.client, callback=self.callback, client_id="eduverse-mobile")

    def test_redacted_inputs_reject_duplicate_fields_and_nonfinite_numbers(self):
        from tempfile import TemporaryDirectory
        with TemporaryDirectory() as directory:
            path = Path(directory) / "synthetic.json"
            for raw in ('{"a":1,"a":2}', '{"a":NaN}'):
                path.write_text(raw, encoding="utf-8")
                with self.assertRaises(InvalidCallback):
                    read_json(path)
            path.write_bytes(b" " * (128 * 1024 + 1))
            with self.assertRaises(InvalidCallback):
                read_json(path)


if __name__ == "__main__":
    unittest.main()
