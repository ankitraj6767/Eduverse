"""Compare an explicitly intended Eduverse version with one local metadata file."""

import argparse
import os
import plistlib
import re
import stat
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from xml.parsers.expat import ExpatError

ANDROID_NS = "{http://schemas.android.com/apk/res/android}"
MAX_BYTES = 512 * 1024
BUILD_NAME = re.compile(r"[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}", re.ASCII)
BUILD_CODE = re.compile(r"[1-9][0-9]{0,9}", re.ASCII)


class InvalidMetadata(ValueError):
    """A local metadata file or expected version failed preflight."""


class UniqueKeys(dict):
    def __setitem__(self, key, value):
        if key in self:
            raise InvalidMetadata("duplicate iOS metadata key")
        super().__setitem__(key, value)


def intended_version(name, code):
    if not BUILD_NAME.fullmatch(name) or not BUILD_CODE.fullmatch(code):
        raise InvalidMetadata("expected a three-part build name and positive decimal code")
    return name, code


def read_metadata(path):
    # Only the specified regular metadata file is read; no symlink, FIFO,
    # artifact extraction, glob, or fallback to another file.
    descriptor = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(descriptor, "rb") as source:
        if not stat.S_ISREG(os.fstat(source.fileno()).st_mode):
            raise InvalidMetadata("metadata input is not a regular file")
        return source.read(MAX_BYTES + 1)


def verify_metadata(raw, platform, name, code):
    expected = intended_version(name, code)
    if not 0 < len(raw) <= MAX_BYTES:
        raise InvalidMetadata("metadata size invalid")
    if platform == "android":
        xml = raw.decode("utf-8-sig")
        if "<!DOCTYPE" in xml or "<!ENTITY" in xml:
            raise InvalidMetadata("unsupported Android metadata")
        root = ET.fromstring(xml)
        if root.tag != "manifest" or root.get("package") != "com.eduverse.eduverse_mobile":
            raise InvalidMetadata("unexpected Android package")
        if root.findall("uses-split") or any(
            key.rsplit("}", 1)[-1] in ("split", "isSplitRequired", "configForSplit")
            for node in (root, *root.findall("application"))
            for key in node.attrib
        ):
            raise InvalidMetadata("split Android metadata is not supported")
        if root.get(ANDROID_NS + "versionCodeMajor") not in (None, "0"):
            raise InvalidMetadata("extended Android version code is not supported")
        actual = root.get(ANDROID_NS + "versionName"), root.get(ANDROID_NS + "versionCode")
    elif platform == "ios":
        metadata = plistlib.loads(raw, dict_type=UniqueKeys)
        if not isinstance(metadata, dict) or metadata.get("CFBundleIdentifier") != (
            "com.eduverse.eduverseMobile"
        ):
            raise InvalidMetadata("unexpected iOS bundle")
        actual = metadata.get("CFBundleShortVersionString"), metadata.get("CFBundleVersion")
    else:
        raise InvalidMetadata("unknown platform")
    if actual != expected:
        raise InvalidMetadata("packaged version does not match the intended version")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=("android", "ios"), required=True)
    parser.add_argument("--build-name", required=True)
    parser.add_argument("--build-code", required=True)
    parser.add_argument("metadata", type=Path)
    args = parser.parse_args(argv)
    try:
        intended_version(args.build_name, args.build_code)
        verify_metadata(
            read_metadata(args.metadata), args.platform, args.build_name, args.build_code
        )
    except InvalidMetadata as error:
        print(f"FAIL mobile artifact version: {error}", file=sys.stderr)
        return 1
    except (OSError, ValueError, ET.ParseError, ExpatError, plistlib.InvalidFileException):
        print("FAIL mobile artifact version: unreadable or malformed metadata", file=sys.stderr)
        return 1
    print("PASS mobile artifact version: metadata match only; not signing or store evidence")
    return 0


if __name__ == "__main__":
    sys.exit(main())
