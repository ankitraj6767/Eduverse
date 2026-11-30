"""Synthetic tests only. No packaged artifacts, tools or devices required."""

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


if __name__ == "__main__":
    unittest.main()
