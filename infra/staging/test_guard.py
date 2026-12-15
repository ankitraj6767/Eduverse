"""Offline unit tests. Container-UID checks are simulated on an unprivileged host."""

import base64
import hashlib
import os
import re
import ssl
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import guard


# Inert public certificate with basicConstraints CA:FALSE. No key is retained
# and the test does not perform TLS verification or open a connection.
SYNTHETIC_LEAF = b"""-----BEGIN CERTIFICATE-----
MIIBpTCCAUqgAwIBAgIUNDeZf9PGLqtWiBgg7jllfwVs7EgwCgYIKoZIzj0EAwIw
KTEnMCUGA1UEAwweZWR1dmVyc2UtaW5lcnQtZml4dHVyZS5pbnZhbGlkMB4XDTI2
MTEyODIzMjUxNVoXDTI2MTEyOTIzMjUxNVowKTEnMCUGA1UEAwweZWR1dmVyc2Ut
aW5lcnQtZml4dHVyZS5pbnZhbGlkMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE
zANceejJT+bU+p6fbO/Umf97VfgPas4kdZyhI0GxMUf9moa4agRuBVe1R4RPkWak
VJLzbE/kgzqtZxnODDZW26NQME4wHQYDVR0OBBYEFImgqFlZMb4FzOokHQNxWIkx
bbrAMB8GA1UdIwQYMBaAFImgqFlZMb4FzOokHQNxWIkxbbrAMAwGA1UdEwEB/wQC
MAAwCgYIKoZIzj0EAwIDSQAwRgIhAL24ckD6MwJnxLi6M2fs04Hm+lydzeRku3Bo
SlJpN9KkAiEA0UxbfndrkOH5J9sSt7mF5jqtvxS8l5v1biqaVgLuKVw=
-----END CERTIFICATE-----
"""


