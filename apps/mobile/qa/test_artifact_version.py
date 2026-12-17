import contextlib
import io
import plistlib
import unittest
from pathlib import Path
from unittest.mock import patch
from xml.etree.ElementTree import ParseError

from check_artifact_version import InvalidMetadata, MAX_BYTES, main, verify_metadata


def android(name="0.1.0", code="1", package="com.eduverse.eduverse_mobile",
            extra="", body="<application/>"):
    n = "" if name is None else f' android:versionName="{name}"'
    c = "" if code is None else f' android:versionCode="{code}"'
    return (
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
        f'package="{package}"{n}{c}{extra}>{body}</manifest>'
    ).encode()


def ios(name="0.1.0", code="1", bundle="com.eduverse.eduverseMobile",
        fmt=plistlib.FMT_XML):
    fields = {"CFBundleIdentifier": bundle}
    if name is not None:
        fields["CFBundleShortVersionString"] = name
    if code is not None:
        fields["CFBundleVersion"] = code
    return plistlib.dumps(fields, fmt=fmt)


class ArtifactVersionTest(unittest.TestCase):
    def check(self, raw, platform, name="0.1.0", code="1"):
        verify_metadata(raw, platform, name, code)

    def test_exact_android_and_ios_xml_and_binary(self):
        self.check(android(), "android")
        self.check(ios(), "ios")
        self.check(ios(fmt=plistlib.FMT_BINARY), "ios")

    def test_explicit_expected_version_is_not_a_hardcoded_source_default(self):
        self.check(android("7.1.12", "192"), "android", "7.1.12", "192")
        self.check(ios("7.1.12", "192"), "ios", "7.1.12", "192")

    def test_android_rejects_missing_stale_and_noncanonical_version(self):
        for pair in ((None, "1"), ("0.1.0", None), ("0.1.1", "1"),
                     ("0.1.0", "2"), ("0.1.0", "01"), ("0.1.0", "1001")):
            with self.subTest(pair=pair), self.assertRaises(InvalidMetadata):
                self.check(android(*pair), "android")

    def test_android_rejects_wrong_package_and_explicit_split_metadata(self):
        for raw in (android(package="com.example.other"),
                    android(extra=' split="config.arm64_v8a"'),
                    android(body='<application android:isSplitRequired="true"/>'),
                    android(body='<uses-split android:name="base"/>'),
                    android(extra=' android:versionCodeMajor="1"')):
            with self.subTest(raw=raw), self.assertRaises(InvalidMetadata):
                self.check(raw, "android")

    def test_ios_rejects_wrong_bundle_version_or_type(self):
        for raw in (ios(bundle="com.example.other"), ios(None), ios(code=None),
                    ios("0.1.1"), ios(code="2"), ios(code=1),
                    ios("$(FLUTTER_BUILD_NAME)", "$(FLUTTER_BUILD_NUMBER)")):
            with self.subTest(raw=raw), self.assertRaises(InvalidMetadata):
                self.check(raw, "ios")

    def test_ios_rejects_duplicate_metadata_keys_even_when_value_matches(self):
        raw = ios().replace(b"</dict>", b"<key>CFBundleVersion</key><string>1</string></dict>")
        with self.assertRaisesRegex(InvalidMetadata, "duplicate"):
            self.check(raw, "ios")

    def test_unreadable_or_unqualified_metadata_fails_closed(self):
        cases = ((b"", "android"), (b"x" * (MAX_BYTES + 1), "ios"),
                 (b"<!DOCTYPE manifest>" + android(), "android"),
                 (b"<broken", "android"), (b"not a plist", "ios"))
        for raw, platform in cases:
            with self.subTest(platform=platform, size=len(raw)), self.assertRaises(
                (InvalidMetadata, ParseError, plistlib.InvalidFileException)
            ):
                self.check(raw, platform)

    def test_invalid_intent_does_not_open_the_supplied_path(self):
        for name, code in (("0.1", "1"), ("0.1.0", "0"), ("0.1.0", "01"),
                           ("0.1.0", "1\n"), ("0.1.0-rc", "1")):
            with self.subTest(name=name, code=code), patch(
                "check_artifact_version.read_metadata"
            ) as read, contextlib.redirect_stderr(io.StringIO()):
                result = main(["--platform", "android", "--build-name", name,
                               "--build-code", code, "provided.xml"])
                self.assertEqual(result, 1)
                read.assert_not_called()

    def test_cli_reads_only_explicit_input_and_does_not_echo_metadata(self):
        argv = ["--platform", "ios", "--build-name", "0.1.0", "--build-code", "1",
                "supplied-artifact-metadata.plist"]
        with patch("check_artifact_version.read_metadata", return_value=ios()) as read:
            stdout = io.StringIO()
            with contextlib.redirect_stdout(stdout):
                self.assertEqual(main(argv), 0)
            read.assert_called_once_with(Path(argv[-1]))
            self.assertIn("not signing or store evidence", stdout.getvalue())

        with patch("check_artifact_version.read_metadata", return_value=b'private-marker'):
            stderr = io.StringIO()
            with contextlib.redirect_stderr(stderr):
                self.assertEqual(main(argv), 1)
            self.assertNotIn("private-marker", stderr.getvalue())

    def test_cli_reports_neutral_failure_for_malformed_xml_plist(self):
        argv = ["--platform", "ios", "--build-name", "0.1.0", "--build-code", "1",
                "supplied-artifact-metadata.plist"]
        for raw in (b'<?xml version="1.0"?><plist><dict><key>private-marker</key>',
                    b'<?xml version="1.0"?><plist><dict></plist>'):
            with self.subTest(raw=raw), patch(
                "check_artifact_version.read_metadata", return_value=raw
            ), contextlib.redirect_stderr(io.StringIO()) as stderr:
                self.assertEqual(main(argv), 1)
                self.assertEqual(
                    stderr.getvalue(),
                    "FAIL mobile artifact version: unreadable or malformed metadata\n",
                )


if __name__ == "__main__":
    unittest.main()
