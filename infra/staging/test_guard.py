"""Offline unit tests. Container-UID checks are simulated on an unprivileged host."""

import base64
import hashlib
import re
import ssl
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import guard


class GuardTests(unittest.TestCase):
    def setUp(self):
        working = tempfile.TemporaryDirectory()
        self.addCleanup(working.cleanup)
        self.path = Path(working.name)
        self.env = {
            "STAGE_SCOPE": "synthetic-staging-only",
            "STAGE_WEB_IMAGE": "registry.stage.example.org/eduverse/web@sha256:"
                + hashlib.sha256(b"synthetic-web-do-not-pull").hexdigest(),
            "STAGE_API_IMAGE": "registry.stage.example.org/eduverse/api@sha256:"
                + hashlib.sha256(b"synthetic-api-do-not-pull").hexdigest(),
            "STAGE_WEB_ORIGIN": "https://web.stage.example.org",
            "STAGE_OIDC_ISSUER": "https://id.stage.example.org/realms/eduverse-synthetic",
            "STAGE_OIDC_CLIENT_ID": "eduverse-synthetic-web",
            "STAGE_OIDC_AUDIENCE": "eduverse-synthetic-api",
            "STAGE_DB_HOST": "db.stage.example.org",
        }
        for key in guard.FILES:
            path = self.path / key
            self.env[key] = str(path)
            payload = hashlib.sha256(key.encode()).digest()
            if key == "STAGE_SESSION_KEY_FILE":
                payload = base64.urlsafe_b64encode(payload).rstrip(b"=")
            elif key == "STAGE_DB_CA_FILE":
                # Use a local certificate fixture from the platform trust store.
                # This never resolves a host or initiates a TLS connection.
                cert = ssl.create_default_context().get_ca_certs(binary_form=True)[0]
                payload = ssl.DER_cert_to_PEM_cert(cert).encode()
            else:
                payload = payload.hex().encode()
            path.write_bytes(payload)
            path.chmod(0o400)

        self.envfile = self.path / "stage.env"
        inspect = guard.checked_file

        def scoped_file(key, value, expected_uid):
            if expected_uid != guard.FILES[key]:
                self.fail("unexpected mount UID")
            # Exercise real mode, hardlink, symlink and location checks but
            # substitute this process's UID; it cannot chown another user's file.
            return inspect(key, value, self.path.stat().st_uid)

        replacing = patch.object(guard, "checked_file", side_effect=scoped_file)
        replacing.start()
        self.addCleanup(replacing.stop)

    def validate(self, extra=""):
        self.envfile.write_text("\n".join(f"{k}={v}" for k, v in self.env.items()) + "\n" + extra)
        guard.validate(self.envfile)

    def rejected(self, diagnostic):
        with self.assertRaisesRegex(guard.ConfigurationError, re.escape(diagnostic)):
            self.validate()

    def test_valid_literal_configuration(self):
        self.validate()

    def test_refuses_live_scope(self):
        self.env["STAGE_SCOPE"] = "production"
        self.rejected("STAGE_SCOPE")

    def test_pinned_image_required(self):
        self.env["STAGE_API_IMAGE"] = "registry.stage.example.org/eduverse/api:latest"
        self.rejected("STAGE_API_IMAGE")

    def test_plain_http_refused(self):
        self.env["STAGE_OIDC_ISSUER"] = "http://id.stage.example.org/realms/eduverse-synthetic"
        self.rejected("STAGE_OIDC_ISSUER")

    def test_database_reusing_oidc_host_refused(self):
        self.env["STAGE_DB_HOST"] = "id.stage.example.org"
        self.rejected("three distinct DNS hostnames")

    def test_unknown_flyway_override_refused(self):
        self.env["SPRING_FLYWAY_ENABLED"] = "true"
        self.rejected("unknown")

    def test_duplicate_public_setting_refused(self):
        with self.assertRaisesRegex(guard.ConfigurationError, "repeated"):
            self.validate(extra="STAGE_DB_HOST=other.stage.example.org\n")

    def test_permissive_file_refused(self):
        Path(self.env["STAGE_SESSION_KEY_FILE"]).chmod(0o440)
        self.rejected("mode-0400")

    def test_symlink_refused(self):
        link = self.path / "link"
        link.symlink_to(self.env["STAGE_SESSION_KEY_FILE"])
        self.env["STAGE_SESSION_KEY_FILE"] = str(link)
        self.rejected("non-symlink")

    def test_insecure_key_refused(self):
        self.replace_payload("STAGE_SESSION_KEY_FILE", b"A" * 43)
        self.rejected("32-byte key")

    def test_mixed_ca_private_key_refused(self):
        key = "STAGE_DB_CA_FILE"
        cert = Path(self.env[key]).read_bytes()
        self.replace_payload(key, cert + b"\n-----BEGIN PRIVATE KEY-----\nFAKE\n")
        self.rejected("certificates only")

    def test_reused_credentials_refused(self):
        password = Path(self.env["STAGE_DB_PASSWORD_FILE"]).read_bytes()
        self.replace_payload("STAGE_OIDC_SECRET_FILE", password)
        self.rejected("credentials must not be reused")

    def replace_payload(self, key, payload):
        path = Path(self.env[key])
        path.chmod(0o600)
        path.write_bytes(payload)
        path.chmod(0o400)


if __name__ == "__main__":
    unittest.main()
