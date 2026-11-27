### Optional: signed Flutter applicant-status contract

This is a read-only host-side Flutter check against a fresh **synthetic** Keycloak / Spring / PostgreSQL stack. It is not part of `flutter test`, and it does not verify the mobile browser sign-in, app links, device storage, TLS, or deployment.

1. On a disposable POSIX host, run the API at exactly `http://127.0.0.1:18080` and Keycloak at `http://localhost:18081/realms/eduverse`. Bind both to loopback; never redirect or share these ports. Use a fresh database and import the Eduverse test realm. Apply `infra/postgres/demo-school.sql` and `infra/postgres/live-verified-applicant-status.sql` using the exact subjects minted for this run. Create only synthetic users, leave the reviewer unverified, and do not enable admissions document storage or outbound services.
2. Have the disposable launcher use `umask 077` and `mktemp -d /workspace/shared/edu-auth-check.XXXXXX` (mode `0700`). Mint fresh short-lived Keycloak access tokens for `registrar`, `reviewer`, `publisher`, `guardian`, and `student`, audience `eduverse-api`, in a regular mode-`0600` file called `report-fixtures.json` in that directory, using the established report fixture JSON shape. Resolve the path without symlinks. Do not print the file or put JWTs, keys or passwords in shell command arguments, Dart defines, logs, or the repository. The launcher provides only the file path to Flutter.
3. With pinned Flutter dependencies available, run from `apps/mobile`, substituting the existing disposable directory (not a token):
   ```sh
   EDUVERSE_SIGNED_DART_STATUS=1 \
     EDUVERSE_SIGNED_DART_STATUS_FIXTURE="$fixture_dir/report-fixtures.json" \
     flutter test --no-pub --concurrency=1 qa/signed_applicant_status_test.dart
   ```
4. Expect one passed test, not a skip. Using the migration owner on the same disposable database, `SELECT public.qa_v96_verified_applicant_status_audit();` must return `unchanged`. Stop all test services and remove the **entire** disposable directory, token file and private logs even on failure. Do not upload runtime artifacts. Run on only one test slot.

The current `scripts/test-live.sh` cannot supply this fixture directly: it uses ports 8080/8081, and its existing modes are the default browser suite and library, with different seeds/identities. The current standalone native harness can replay this check in the pinned cloud tooling environment; a checkout-only automated command still needs a supported launcher integrating the alternate loopback bindings, temporary credentials, isolated seed and owner audit. Do not work around fixture checks by pointing the test at a development or production identity server.

The verified V98 run with the V97 data sources passed this scenario with
11 exact GET requests and five genuine synthetic Keycloak identities
against Spring Boot and PostgreSQL 17.12 after 89 migrations. The owner
audit found no writes. The test never sends a cancellation request.