class GuardTests(unittest.TestCase):
    def setUp(self):
        working = tempfile.TemporaryDirectory()
        self.addCleanup(working.cleanup)
        self.path = Path(working.name).resolve()
        self.env = {
            "STAGE_SCOPE": "synthetic-staging-only",
            "STAGE_PLATFORM": "linux/amd64",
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
        # All mount contents must come from the already checked descriptors.
        with patch.object(Path, "read_bytes", side_effect=AssertionError("path reread")):
            self.validate()

    def test_env_input_accepts_crlf_but_refuses_other_line_separators(self):
        inputs = [f"{key}={value}" for key, value in self.env.items()]
        self.envfile.write_bytes(("\r\n".join(inputs) + "\r\n").encode())
        self.assertEqual(guard.config(self.envfile), self.env)
        for separator in ("\r", "\v", "\f", "\x1c", "\x85", "\u2028"):
            with self.subTest(separator=repr(separator)):
                self.envfile.write_bytes(separator.join(inputs).encode())
                with self.assertRaisesRegex(guard.ConfigurationError, "use LF or CRLF"):
                    guard.config(self.envfile)

    def test_env_input_refuses_checkout_symlink_and_oversize(self):
        self.validate()
        with patch.object(guard, "CHECKOUT", self.path):
            with self.assertRaisesRegex(guard.ConfigurationError, "outside the checkout"):
                guard.config(self.envfile)
        symlink = self.path / "stage-link.env"
        symlink.symlink_to(self.envfile)
        with self.assertRaisesRegex(guard.ConfigurationError, "non-symlink env file"):
            guard.config(symlink)
        self.envfile.write_bytes(b"x" * (guard.MAX_CONFIG_BYTES + 1))
        with self.assertRaisesRegex(guard.ConfigurationError, "up to 32 KiB"):
            guard.config(self.envfile)

    def test_env_input_refuses_changed_descriptor_metadata(self):
        self.validate()
        with patch.object(guard, "mount_version", side_effect=["first", "second"]):
            with self.assertRaisesRegex(guard.ConfigurationError, "config: file changed"):
                guard.config(self.envfile)

    def test_env_input_refuses_nonregular_open_without_blocking(self):
        fifo = self.path / "config-fifo"
        os.mkfifo(fifo, 0o600)
        real_open = os.open

        def nonblocking_final(path, flags, *args, **kwargs):
            if path == fifo.name:
                self.assertTrue(flags & os.O_NONBLOCK)
            return real_open(path, flags, *args, **kwargs)

        with patch.object(guard.os, "open", side_effect=nonblocking_final):
            with self.assertRaisesRegex(guard.ConfigurationError, "nonempty regular file"):
                guard.config(fifo)

    def test_refuses_live_scope(self):
        self.env["STAGE_SCOPE"] = "production"
        self.rejected("STAGE_SCOPE")

    def test_staging_requires_platform_instead_of_host_default(self):
        self.env.pop("STAGE_PLATFORM", None)
        self.rejected("missing settings: STAGE_PLATFORM")

    def test_platform_matches_reviewed_architectures_only(self):
        for value in ("linux/amd64", "linux/arm64"):
            with self.subTest(platform=value):
                self.env["STAGE_PLATFORM"] = value
                self.validate()
        for value in ("linux/arm/v7", "windows/amd64", "linux/arm64/v8", "amd64", "linux/AMD64"):
            with self.subTest(platform=value):
                self.env["STAGE_PLATFORM"] = value
                with patch.object(guard, "checked_file", side_effect=AssertionError("mount read")):
                    self.rejected("STAGE_PLATFORM")

    def test_pinned_image_required(self):
        self.env["STAGE_API_IMAGE"] = "registry.stage.example.org/eduverse/api:latest"
        self.rejected("STAGE_API_IMAGE")

    def test_image_repository_components_follow_distribution_grammar(self):
        for key in ("STAGE_WEB_IMAGE", "STAGE_API_IMAGE"):
            original = self.env[key]
            registry = original.split("/", 1)[0]
            digest = original.split("@", 1)[1]
            for path in ("app", "education.v2/edu__verse/api--private1", "edu_verse/api-v1"):
                with self.subTest(image=key, path=path):
                    self.env[key] = f"{registry}/{path}@{digest}"
                    self.validate()
            for path in ("-app", "app-", "edu..verse/api", "edu___verse/api",
                         "eduverse/../api", "eduverse/api._test"):
                with self.subTest(image=key, path=path):
                    self.env[key] = f"{registry}/{path}@{digest}"
                    with patch.object(guard, "checked_file", side_effect=AssertionError("mount read")):
                        self.rejected(key)
            self.env[key] = original

    def test_registry_port_range_for_both_images(self):
        for key in ("STAGE_WEB_IMAGE", "STAGE_API_IMAGE"):
            original = self.env[key]
            registry, path = original.split("/", 1)
            for port in (None, 1, 443, 65535, 0, 65536, 99999):
                with self.subTest(image=key, port=port):
                    host = registry if port is None else f"{registry}:{port}"
                    self.env[key] = f"{host}/{path}"
                    if port is None or 1 <= port <= 65535:
                        self.validate()
                    else:
                        with patch.object(guard, "checked_file", side_effect=AssertionError("mount read")):
                            self.rejected(f"{key}: registry port must be between 1 and 65535")
            self.env[key] = original

    def test_plain_http_refused(self):
        self.env["STAGE_OIDC_ISSUER"] = "http://id.stage.example.org/realms/eduverse-synthetic"
        self.rejected("STAGE_OIDC_ISSUER")

    def test_staging_sign_in_contract_refuses_ambiguous_inputs_before_mount_reads(self):
        for key, invalid, diagnostic in (
            ("STAGE_OIDC_AUDIENCE", self.env["STAGE_OIDC_CLIENT_ID"],
             "the web client and the API audience must be separate"),
            ("STAGE_WEB_ORIGIN", self.env["STAGE_WEB_ORIGIN"] + "/auth/callback",
             "STAGE_WEB_ORIGIN: expected a canonical HTTPS DNS origin"),
            ("STAGE_OIDC_ISSUER", self.env["STAGE_OIDC_ISSUER"] + "/",
             "STAGE_OIDC_ISSUER: expected a canonical HTTPS DNS origin or issuer"),
        ):
            with self.subTest(key=key):
                with patch.dict(self.env, {key: invalid}), patch.object(
                    guard, "checked_file", side_effect=AssertionError("mount read before OIDC validation"),
                ):
                    self.rejected(diagnostic)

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

    def test_symlinked_parent_refused(self):
        target = self.path / "mounts"
        target.mkdir()
        file = Path(self.env["STAGE_SESSION_KEY_FILE"])
        file = file.rename(target / file.name)
        link = self.path / "mount-link"
        link.symlink_to(target, target_is_directory=True)
        self.env["STAGE_SESSION_KEY_FILE"] = str(link / file.name)
        self.rejected("non-symlink")

    @unittest.skipUnless(hasattr(os, "O_PATH"), "Linux descriptor walk")
    def test_execute_only_parent_can_hold_a_regular_mount(self):
        private = self.path / "private"
        private.mkdir()
        key = "STAGE_SESSION_KEY_FILE"
        file = Path(self.env[key])
        self.env[key] = str(file.rename(private / file.name))
        private.chmod(0o100)
        try:
            self.validate()
        finally:
            private.chmod(0o700)

    def test_checkout_containment_and_noncanonical_parent_refused(self):
        with patch.object(guard, "CHECKOUT", self.path):
            self.rejected("outside the checkout")
        self.env["STAGE_SESSION_KEY_FILE"] = str(
            self.path / ".." / self.path.name / "STAGE_SESSION_KEY_FILE"
        )
        self.rejected("canonical absolute")

    def test_hardlinked_mount_refused(self):
        path = Path(self.env["STAGE_SESSION_KEY_FILE"])
        (self.path / "second-link").hardlink_to(path)
        self.rejected("expected a regular mode-0400 file")

    def test_nonregular_descriptor_open_is_nonblocking(self):
        key = "STAGE_SESSION_KEY_FILE"
        fifo = self.path / "fixture-fifo"
        os.mkfifo(fifo, 0o400)
        self.env[key] = str(fifo)
        real_open = os.open

        # The mock stops a blocking regression before calling real open.
        def nonblocking_final(path, flags, *args, **kwargs):
            if path == fifo.name:
                self.assertTrue(flags & os.O_NONBLOCK)
            return real_open(path, flags, *args, **kwargs)

        with patch.object(guard.os, "open", side_effect=nonblocking_final):
            self.rejected("expected a regular mode-0400 file")

    def test_empty_and_oversized_mounts_refused(self):
        key = "STAGE_SESSION_KEY_FILE"
        for count in (0, guard.MAX_MOUNT_BYTES + 1):
            with self.subTest(count=count):
                self.replace_payload(key, b"x" * count)
                self.rejected("unexpected file size")

    def test_changed_descriptor_metadata_refused(self):
        with patch.object(guard, "mount_version", side_effect=["config", "config", "first", "second"]):
            self.rejected("mounted file changed during inspection")

    def test_insecure_key_refused(self):
        self.replace_payload("STAGE_SESSION_KEY_FILE", b"A" * 43)
        self.rejected("32-byte key")

    def test_endpoint_certificate_refused_alone_or_mixed_with_ca(self):
        key = "STAGE_DB_CA_FILE"
        ca = Path(self.env[key]).read_bytes()
        for payload in (SYNTHETIC_LEAF, ca + SYNTHETIC_LEAF):
            with self.subTest(mixed=payload != SYNTHETIC_LEAF):
                self.replace_payload(key, payload)
                self.rejected("expected CA certificates only")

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
