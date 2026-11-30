### Optional: signed Flutter applicant-status contract

This is a read-only host-side Flutter check against a fresh **synthetic** Keycloak / Spring / PostgreSQL stack. It is not part of `flutter test`, and it does not verify the mobile browser sign-in, app links, device storage, TLS, or deployment.

#### Clean-checkout launcher

On Linux, use a local Docker Unix socket, Docker Engine server 28.0.0+,
Docker Compose v2.24.4+, Java 21, Maven 3.9+, and the pinned Flutter 3.50.1
SDK. Earlier Engine servers do not guarantee
[localhost-only published ports](https://docs.docker.com/engine/network/port-publishing/). Pre-cache the Linux
Flutter engine and locked Dart dependencies as documented in the [mobile
README](../README.md). The stack uses PostgreSQL 17.12 and Keycloak 26.8.2
from the repository Compose file. Free loopback ports 15432, 18080 and 18081
and at least 2 GiB free in the checkout and temporary filesystems are needed.

```sh
bash scripts/test-live.sh --verified-applicant-status
```

This mode only provisions the signed Flutter fixture; it does not run the
browser or library suites. It checks the resolved Compose port mappings before
starting, runs the protected owner audit, then tears down the isolated stack
and temporary credentials/logs. Do not collect raw runtime files as artifacts.
The [hosted Compose qualification](https://github.com/ankitraj6767/Eduverse/actions/runs/46368730576)
at [`bff6f0e`](https://github.com/ankitraj6767/Eduverse/commit/bff6f0e2b15670c29d3aab204814749a35d2b32e)
passed one signed test without skips, reported unchanged protected data, and
confirmed teardown and private fixture cleanup. The test uses bounded Docker
JSON-file logging for these disposable services. It does not qualify a native
device build, active production access, or deployment.

#### Supplying an equivalent disposable fixture

1. On a disposable POSIX host, run the API at exactly `http://127.0.0.1:18080` and Keycloak at `http://localhost:18081/realms/eduverse`. Bind both to loopback; never redirect or share these ports. Use a fresh database and import the Eduverse test realm. Apply `infra/postgres/demo-school.sql` and `infra/postgres/live-verified-applicant-status.sql` using the exact subjects minted for this run. Create only synthetic users, leave the reviewer unverified, and do not enable admissions document storage or outbound services.
2. Have the disposable launcher use `umask 077` and `mktemp -d /tmp/edu-auth-check.XXXXXX` (or the native harness’s existing `/workspace/shared` equivalent) (mode `0700`). Mint fresh short-lived Keycloak access tokens for `registrar`, `reviewer`, `publisher`, `guardian`, and `student`, audience `eduverse-api`, in a regular mode-`0600` file called `report-fixtures.json` in that directory, using the established report fixture JSON shape. Resolve the path without symlinks. Do not print the file or put JWTs, keys or passwords in shell command arguments, Dart defines, logs, or the repository. The launcher provides only the file path to Flutter.
3. With pinned Flutter dependencies available, run from `apps/mobile`, substituting the existing disposable directory (not a token):
   ```sh
   EDUVERSE_SIGNED_DART_STATUS=1 \
     EDUVERSE_SIGNED_DART_STATUS_FIXTURE="$fixture_dir/report-fixtures.json" \
     flutter test --no-pub --concurrency=1 qa/signed_applicant_status_test.dart
   ```
4. Expect one passed test, not a skip. Using the migration owner on the same disposable database, `SELECT public.qa_v96_verified_applicant_status_audit();` must return `unchanged`. Stop all test services and remove the **entire** disposable directory, token file and private logs even on failure. Do not upload runtime artifacts. Run on only one test slot.

Do not work around the fixed loopback, private file, or synthetic actor checks
by pointing the test at any other identity or application service.

The verified V98 run with the V97 data sources passed this scenario with
11 exact GET requests and five genuine synthetic Keycloak identities
against Spring Boot and PostgreSQL 17.12 after 89 migrations. The owner
audit found no writes. The test never sends a cancellation request.
