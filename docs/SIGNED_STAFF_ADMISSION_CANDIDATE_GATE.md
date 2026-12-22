# Exact reviewed signed Flutter staff admission candidate gate

This one-case opt-in gate accepts only the three reviewed additions:
`apps/mobile/qa/SIGNED_STAFF_ADMISSION_CASE.md`,
`apps/mobile/qa/signed_staff_admission_case_test.dart`, and
`scripts/test-live-signed-staff-admission.sh`. It also pins the nine retained
V96 fixture and SDK/lock inputs byte-for-byte. It is not an ordinary
Flutter candidate, a generic executable-file allowlist, the historical
applicant-status gate, a production deployment, or a sandbox for unreviewed code.

A new source candidate must be one parent beyond the exact main base,
with only those additions at regular mode 100644. Publish a separate
manifest-only sibling on main, with `version: 1`, exact `base`,
`candidate`, `tree`, and sorted `paths`. Do not publish candidate
source, add arbitrary paths, or override the old fixture, historical
runner, SDK hash, lockfile, or event/checkout controls to make this run.
One hosted non-forced main push with run attempt 1 is the only accepted trigger.

The isolated job checks the exact clean detached checkout and event
independently. It prewarms Maven and the SHA-256-pinned Flutter SDK/locked
package dependencies using a private archive of the reviewed source, then
passes no job secrets, credentials or inherited dependency cache to the
launcher. The private prewarmed caches contain only this run's dependencies.
The verified launcher requires local disposable Docker, genuine short-lived
synthetic Keycloak identities, native app-role Spring and actual Dart HTTP
through production SchoolDirectory methods. It verifies only one exact
named, unskipped test, unchanged V96 owner comparison, and successful
cleanup. No raw logs, secrets or fixture files are collected as artifacts.

A failed dependency, isolation, preflight, authorization, test, owner
comparison or cleanup is **not** qualified. A success establishes this
bounded signed synthetic host evidence only; no device OAuth, persistence,
TLS callback, physical Android/iOS, production data or deployment claim.
The ordinary full Clients/API checks on the published exact source remain
separate. No live records or production configuration are permitted.
