"""Offline check for today's debug-only Eduverse callback packaging."""

import argparse
import plistlib
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

_ANDROID_NS = "{http://schemas.android.com/apk/res/android}"
_RECEIVER = "net.openid.appauth.RedirectUriReceiverActivity"
_SCHEME = "com.eduverse.mobile"
_MAX_BYTES = 512 * 1024


class InvalidMetadata(ValueError):
    """Missing, broadened, or unexpected callback metadata."""


def _require(condition, problem):
    if not condition:
        raise InvalidMetadata(problem)


def _read(path):
    with path.open("rb") as source:
        raw = source.read(_MAX_BYTES + 1)
    _require(0 < len(raw) <= _MAX_BYTES, "metadata size invalid")
    return raw


def check_android(raw, variant):
    # apkanalyzer's printable merged XML needs neither entities nor a DTD.
    xml = raw.decode("utf-8-sig")
    _require("<!DOCTYPE" not in xml and "<!ENTITY" not in xml,
             "unsupported manifest document encoding")
    root = ET.fromstring(xml)
    _require(root.tag == "manifest" and root.get("package") == "com.eduverse.eduverse_mobile",
             "unexpected Android application package")
    applications = root.findall("application")
    _require(len(applications) == 1, "missing or repeated Android application")
    app = applications[0]
    # A raw source overlay can be passed accidentally. Reject obvious merge
    # markers even if a source injects an eventual package.
    _require(not any(
        attr.startswith("{http://schemas.android.com/tools}")
        for item in root.iter() for attr in item.attrib
    ), "manifest contains unresolved source merge directives")

    components = app.findall("activity") + app.findall("activity-alias")
    redirects = [c for c in components if
                 c.get(_ANDROID_NS + "name") == _RECEIVER or
                 c.get(_ANDROID_NS + "targetActivity") == _RECEIVER]
    # Include even disabled/non-exported declarations: intentionally absent
    # means absent, not relying on a flag to neutralize debug configuration.
    scheme_filters = [
        (component, filt)
        for component in components
        for filt in component.findall("intent-filter")
        if any(
            (data.get(_ANDROID_NS + "scheme") or "").casefold() == _SCHEME
            for data in filt.findall("data")
        )
    ]
    if variant != "debug":
        _require(not redirects and not scheme_filters,
                 "non-debug Android artifact retains a debug callback")
        # Flutter creates the Android profile mode from Gradle's debug type.
        # Callback absence is still mandatory, but only release must be nondebuggable.
        if variant == "release":
            _require(app.get(_ANDROID_NS + "debuggable", "false") == "false",
                     "release Android artifact marked debuggable")
        return

    _require(app.get(_ANDROID_NS + "debuggable") == "true",
             "debug Android artifact is not marked debuggable")
    _require(len(redirects) == 1 and len(scheme_filters) == 1,
             "debug Android callback missing or multiply registered")
    receiver, filt = scheme_filters[0]
    _require(receiver is redirects[0] and receiver.tag == "activity" and
             receiver.get(_ANDROID_NS + "exported") == "true",
             "debug callback not registered on exact AppAuth receiver")
    _require({node.get(_ANDROID_NS + "name") for node in filt.findall("action")} ==
             {"android.intent.action.VIEW"}, "unexpected callback action")
    _require({node.get(_ANDROID_NS + "name") for node in filt.findall("category")} ==
             {"android.intent.category.DEFAULT", "android.intent.category.BROWSABLE"},
             "unexpected callback categories")
    _require(len(filt.findall("data")) == 1 and
             filt.find("data").get(_ANDROID_NS + "scheme") == _SCHEME,
             "unexpected callback scheme")


class _UniqueKeys(dict):
    def __setitem__(self, key, value):
        _require(key not in self, "duplicate iOS metadata key")
        super().__setitem__(key, value)


def check_ios(raw, variant):
    info = plistlib.loads(raw, dict_type=_UniqueKeys)
    _require(isinstance(info, dict) and
             info.get("CFBundleIdentifier") == "com.eduverse.eduverseMobile",
             "unexpected iOS bundle identifier or unexpanded source plist")
    types = info.get("CFBundleURLTypes", [])
    _require(isinstance(types, list), "invalid iOS URL type list")
    schemes = []
    for entry in types:
        _require(isinstance(entry, dict) and isinstance(entry.get("CFBundleURLSchemes"), list),
                 "invalid iOS URL type entry")
        for scheme in entry["CFBundleURLSchemes"]:
            _require(isinstance(scheme, str) and bool(scheme), "invalid iOS URL scheme")
            if scheme.casefold() == _SCHEME:
                schemes.append(scheme)
    expected = [_SCHEME] if variant == "debug" else []
    _require(schemes == expected, "unexpected iOS debug callback registration")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=["android", "ios"], required=True)
    parser.add_argument("--variant", choices=["debug", "profile", "release"], required=True)
    parser.add_argument("metadata", type=Path)
    args = parser.parse_args(argv)
    try:
        raw = _read(args.metadata)
        (check_android if args.platform == "android" else check_ios)(raw, args.variant)
    except (OSError, ValueError, ET.ParseError, plistlib.InvalidFileException) as e:
        # Do not echo artifact metadata (including arbitrary parser error data).
        reason = str(e) if isinstance(e, InvalidMetadata) else "unreadable or malformed input"
        print(f"FAIL host callback metadata: {reason}", file=sys.stderr)
        return 1
    print(f"PASS host callback metadata: {args.platform}/{args.variant}; not signing or device evidence")
    return 0


if __name__ == "__main__":
    sys.exit(main())
