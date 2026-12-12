"""Offline staging manifest checks; requires PyYAML, not a Docker daemon.

Run from the repository root:
    python3 -m unittest discover -s infra/staging -p 'test_compose_contract.py'

These assertions do not prove Compose runtime, firewall enforcement, or readiness.
"""

from copy import deepcopy
from pathlib import Path
import re
import runpy
import unittest

import yaml

from guard import KEYS, PLATFORMS


ROOT = Path(__file__).resolve().parent
COMMON_SERVICE_KEYS = {
    "image", "platform", "user", "read_only", "cap_drop", "security_opt", "networks",
    "tmpfs", "environment", "secrets", "entrypoint",
}
SECRET_INPUTS = {
    "web-session-key": "STAGE_SESSION_KEY_FILE",
    "web-oidc-secret": "STAGE_OIDC_SECRET_FILE",
    "db-password": "STAGE_DB_PASSWORD_FILE",
    "db-ca": "STAGE_DB_CA_FILE",
}
WEB_ENV = {
    "STAGE_SCOPE", "EDUVERSE_API_ORIGIN", "EDUVERSE_WEB_ORIGIN", "EDUVERSE_OIDC_ISSUER",
    "EDUVERSE_OIDC_CLIENT_ID", "EDUVERSE_ALLOW_LOCAL_HTTP",
}
API_CONSTANTS = {
    "EDU_HTTP_BIND": "0.0.0.0",
    "EDU_DB_USER": "edu_app",
    "SPRING_FLYWAY_ENABLED": "false",
    "EDU_SCHEDULED_REPORT_RELEASE": "false",
    "EDU_ADMISSIONS_TEST_BLOB_STORE": "false",
    "EDU_PLATFORM_PROVISIONER_SUBJECTS": "",
    "EDU_DOCUMENT_INGEST_SUBJECTS": "",
    "EDU_DOCUMENT_SCANNER_SUBJECTS": "",
}
API_ENV = {*API_CONSTANTS, "STAGE_SCOPE", "EDU_DB_URL", "EDU_OIDC_ISSUER", "EDU_OIDC_AUDIENCE"}
ENTRYPOINT_BODY = {
    "web": [
        'test "$$STAGE_SCOPE" = synthetic-staging-only',
        "test -s /run/secrets/web-session-key",
        "test -s /run/secrets/web-oidc-secret",
        'EDUVERSE_SESSION_KEY="$$(cat /run/secrets/web-session-key)"',
        'EDUVERSE_OIDC_CLIENT_SECRET="$$(cat /run/secrets/web-oidc-secret)"',
        'test -n "$$EDUVERSE_SESSION_KEY" && test -n "$$EDUVERSE_OIDC_CLIENT_SECRET"',
        "export EDUVERSE_SESSION_KEY EDUVERSE_OIDC_CLIENT_SECRET",
        "exec node server.js",
    ],
    "api": [
        'test "$$STAGE_SCOPE" = synthetic-staging-only',
        "test -s /run/secrets/db-ca && test -r /run/secrets/db-ca",
        "test -s /run/secrets/db-password",
        'EDU_DB_PASSWORD="$$(cat /run/secrets/db-password)"',
        'test -n "$$EDU_DB_PASSWORD"',
        "export EDU_DB_PASSWORD",
        "exec java -jar /opt/eduverse/school-api.jar",
    ],
}


class UniqueLoader(yaml.SafeLoader):
    """Refuse duplicate map keys before validating the effective manifest."""

    def construct_mapping(self, node, deep=False):
        keys = set()
        for key_node, _ in node.value:
            key = self.construct_object(key_node, deep=deep)
            if not isinstance(key, str) or key in keys:
                raise yaml.YAMLError("staging manifest keys must be unique strings")
            keys.add(key)
        return super().construct_mapping(node, deep=deep)


def load_manifest(text):
    return yaml.load(text, Loader=UniqueLoader)


def required_input(value, name):
    return isinstance(value, str) and re.fullmatch(
        r"\${" + re.escape(name) + r":\?[^{}]+}", value
    ) is not None


