#!/usr/bin/env python3
"""Synthetic metadata and CLI checks only; no Docker daemon or credential access."""
import json
from pathlib import Path
import subprocess
import sys
import unittest

SCRIPT = Path(__file__).with_name("verify_image_runtime_metadata.py")
IMAGE = "sha256:" + "a" * 64
BASE = {"format": "eduverse.image-runtime-metadata/v1", "imageId": IMAGE,
        "os": "linux", "architecture": "amd64", "user": "10001:10001",
        "workingDir": "/opt/eduverse", "volumes": None}


class RuntimeMetadata(unittest.TestCase):
    def run_check(self, data=None, args=None, **edits):
        if data is None:
            data = json.dumps(BASE | edits).encode()
        return subprocess.run([sys.executable, "-I", str(SCRIPT),
                               *(args if args is not None else ["api", "linux/amd64", IMAGE])],
                              input=data, capture_output=True, check=False, timeout=4)

    def assert_refused(self, **kw):
        result = self.run_check(**kw)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout, b"")
        self.assertEqual(result.stderr, b"Reviewed image metadata refused.\n")

    def test_exact_api_and_web_configs(self):
        for params in ({}, {"args": ["web", "linux/arm64", IMAGE], "architecture": "arm64",
                            "user": "1000:1000", "workingDir": "/app", "volumes": {}}):
            result = self.run_check(**params)
            self.assertEqual(result.returncode, 0)
            self.assertIn(b"no container execution verified", result.stdout)
            self.assertEqual(result.stderr, b"")

    def test_floating_or_unexpected_image_id(self):
        self.assert_refused(args=["api", "linux/amd64", "eduverse-api:latest"])
        self.assert_refused(imageId="sha256:" + "b" * 64)

    def test_root_or_unverified_user_refused(self):
        for user in ("", "root", "0:0", "10001:0", "10001", "10001:10001 ", None, True):
            self.assert_refused(user=user)

    def test_implicit_writable_volume_refused(self):
        for volumes in ({"/app": {}}, {"/tmp": {}}, [], "", False):
            self.assert_refused(volumes=volumes)

    def test_platform_and_cwd_refused(self):
        self.assert_refused(workingDir="/tmp")
        self.assert_refused(architecture="arm64")
        self.assert_refused(os="windows")
        self.assert_refused(args=["api", "linux/386", IMAGE])

    def test_unexpected_field_or_noncanonical_structure_without_leaks(self):
        self.assert_refused(Env=["SYNTHETIC_CANARY=not-a-credential"])
        self.assert_refused(data=b"[]")
        self.assert_refused(data=json.dumps(BASE).replace("{", '{"user":"0:0",', 1).encode())
        self.assert_refused(data=json.dumps(BASE).replace("null", "NaN", 1).encode())
        self.assert_refused(format="eduverse.other/v1")

    def test_bounded_utf8_and_complete_json_only(self):
        for body in (b"", b"\xff", b"{", json.dumps(BASE).encode() + b"\n{}", b" " * 4097):
            self.assert_refused(data=body)


if __name__ == "__main__":
    unittest.main(verbosity=2)
