# Optional signed Flutter staff admission progress

This source-only opt-in lane reuses the independently reviewed V96 **disposable
synthetic applicant-status fixture**. It does not change or run the historical
applicant-status launcher or its one-time workflow. It uses production
`SchoolDirectory` methods with a fresh in-memory sign-in fixture and real Dart
HTTP to the loopback Spring API using genuine Keycloak bearer tokens. This is
not device OAuth, app links, persistence, TLS or deployment qualification.

## Exact reviewed host prerequisites

Use a disposable Linux host, a local Docker Unix socket (Engine >= 28 and
Compose >= 2.24.4), Java 21, Maven >= 3.9, and the verified Flutter 3.50.1 SDK
with the existing pinned archive hash and locked host dependencies. Pre-cache
the exact Maven and Flutter dependencies before fixture creation; no online
dependency fetches occur in the launcher. Optional
`EDUVERSE_SYNTHETIC_MAVEN_CACHE` points to the absolute, approved repository
cache; `PUB_CACHE` is likewise an absolute preloaded cache. Use only free
loopback ports 15432, 18080 and 18081, on a single isolated test slot.

The caller must review and pin the full immutable source commit and its API
and mobile subtree hashes, then supply those exact pins from the independently
reviewed future lane. Never substitute an arbitrary HEAD or relax this gate.

```sh
EDUVERSE_RUN_SIGNED_STAFF_ADMISSION=1 \
  bash scripts/test-live-signed-staff-admission.sh \
  FULL_REVIEWED_COMMIT_SHA FULL_REVIEWED_API_TREE_SHA FULL_REVIEWED_MOBILE_TREE_SHA
```

The launcher verifies the exact clean checkout, unchanged reviewed fixture
inputs, tree pins, resolved Compose loopback ports, pinned image versions,
read-only fixture mounts, dedicated volume names, and offline dependencies.
It freezes inputs into a private directory, starts a new isolated stack,
mints synthetic short-lived tokens without printing them, seeds the existing
V96 fixture and runs exactly
`qa/signed_staff_admission_case_test.dart`. The checked-in test only allows
nine exact GET requests: one authorized Cedar registrar membership and case
list, one exact selected admission progress (case, pipeline, history and
current membership), one cross-tenant server denial, one unlinked guardian
membership and server denial. A foreign case link and a signed-out stale
selection must be rejected without HTTP. All records in this test are
fictional, no case is modified, and no credentials are printed.

For an equivalent independently authorized disposable fixture, the test also
accepts only the existing exact private mode-0600 `report-fixtures.json`
within a symlink-free mode-0700 `/tmp/edu-auth-check.XXXXXX` (or the
documented `/workspace/shared` equivalent). It exclusively accepts the fixed
loopback issuer and API, five distinct short-lived synthetic Keycloak claims,
and fixed known fixture routes. Run manually from a **private frozen copy**
of the pinned mobile library and dependencies:

```sh
EDUVERSE_SIGNED_DART_STAFF_ADMISSION=1 \
EDUVERSE_SIGNED_DART_STAFF_ADMISSION_FIXTURE="$fixture_dir/report-fixtures.json" \
flutter test --no-pub --concurrency=1 qa/signed_staff_admission_case_test.dart
```

No raw logs, token files, passwords, resolved Compose configuration, or runtime
screenshots may be collected or uploaded. The migration owner must verify
`SELECT public.qa_v96_verified_applicant_status_audit();` returns
`unchanged`. Teardown removes the exact disposable Compose project and
temporary credentials/logs on every exit path. Only one passed, unskipped
named test, the unchanged owner audit and successful scoped teardown qualify.

This is a proposed acceptance lane until an independently reviewed hosted
run is recorded. It does not establish a successful signed Flutter run by
source inspection alone and does not use real applicant records.