class StagingComposeContract(unittest.TestCase):
    def setUp(self):
        self.source = (ROOT / "compose.yaml").read_text(encoding="utf-8")
        self.manifest = load_manifest(self.source)

    def assert_topology(self, manifest):
        self.assertEqual(set(manifest), {"name", "services", "networks", "secrets"})
        self.assertEqual(manifest["name"], "eduverse-synthetic-staging")
        self.assertEqual(set(manifest["services"]), {"web", "api"})
        self.assertEqual(manifest["networks"], {
            "backend": {"internal": True}, "web_oidc_egress": {}, "api_dependency_egress": {},
        })
        for name, uid, egress, extra in (
            ("web", 1000, "web_oidc_egress", {"ports"}),
            ("api", 10001, "api_dependency_egress", {"stop_grace_period"}),
        ):
            service = manifest["services"][name]
            self.assertEqual(set(service), COMMON_SERVICE_KEYS | extra)
            self.assertTrue(required_input(service["image"], f"STAGE_{name.upper()}_IMAGE"))
            self.assertTrue(required_input(service["platform"], "STAGE_PLATFORM"))
            self.assertEqual(service["user"], f"{uid}:{uid}")
            self.assertIs(service["read_only"], True)
            self.assertEqual(service["cap_drop"], ["ALL"])
            self.assertEqual(service["security_opt"], ["no-new-privileges:true"])
            self.assertEqual(service["networks"], {"backend": {}, egress: {"gw_priority": 1}})
        web, api = (manifest["services"][name] for name in ("web", "api"))
        self.assertEqual(web["ports"], ["127.0.0.1:13000:3000"])
        bounded_tmp = "/tmp:mode=1777,size=64m,noexec,nosuid,nodev"
        self.assertEqual(web["tmpfs"], [
            bounded_tmp,
            "/app/.next/cache:uid=1000,gid=1000,mode=0750,size=128m,noexec,nosuid,nodev",
        ])
        self.assertEqual(api["tmpfs"], [bounded_tmp])
        self.assertEqual(api["stop_grace_period"], "45s")

    def assert_runtime_inputs(self, manifest):
        web, api = (manifest["services"][name] for name in ("web", "api"))
        self.assertEqual(set(web["environment"]), WEB_ENV)
        self.assertEqual(set(api["environment"]), API_ENV)
        for name, service, mappings, secrets in (
            ("web", web, {
                "EDUVERSE_WEB_ORIGIN": "STAGE_WEB_ORIGIN",
                "EDUVERSE_OIDC_ISSUER": "STAGE_OIDC_ISSUER",
                "EDUVERSE_OIDC_CLIENT_ID": "STAGE_OIDC_CLIENT_ID",
            }, ["web-session-key", "web-oidc-secret"]),
            ("api", api, {
                "EDU_OIDC_ISSUER": "STAGE_OIDC_ISSUER",
                "EDU_OIDC_AUDIENCE": "STAGE_OIDC_AUDIENCE",
            }, ["db-password", "db-ca"]),
        ):
            self.assertEqual(service["secrets"], secrets)
            env = service["environment"]
            for key, variable in {**mappings, "STAGE_SCOPE": "STAGE_SCOPE"}.items():
                self.assertTrue(required_input(env[key], variable), key)
            self.assertEqual(service["entrypoint"][:2], ["/bin/sh", "-ec"])
            self.assertEqual(len(service["entrypoint"]), 3)
            self.assertEqual(service["entrypoint"][2].splitlines(), ENTRYPOINT_BODY[name])
        self.assertEqual(web["environment"]["EDUVERSE_API_ORIGIN"], "http://api:8080")
        self.assertEqual(web["environment"]["EDUVERSE_ALLOW_LOCAL_HTTP"], "0")
        api_env = api["environment"]
        self.assertEqual({key: api_env[key] for key in API_CONSTANTS}, API_CONSTANTS)
        self.assertRegex(api_env["EDU_DB_URL"],
                         r"\Ajdbc:postgresql://\${STAGE_DB_HOST:\?[^{}]+}:5432/"
                         r"eduverse_synthetic_staging\?sslmode=verify-full&sslrootcert=/run/secrets/db-ca\Z")
        self.assertEqual(set(manifest["secrets"]), set(SECRET_INPUTS))
        for mount, variable in SECRET_INPUTS.items():
            self.assertEqual(set(manifest["secrets"][mount]), {"file"})
            self.assertTrue(required_input(manifest["secrets"][mount]["file"], variable), mount)

    def test_trusted_gateway_topology_is_static_and_private(self):
        self.assert_topology(self.manifest)

    def test_both_images_use_the_same_required_reviewed_platform(self):
        for name, service in self.manifest["services"].items():
            with self.subTest(service=name):
                self.assertTrue(required_input(service.get("platform"), "STAGE_PLATFORM"))

    def test_rollout_platform_choices_match_the_offline_image_build_plan(self):
        build_contract = runpy.run_path(str(ROOT.parents[1] / "scripts" / "image_build_plan.py"))
        self.assertEqual(PLATFORMS, frozenset(build_contract["PLATFORMS"]))

    def test_exact_inputs_and_production_features_stay_disabled(self):
        self.assert_runtime_inputs(self.manifest)

    def test_guard_compose_and_example_require_the_same_literal_variables(self):
        required = set(re.findall(r"\${([A-Z][A-Z0-9_]+):\?", self.source))
        example = [
            line.partition("=")[0]
            for line in (ROOT / "public.env.example").read_text(encoding="utf-8").splitlines()
            if line and not line.startswith("#")
        ]
        self.assertEqual(len(example), len(set(example)))
        self.assertEqual(required, KEYS)
        self.assertEqual(set(example), KEYS)

    def test_duplicate_mapping_keys_refused(self):
        with self.assertRaises(yaml.YAMLError):
            load_manifest("services:\n  web: {}\n  web: {}\n")

    def test_topology_drift_is_caught(self):
        changes = (
            ("web", "ports", ["0.0.0.0:13000:3000"]),
            ("web", "platform", "linux/amd64"),
            ("api", "platform", "${STAGE_API_PLATFORM:?Set the API platform}"),
            ("api", "platform", "${STAGE_PLATFORM:-linux/amd64}"),
            ("api", "ports", ["127.0.0.1:18080:8080"]),
            ("api", "networks", {"backend": {}, "web_oidc_egress": {"gw_priority": 1}}),
            ("web", "read_only", False),
            ("api", "privileged", True),
            ("web", "tmpfs", self.manifest["services"]["web"]["tmpfs"] + ["/app:mode=0777"]),
            ("web", "tmpfs", [
                self.manifest["services"]["web"]["tmpfs"][0],
                self.manifest["services"]["web"]["tmpfs"][1].replace(",noexec", ""),
            ]),
            ("api", "tmpfs", ["/tmp:mode=1777,noexec,nosuid,nodev"]),
            ("api", "stop_grace_period", "1s"),
        )
        for name, field, value in changes:
            with self.subTest(service=name, field=field):
                manifest = deepcopy(self.manifest)
                manifest["services"][name][field] = value
                with self.assertRaises(AssertionError):
                    self.assert_topology(manifest)

    def test_launch_contract_drift_is_caught(self):
        changes = (
            ("web", "cat /run/secrets/web-session-key", "cat /run/secrets/nonexistent-example"),
            ("web", "exec node server.js", "exec node mismatched-entry.js"),
            ("api", "/opt/eduverse/school-api.jar", "/opt/eduverse/mismatched-artifact.jar"),
            ("api", "exec java -jar", "java -jar"),
        )
        for name, expected, unexpected in changes:
            with self.subTest(service=name, changed=expected):
                manifest = deepcopy(self.manifest)
                launch = manifest["services"][name]["entrypoint"]
                self.assertIn(expected, launch[2])
                launch[2] = launch[2].replace(expected, unexpected)
                with self.assertRaises(AssertionError):
                    self.assert_runtime_inputs(manifest)

    def test_runtime_input_drift_is_caught(self):
        changes = (
            ("SPRING_FLYWAY_ENABLED", "true"),
            ("EDU_DB_URL", "jdbc:postgresql://db:5432/eduverse_synthetic_staging?sslmode=require"),
            ("EDU_DB_USER", "postgres"),
            ("EDU_DOCUMENT_INGEST_SUBJECTS", "fixture-subject"),
        )
        for field, value in changes:
            with self.subTest(field=field):
                manifest = deepcopy(self.manifest)
                manifest["services"]["api"]["environment"][field] = value
                with self.assertRaises(AssertionError):
                    self.assert_runtime_inputs(manifest)


if __name__ == "__main__":
    unittest.main()
