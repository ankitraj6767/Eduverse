# Release gates

These gates apply to a first real school. Passing one synthetic slice does not
make a module, client, or deployment ready. Preserve evidence by commit and
environment, including attempted or failed checks.

| Gate | Required evidence |
| --- | --- |
| Source and CI | Clean-source API and client builds; green PostgreSQL, browser and mobile checks for the pinned commit. Run the Compose live workflow from a clean runner, including signed-token negative tests and teardown. Build and scan both OCI images on their target platform; prove the process is non-root and can run with its intended writable directories only. |
| Tenant boundary | Real signed OIDC tokens across synthetic schools and roles; deny wrong issuer, audience, signature and expiry; deny inactive membership, unassigned classes, a revoked family link, the wrong child, and swapped tenant/resource identifiers. Verify denials do not change records or append successful-action audit events. |
| Academic lifecycle | From class placement through attendance, scoped corrections, examination marks, report draft, review and release, preserve exact history through correction, withdrawal and promotion. Verify disabled modules do not delete records, and stale revisions cannot overwrite a newer decision. |
| Mobile | Verify Android and iOS signed builds on supported physical devices. Register owned HTTPS callback association files; check authorization at cold start, refresh, back navigation, entry with revoked roles, app switching, background and private content capture. Budget and test longer offline use separately. |
| Admissions documents | Bind every scan and download to an immutable object version and exact digest, reject mismatched or out-of-order callbacks and expired authorization, and verify storage encryption, scanning quarantine, access revocation and retention. Current synthetic metadata checks do not satisfy actual file storage tests. |
| Billing | Run sandbox payment, reconciliation, duplicates, idempotent webhook retries, failed payment, refunds and invoice history. Do not send live payments, notifications, or receipts from synthetic staging. |
| Production operations | User-approved hosting and access; actual TLS/OIDC settings; restricted ingress, separate migration/runtime permissions and managed secrets; alerting and audit retention; load and accessibility testing; verified backup restore and rollback/forward recovery. Never seed real learners while rehearsing. |

The API and Web container recipes and isolated CI checks are in the repository;
the services are not deployed. Start rollout with synthetic staging after a target is approved.
Use [the requirements](PRODUCT_REQUIREMENTS.md) and
[implementation tracker](IMPLEMENTATION_TRACKER.md) for module-level scope and
current verification.
For installed-app configuration compatibility and fallback, use the separate
[Scenario J qualification](SCENARIO_J_CONFIGURATION_COMPATIBILITY.md).

## Post-build local image metadata check

On an approved runner, inspect only a trusted, already-built disposable
API or Web image. Use its independently recorded local image ID (for example,
the build's `--iidfile` value), not a tag or registry manifest digest. Set
`component` to `api` or `web`, and `platform` to the reviewed
`linux/amd64` or `linux/arm64`. Project only the fields below, not the full
inspection output or its environment.

```sh
(
  set -o pipefail
  docker image inspect --format '{"format":"eduverse.image-runtime-metadata/v1","imageId":{{json .Id}},"os":{{json .Os}},"architecture":{{json .Architecture}},"user":{{json .Config.User}},"workingDir":{{json .Config.WorkingDir}},"volumes":{{json .Config.Volumes}}}' "${reviewed_iid:?}" |
    python3 -I scripts/verify_image_runtime_metadata.py "${component:?}" "${platform:?}" "$reviewed_iid"
)
```

This confirms image-config defaults only: the pinned ID and platform, intended
non-root UID/GID and working directory, and no declared anonymous volumes.
It does not build, scan or start an image, or prove the effective UID, read-only
root or permitted writable directories at runtime. Those separate checks
remain required.

### Hosted isolated startup evidence

The packaged `linux/amd64` API and Web passed disposable, loopback-only
startup checks. Both ran as non-root with a read-only root and bounded
writable temporary mounts; neither published a host port. Both jobs removed
their owned containers, local build tags and temporary inputs.

| Component | Exact hosted check | Observed |
| --- | --- | --- |
| API | [API/DB startup, `bc0b4ebf`](https://github.com/ankitraj6767/Eduverse/actions/runs/46404563388) | Packaged Java, PostgreSQL 17.12 on loopback, all 101 tracked Flyway migrations, restricted runtime JDBC role, application health and anonymous denial. |
| Web | [Standalone startup, `5d30be88`](https://github.com/ankitraj6767/Eduverse/actions/runs/46405681779) | Packaged Next.js default command and packaged health check, homepage, and a signed-out workspace with private/no-store caching, no indexing and no issued cookie. |

These are local image builds on hosted runners, not published registry images.
They did not qualify an image scan, production signing, another CPU
architecture, a shared deployment or the signed-in end-to-end release flows.

## No-start live acceptance checklist

Use an already-approved disposable non-root runner with private loopback,
exclusive test slots, no pre-existing fixtures, and no production credentials.
In a clean synthetic checkout, set `reviewed_sha` to the approved full Git
commit and check:

```sh
(
  set -eu
  test "$(git rev-parse HEAD)" = "${reviewed_sha:?set the approved full commit SHA}"
  test -z "$(git status --porcelain --untracked-files=normal)"
  bash scripts/test-live.sh --preflight-only --admission-lifecycle
  # If the separate browser or signed Dart contract lane is in scope:
  # bash scripts/test-live.sh --preflight-only
  # bash scripts/test-live.sh --preflight-only --verified-applicant-status
)
```

The preflight queries the selected **local** Docker Engine (stable 28+) and
does not start one. It verifies Java 21 on PATH for the API, Maven 3.9+
running on Java 21, and a Java 21 compiler in Maven's selected runtime.
A JRE on its own does not pass. These are version checks, not a build.
Signed-local modes require Compose 2.24.4+ and at least
2 GiB free on both temporary and checkout filesystems. It stops before
loopback port probes, fixture workspaces and service startup. It does not
establish that ports or sandboxing work, images/toolchains are authentic, or
tests pass. Do not retry through a relay or weaken runner isolation.

| Lane | Check before running the gate | Evidence needed from the actual run |
| --- | --- | --- |
| Signed V101–V103 admission lifecycle | Verified Java 21 JDK and Maven 3.9+; exact Node 24.22.3, signed fixture manifest and allowed school-local date (checked by preflight). Verify authorized PostgreSQL 17.12 and Keycloak 26.8.2 image digests and their runtime pins; tags alone are not custody. Reserve private loopback ports 15432, 8080, 8081. No Chromium needed. | Run `bash scripts/test-live.sh --admission-lifecycle` on the eligible runner. Record each signed phase, protected owner audit and teardown, not tokens or raw fixture files. This is not document storage acceptance or a complete launch proof. |
| Signed browser | Use the locked web dependencies, exact Chromium from pinned Playwright 1.65.1 and separately verified browser artifact provenance. Reserve private loopback ports 3000, 5432, 8080, 8081. Canonical and library signed configs explicitly require local sandboxed Chromium and reject alternate executable and remote browser overrides. Stop until the approved host has a non-root sandboxed launch proof; do not disable sandboxing to make a run pass. | Run the default `bash scripts/test-live.sh` only on that reviewed checkout and runner. Record real signed flows, no skips or flakes, unchanged owner audit and teardown. Config checks, browser listings and no-start preflight cannot prove that the OS sandbox or actual acceptance worked. |
| Mobile | For the separate [signed Dart applicant-status contract](../apps/mobile/qa/SIGNED_APPLICANT_STATUS.md), pre-cache exact Flutter 3.50.1 and locked dependencies; reserve private loopback ports 15432, 18080, 18081. For native release, verify runner SDK/OS, approved signing, owned HTTPS callback association and physical devices separately. | Run `bash scripts/test-live.sh --verified-applicant-status` for the host-only signed Dart result. Keep native debug packaging and signed physical Android/iOS acceptance distinct. |

## Local logical-restore rehearsal

Use an approved disposable development machine with one trusted, direct
PostgreSQL 17 tool bundle. All seven tools must have the same patch version.

1. For a no-start check, use only `bash scripts/test-recovery.sh --preflight-only`.
   It records the exact synthetic SQL inventory SHA-256 without running SQL or
   starting PostgreSQL. It does not produce a backup or verify recovery.
2. Review the exact expected tuple in `infra/postgres/recovery/preview.sql`
   and the matching scope in `infra/postgres/recovery/apply.sql`. When the
   disposable rehearsal is approved, run `bash scripts/test-recovery.sh` with
   no flags. This default preview starts private PostgreSQL, seeds fixtures,
   creates and restores a fresh synthetic backup, and simulates changes in a
   disposable current-state copy. Only the subsequent single-row export is
   read-only. No repair is applied, and no existing tenant database is used.
   Match the printed SQL inventory to
   preflight and require the
   `Verified synthetic preview: Cedar report-card history, revision 1 only.`
   phase receipt. The runner removes the private CSV on clean teardown.
3. For a separately approved repair rehearsal, use a fresh disposable run with
   `bash scripts/test-recovery.sh --apply-reviewed-synthetic SHA256` and the
   independently reviewed digest from the matching successful preview. The
   digest binds the SQL bytes; it does not authorize the operation or prove a
   preview ran. Keep the checkout read-only and review a fresh preview whenever
   an inventoried file changes.

For the preview and apply rehearsals, require exit status 0 and the final
`Recovery rehearsal completed and private workspace removed.` receipt. Phase receipts can
appear before cleanup; a failed stop leaves the workspace for isolated operator
cleanup and is not a successful rehearsal.

The runner verifies the inventory and freezes private copies of the SQL
before PostgreSQL starts. A changed digest stops the run. Migration and fixture
execution use only those copies, not files reopened from the checkout. The
digest is not a signature and does not authenticate database binaries.
The newly generated private backup must have a PostgreSQL custom archive header.
The drill hashes its bytes, makes the file read-only and compares the hash
before and after each restore in the same private workspace. This point-in-time
check covers only the synthetic archive produced by that run. Its fingerprint
does not validate a production archive, signature, or restore result.

The deliberate apply path restores one exact Cedar historical report revision
to a new disposable current database and verifies that newer Willow
attendance and Cedar link and quarantine restrictions survive. The script
rejects existing connection or database runtime state, uses only a private
Unix socket, and does not accept externally supplied backups.

Run these offline checks from the repository root:

```sh
bash scripts/test-recovery-preflight.sh
python3 -I scripts/test-recovery-snapshot.py
bash scripts/test-recovery-snapshot.sh
```

These use inert substitutes for all PostgreSQL commands. The snapshot checks
cover rejection before startup and frozen-file consumption in mocked preview
and apply; the shell snapshot also checks rejection of a wrong archive header
and changed archive bytes. The separate seven-tool PostgreSQL 17.12 preflight
checks tool versions and inventories SQL but starts no database server. None
of these offline checks creates or restores a PostgreSQL backup.

The hosted [disposable preview](https://github.com/ankitraj6767/Eduverse/actions/runs/46360235365)
and separate [reviewed apply qualification](https://github.com/ankitraj6767/Eduverse/actions/runs/46361838317)
passed on pinned PostgreSQL 17.12. They verified a genuine synthetic dump, restore
and exact single-row repair, along with current Cedar and Willow controls and
cleanup. No production archive or connection was involved. Production recovery
targets of 15 minutes (RPO) and four hours (RTO), identity recovery, and document
decryption remain unverified.

## Native debug packaging rehearsal

Use a frozen checkout on an approved Android SDK runner with Flutter 3.50.1,
Java 17 or newer, platform/build tools for SDK 36, and NDK 28.2.13676358.
Keep the package caches and disposable debug signing identity separate
from production. The Gradle wrapper pins the published checksum for the
9.5.0 complete archive. After prestaging the locked dependencies:

```sh
cd apps/mobile
flutter pub get --offline --enforce-lockfile
flutter build apk --debug --no-pub \
  --dart-define=EDU_API_ORIGIN=https://api.eduverse.invalid \
  --dart-define=EDU_OIDC_ISSUER=https://id.eduverse.invalid/realms/eduverse-synthetic
apksigner verify --verbose --print-certs build/app/outputs/flutter-apk/app-debug.apk
```

On a separate approved macOS/Xcode runner with locked dependencies, replace
the APK build with `flutter build ios --debug --simulator --no-codesign --no-pub`
with the same synthetic defines. The reserved domains deliberately
cannot contact a school service. These are packaging checks only; they do
not establish approved production identity, store signing, callback
association or supported-device behavior. Current Linux runner can parse
native sources and run Flutter tests, but lacks the required Android SDK
and Xcode.


## Optional live circulation evidence

The isolated V49 library scenario used a fresh synthetic database, five genuine
Keycloak actors, and Chromium to prove exact reviewed checkout, private student
and linked-guardian history, exact return and denial boundaries. The database
audit proved the two seeded unrelated loans unchanged and exactly one issue and
one return event after retries. The earlier V47 attempt reached service readiness
but timed out; V49 passed in 10.164 seconds. Neither run was the Docker CI
workflow or a hosted stage deployment. Do not point the fixtures or student
credential bootstrap at an existing identity realm or database.

## Latest independent transport and browser checks

The optional signed transport API scenario passed with fresh PostgreSQL and five
genuine Keycloak users on the hardened V54 archive. It proved exact route and
child boundaries, grant revocation, denied writes, and that reassignment does
not change a previously recorded stop or mark. This was a signed HTTP test,
not a mobile-device or full browser-host deployment check.

The full V52 browser attempt on the shared host applied all 52 migrations but
did not complete within its time limit. Applicant and platform scenarios timed
out, the auth scenario failed before a detailed reporter record was flushed,
and registration gave no final result. The earlier single V45 4/4 success must
not be substituted for current release verification. Repeat a single frozen
revision on an isolated runner and keep the full result before rollout.

For a local logical recovery rehearsal, an approved Docker-capable runner can
prestage the [PostgreSQL 17.12 Debian amd64 official image](https://hub.docker.com/layers/library/postgres/17.12-bookworm/images/sha256-c7a16500f728a9c09731e772f228ee7a29615585e8019772f05b620522f62d03)
at the exact digest shown below. Use an already-authorized local Docker
Engine on Linux amd64 and a frozen, minimal synthetic checkout readable by
container UID 999. Do not mount credentials, restore metadata, any school
records, or the engine socket. The empty environment prevents the image's
default `PGDATA` from entering the script, and tmpfs masks the unused data
volume. The drill itself uses only a private workspace under `/tmp`.

```sh
image='docker.io/library/postgres@sha256:c7a16500f728a9c09731e772f228ee7a29615585e8019772f05b620522f62d03'
docker run --rm --pull=never --network none --read-only --platform linux/amd64 \
  --tmpfs /tmp:rw,mode=1777 --user 999:999 \
  --tmpfs /var/lib/postgresql/data:rw,noexec,nosuid,nodev,size=1m,mode=0700 \
  --mount type=bind,src="$reviewed_synthetic_fixture_checkout",dst=/repo,readonly \
  --entrypoint /usr/bin/env "$image" -i PATH=/usr/bin:/bin \
  PG_BINDIR=/usr/lib/postgresql/17/bin /bin/bash /repo/scripts/test-recovery.sh --preflight-only
```

Match the output with the independently reviewed SQL inventory before repeating
the same command without `--preflight-only` for the preview. An explicit reviewed
digest is still required for any repair. This container command has not run
on the current cloud runner. A read-only check with the pinned native tools
is not a substitute for running this isolated container rehearsal.


## Private certificate release and local fonts

The standalone V58 signed-certificate API gate passed against five genuine
Keycloak synthetic users, fresh PostgreSQL, actual Noto rendering and in-memory
PDF text extraction. It proved three separate draft/review/release actors,
exact student and linked-child reads, stale and public-lookup denials, and
PDF denial after withdrawal or link revocation. It did not send or issue any
real certificate. This is not the full browser release workflow.

Only the explicit local Noto font pairs in the trusted registry are resolved.
Latin and Devanagari pairs are mandatory when PDF rendering is configured;
other allowlisted regional scripts are optional only when both weights are
installed. Mixed Tamil, Telugu and Bengali certificate text was visually and
textually checked on an A4 synthetic page; an unconfigured script fails closed.
Private PDF has no public identifier lookup or digital signature.

## Private staff leave permissions

The standalone V61 signed staff-leave API check passed in 711 ms against fresh
PostgreSQL 17.12 and five synthetic Keycloak actors. It proved that an
authorized school can replay an exact request without creating a duplicate,
that a reviewer cannot decide their own request, and that another authorized
reviewer can decide the exact pending revision. Default-off and cross-school
denials held, and the owner's terminal read did not expose staff identity or
medical details. Use the synthetic setup and command at the top of
[the SQL fixture](../infra/postgres/live-staff-leave.sql). This is not a
browser, physical-device, or hosted release gate.

## Private inventory role discovery

The optional signed stock register check passed in 783 ms against the V64 API
archive, fresh PostgreSQL 17.12 and five synthetic Keycloak actors. It proved
that the default-off module requires separate authorization to enable, stock
read and manage grants can be delegated independently, exact cross-school
references are denied, movement replay is actor-bound, and disabling and
re-enabling preserves history. The local command is in
[the synthetic inventory fixture](../infra/postgres/live-inventory.sql).
This is not a browser or real-school deployment gate.

## Earlier V64 canonical signed browser baseline

The V64 local native replay passed four canonical Chromium scenarios with no
failures, skips, or flakes: public application, JWT and school scope, platform
provisioning with owner claim, and the registrar workflow. The isolated stack
used real signed Keycloak tokens, Next.js and a fresh PostgreSQL 17.12 database
with all 64 migrations. The separate SQL audit found the two scoped records
unchanged and no audit rows from denied requests. The check used one browser
worker and cleaned up the disposable stack.

This superseded the earlier incomplete V52 local run at the time. It does not verify the Docker CI workflow, the hosted security and
recovery controls, a native mobile release, or every requirement in the spec.

## Private facility reservation permissions

The optional V66 facility API check passed in 707 ms on a fresh PostgreSQL
17.12 database with five genuine synthetic Keycloak actors. It proved
default-off behavior despite role grants, independent catalogue and schedule
permissions, exact cross-school resource denials, original booking offset
serialization, actor-bound replay, and precise cancellation. Schedule records
did not expose staff identities. The local setup is in
[the synthetic facilities fixture](../infra/postgres/live-facilities.sql).
It does not verify a hosted school or a mobile device.

## Private library reservation checkout

The optional V67 signed reservation race passed in 593 ms against five genuine
synthetic Keycloak actors and fresh PostgreSQL 17.12. Two eligible borrowers
competed for one copy: only the reservation holder could check it out. Exact
replay kept one loan, one fulfilment and one issue audit; the separate ordinary
checkout and return worked unchanged. A migration-owner fixture check found no
losing-attempt or duplicate audit rows. See
[the synthetic race fixture](../infra/postgres/live-library-reservations.sql)
for the local command. This is not a production or Docker CI gate.

## Private facility maintenance

The V68 signed maintenance test passed in 806 ms using five genuine synthetic
Keycloak accounts and PostgreSQL 17.12 with all 68 migrations. It verified
exact-room and school scope, reporter privacy, independent queue permissions,
minimal write receipts and idempotent replay. An existing booking was unchanged
through the maintenance lifecycle. The local command is in
[the synthetic maintenance fixture](../infra/postgres/live-facility-maintenance.sql).
No real requests, users or rooms were used.

## Private event registration last seat

The V69 signed last-seat check passed in 772 ms on fresh PostgreSQL 17.12 with
five genuine synthetic Keycloak actors and all 69 migrations. Two eligible
learners requested one seat concurrently; exactly one was accepted. The test
also verified scoped exact retry, cancellation, guardian revocation, a
manage-only staff receipt that omitted counts, and an unchanged source
calendar event. The database fixture verified the expected durable seats and
audit counts. Use [the synthetic event fixture](../infra/postgres/live-event-registration.sql)
for the local command. No real registrations or calendar events were used.

## Confidential staff surveys

The V70 signed survey confidentiality check passed in 767 ms using fresh
PostgreSQL 17.12 and five genuine synthetic Keycloak staff accounts. Separate
author, respondent and result grants applied, results were unavailable before
closure, and a sparse closed question was fully suppressed with no total or
partial counts. The database audit verified one private ballot after replay,
exact workflow events, and no audit row associated with a respondent.
See [the synthetic survey fixture](../infra/postgres/live-staff-surveys.sql)
for the local command. This verifies confidential, not anonymous, handling
only on the local synthetic stack.

## Private positive recognition release

The V71 signed recognition check passed in 673 ms on fresh PostgreSQL 17.12
with five genuine synthetic Keycloak actors and all 71 migrations. It required
three distinct authorized actors, allowed only exact scoped learner or
eligible guardian reads, and denied late-link, revoked, withdrawn, foreign
and public requests. The fixture confirmed one withdrawn honour and exactly
four authorized workflow audit events with no student target or title.
[The synthetic recognition fixture](../infra/postgres/live-recognition.sql)
documents the local command. No real student records or artifacts were used.

## Corrected V71 canonical signed browser baseline

The first V71 run caught a real web settings issue: the application rejected
valid underscore module keys. The corrected V71 archive and web snapshot
subsequently passed all four signed Chromium scenarios: applicant submission,
JWT and tenant boundaries, platform provisioning, and registrar workflows.
The registrar additionally verified that Library Reservations rendered and
Event Registration could be enabled and disabled without losing existing
attendance. All 71 migrations applied to fresh PostgreSQL 17.12, and a
separate SQL audit verified that two tenant records remained unchanged and
that denied operations wrote no associated audit events.

All test accounts, data and services were disposable. This does not verify
the Docker CI workflow, signed mobile packages on hardware, hosting or final
release readiness.

## Private school canteen menu publication

The V72 signed canteen check passed in 978 ms using fresh PostgreSQL 17.12
and five genuine synthetic Keycloak actors. It verified the separate author
and publisher, active-member-only access, exact school/category isolation,
immutable original food names and school-local serving times after category
disablement, and disappearance after withdrawal. The independent fixture
audit verified the exact stored instants and four workflow events. See
[the synthetic canteen fixture](../infra/postgres/live-canteen.sql).
It did not publish a real menu or verify allergy or dietary information.

## Signed academic continuity

The V72 native signed academic continuity test passed in 1.103 seconds against
fresh PostgreSQL 17.12 with all 72 migrations and five genuine synthetic
Keycloak actors. It starts with placement, then records and corrects attendance,
reviews two exam and report revisions, and promotes the learner once despite
exact replay. Earlier reports remain unchanged after later corrections and
promotion. Revoking the Cedar guardian link removes Cedar access but preserves
independent Willow access and its protected records. The separate database audit
verified the exact action counts, two immutable report snapshots, and one
promotion. See [the synthetic fixture](../infra/postgres/live-academic-continuity.sql).
This is a local academic lifecycle proof, not a bulk rollover, Docker runner,
native-device or production release gate.

## Teacher cover for a single timetable occurrence

The V73 signed teacher cover check passed in 856 ms on fresh PostgreSQL 17.12
with five genuine synthetic Keycloak staff accounts. A reviewed cover changed
only the selected school-local Tuesday. The following week and the complete
base timetable stayed unchanged. An overlapping assignment was rejected,
an adjacent assignment succeeded, and a durable future cover still blocked
an overlapping recurring period while intake was paused. Cover did not grant
attendance write, exam, or unrelated class access. The separate audit
verified expected cover changes and no denied academic writes.
[The synthetic fixture](../infra/postgres/live-teacher-cover.sql) gives the
local command. No real classes or communications were used.

## Read-only academic rollover preview

The corrected V74 signed rollover check passed in 653 ms on fresh PostgreSQL
17.12 and five genuine synthetic Keycloak staff accounts. It verified bounded
cohort counts, a single already-known learner check, separate permissions, no
roster, and a stale fingerprint after a separately authorized manual
promotion. Missing and malformed fields return redacted 400 responses without
opening a generic error route. The database audit verified that previews did
not write placements, marks, attendance, fees, or audit events.
[The synthetic rollover fixture](../infra/postgres/live-academic-rollover.sql)
gives the local command. No automatic or bulk promotion was used.

## School homepage publication and anonymous read

The V75 signed and anonymous homepage test passed in 945 ms with fresh
PostgreSQL 17.12 and five genuine synthetic Keycloak accounts. It verified
separate draft and publishing roles, an exact ordered public snapshot only
for the active public school slug, and denial of private, foreign, stale,
HTML, contact and URL inputs. Withdrawal removed the exact snapshot without
altering either school's independent admissions forms. The database audit
verified three immutable snapshots and six exact authorized workflow events.
[The synthetic fixture](../infra/postgres/live-school-homepage.sql) gives the
local command. No external site, domain or real school content was published.

## Ordered admissions document custody

The V76 signed synthetic custody test passed in 656 ms with genuine Keycloak
scanner and ingestion roles on PostgreSQL 17.12 after 75 migrations. A
pre-bind scan callback returned 409 without a verdict or audit; exact retry
was accepted only after the immutable binding. A separate inert 70-byte PNG
matched its exact content binding, was delivered only while clean, and was
denied after quarantine. The fixture independently verified three verdicts,
eight authorized audit events, and one bounded encrypted blob. An isolated
concurrent database test also verified final authorization and quarantine
ordering before a new download is accepted. It cannot revoke bytes already
transferred.
[The synthetic fixture](../infra/postgres/live-admission-custody.sql) documents
the local command. Real storage, antimalware, retention, consent, streaming
limits and production access remain separate gates.

## Signed reviewed attendance receipts

The V77 signed attendance receipt check passed in 726 ms on fresh PostgreSQL
17.12 using five genuine synthetic Keycloak accounts and 76 migrations.
Concurrent exact submissions in different learner order produced one
commit and one identical minimal receipt. Stale, unauthorized, closed,
and mismatched requests wrote nothing; the legacy batch remained
independent. The separate database audit verified one receipt, one audit
per reviewed mark, and no denied writes.
[The synthetic attendance fixture](../infra/postgres/live-reviewed-attendance.sql)
shows the local command. This proves online server behavior only. It does
not provide offline storage, device unlock, or automatic retry.

## Exact read-only attendance receipt check

The V78 signed check passed in 786 ms using fresh PostgreSQL 17.12, 76
migrations through V77, and five genuine synthetic Keycloak accounts. It
returned no receipt before the commit and only the original acknowledgement
for the same exact reviewed payload afterward, even after a later authorized
edit. A changed payload or actor could not retrieve it, and current roster,
module, permission and calendar protections remained in force. Database
fingerprints verified that verification added no marks, receipts or audits.
[The signed synthetic verification fixture](../infra/postgres/live-reviewed-attendance-verify.sql)
gives the local command. A matching receipt confirms the historical save,
not the current marks; no match is inconclusive and never authorizes a retry.
No offline storage or device unlock is provided.

## Earlier V78 canonical signed browser baseline

The same-source V78 diagnostic rerun passed all four signed Chromium
scenarios with genuine synthetic Keycloak actors and fresh PostgreSQL 17.12
after 76 migrations: applicant submission, JWT and tenant boundaries,
platform provisioning, and registrar workflows. Separate SQL verified
both protected tenant records and their audit counts were unchanged.
An earlier attempt stopped at an unlocated registrar visibility assertion;
only the private diagnostic reporter changed on the rerun, so the first
failure's cause remains unproven. These checks do not prove the Docker
workflow, production hosting, or physical-device security.

## School-local routine checklist integrity

The V79 signed routine checklist check passed in 732 ms using genuine
synthetic Keycloak staff accounts and fresh PostgreSQL 17.12 after 77
migrations. Concurrent starts converged on one day. Template changes
and retirement did not affect its frozen version. Exact check, undo,
and terminal close required current scope and revision; denied and
repeated operations wrote nothing. The independent audit verified two
template versions, four exact check changes and nine authorized events.
[The synthetic checklist fixture](../infra/postgres/live-operational-checklist.sql)
gives the local command. These are routine tasks, not safety certification.

## Private self-only school-local staff time

The V80 signed staff-time check passed in 878 ms with five genuine synthetic
Keycloak sessions and fresh PostgreSQL 17.12 after 78 migrations. Exact
staff/day/school scope, the inclusive 30-day lookback and the two configured
school timezones were verified. Concurrent check-in and checkout each
returned one fresh response and one replay of the same minimal receipt.
Independent SQL confirmed exactly two new punches and two matching audit
events, with both older peer rows unchanged. Pausing the module hid data and
re-enabling it exposed the same unchanged record. See
[the synthetic fixture](../infra/postgres/live-staff-time.sql). This does
not verify production identity, payroll, absence rules or location tracking.

## Private reviewed graduation record

The V81 isolated signed test passed in 1,140 ms with five genuine synthetic
Keycloak accounts and fresh PostgreSQL 17.12 after 79 migrations. A different
authorized staff member released the exact revision. Replayed stale day,
same-day alternate zone, cross-school, same-author and insufficient-grant
requests could not change a record. Each reviewed race accepted one mutation.
A prior exact outgoing promotion blocked release. A later separately
authorized promotion did not rewrite the historical placement, attendance or
released record. Owner-only SQL verified two records, three minimal
graduation audits and two manual promotions. See the
[synthetic fixture](../infra/postgres/live-graduation.sql). A dated record
does not change enrollment, and no diploma or alumni directory is created.

## Private curriculum objective snapshot integrity

The V82 signed curriculum check passed in 995 ms with five genuine synthetic
Keycloak accounts and fresh PostgreSQL 17.12 after 80 migrations. Wrong
tuples and schools, disabled modules and mismatched roles were denied.
Different authorized staff authored and published the ordered snapshot.
Concurrent revisions, publication and withdrawal each accepted one exact
change without editing a previous snapshot or substituting a newer draft.
Independent SQL verified two immutable snapshots, one revision-four pointer
with no publication, four minimal audit rows and no new learner records.
See [the synthetic fixture](../infra/postgres/live-curriculum-objectives.sql).
The configured tuple does not prove teaching allocation or progress.

## Private dated lesson draft integrity

The V83 signed lesson check passed in 1,044 ms with five genuine synthetic
Keycloak accounts and fresh PostgreSQL 17.12 after 81 migrations. The
original teacher with the current exact class assignment passed a strict
read until revoked. A school-wide academic grant did not substitute for
original assignment when strict mode was requested, and a real cover
assignment did not grant access. One exact calendar closure blocked edits
without touching the next weekly occurrence. Owner-only SQL verified three
immutable snapshots, three matching audits, an unchanged base timetable
and no attendance or learner writes. The first attempt used a mistaken
fixture expectation for an actor who was the actual original teacher in
another school; only the assertion changed. See
[the synthetic fixture](../infra/postgres/live-lesson-plans.sql).

## Private exact class agenda source isolation

The V84 signed agenda check passed in 623 ms with five genuine synthetic
Keycloak accounts and fresh PostgreSQL 17.12 (81 migrations; this slice adds no
schema change). Calendar and exam grants and module pauses were independent.
The exact class and year, 31-day request and 50-row source cap held. Same-title
and same-ID rows stayed distinct across sources, and no room or actor data
was returned. Owner-only SQL verified the two source tables were unchanged
and the only audits were four intentional module changes, not reads. The
targeted API suite also verified an exact source permission revoked while a
request waited no longer exposed rows from that source. See
[the synthetic fixture](../infra/postgres/live-class-agenda.sql).

## Exact issued-invoice internal ledger integrity

The V85 signed invoice-integrity check passed in 455 ms with five genuine
synthetic Keycloak accounts and fresh PostgreSQL 17.12 (81 migrations; no
schema change). Exact staff fee-read scope held, and a linked family member's
existing read access did not grant this staff endpoint. Amounts above signed
64-bit range were returned without rounding. Owner-only SQL verified five
invoices, seven immutable lines, 1,030 inert recorded receipts, two reversals
and three pre-existing audit rows were unchanged. The first seed attempt
stopped on an ambiguous generated-series alias; only the synthetic seed was
corrected. See the [synthetic fixture](../infra/postgres/live-invoice-integrity.sql).
This records neither external cash movement nor bank or provider settlement.

## Exact historical placement provenance

The V86 signed placement check passed in 670 ms with five genuine synthetic
Keycloak accounts and fresh PostgreSQL 17.12 after 82 migrations. A direct
later placement was not treated as promotion. One real reviewed promotion
returned its exact stored timestamp without a destination or inferred
effective date. Protected SQL verified the source placement and historical
attendance, report revision and fee records remained unchanged. Read-only
requests added no audits. See
[the synthetic fixture](../infra/postgres/live-placement-provenance.sql).

An additional PostgreSQL test inserted an immutable placement with the
application role on a fresh database at schema V83, migrated only V86, and
verified the previously stored timestamp stayed identical. The current
school date and zone are not evidence of historical enrollment or the
original local offset. See [transition gates](ENROLLMENT_TRANSITION_GATES.md)
for the remaining policy and acceptance work before a real withdrawal.

## Private staff academic terminology

The V87 signed terminology check passed in 1,941 ms with five genuine
synthetic Keycloak accounts and fresh PostgreSQL 17.12 after 83 migrations.
Read, configure and branding grants remained distinct. One writer won each
exact revision race; no-op and stale confirmations did not add audit rows.
Changing the stored school locale from English to Hindi and back used the
built-in labels while preserving the saved choices, then restored the
selected labels. Owner-only SQL confirmed one revision-two profile, eight
expected setting/branding/terminology audits, and unchanged class, student,
placement and role records. No terminology appeared in public branding. See
[the synthetic fixture](../infra/postgres/live-staff-terminology.sql).
This is a bounded private display choice, not a localization bundle.


## Earlier V87 canonical signed browser baseline

The exact canonical V87 web source and API archive passed all four existing
Chromium scenarios on fresh Keycloak and PostgreSQL 17.12 after 83 migrations.
The run completed with one browser worker, no retries and no skipped
cases: applicant approximately 4.8 s, signed token and tenant boundaries
0.14 s, platform provisioning 3.0 s, and registrar 13.5 s. Independent SQL
confirmed both protected source records stayed unchanged and denied requests
added no corresponding audit events. The private stack was shut down.
This was a native synthetic run, not evidence of hosted CI, Docker,
production identity, or a supported physical mobile device.

## Private workspace pins and destination scope

The V88 signed quick-links check passed in 986 ms with five genuine synthetic
Keycloak accounts and fresh PostgreSQL 17.12 after 84 migrations. Read and
configure were independent. Exact stale revisions and incompatible source
grants could not change settings or expose a pin. Pausing the source module
or removing the corresponding role suppressed the pin; restoration did not
rewrite the stored school order. The targeted API tests also verified no
queries to destination record tables. Owner-only SQL confirmed one
revision-two profile, 12 expected scoped setting/role audits and unchanged
source records. See the
[synthetic fixture](../infra/postgres/live-workspace-quick-links.sql).

## Exact orphaned helpdesk claim recovery

The V89 signed recovery check passed in 907 ms with five genuine synthetic
Keycloak accounts and fresh PostgreSQL 17.12 after 85 migrations. Duplicate
revision keys were rejected without a write. A restored management grant
invalidated an earlier recovery review even without a ticket revision
change. Competing confirmations returned one ticket to the open queue;
another authorized staff member claimed it separately through the existing
route. Protected SQL verified the original member ownership, notes and
control tickets remained unchanged and exactly seven intended scope/workflow
audits were present. The first fixture failed to seed due to its audit SQL
parentheses; only the fixture changed. See
[the synthetic fixture](../infra/postgres/live-helpdesk-recovery.sql).
This does not revoke separately granted queue read or send a notification.

## Own-only operational follow-ups and exact replay

The V90 signed check passed in 866 ms with five genuine synthetic Keycloak
accounts and fresh PostgreSQL 17.12 after 86 migrations. The same operation
created one owned item under concurrent requests, and competing terminal
actions changed it once. After an actual stored school timezone change,
the same reviewed operation still returned its original owned record
without changing the due date or generating audit rows. Paused access,
stale review and extra content were denied. Owner SQL confirmed five
expected owned records, 12 intended scoped audits and unchanged V79
checklists. See the [synthetic fixture](../infra/postgres/live-staff-followups.sql).
The list state is not proof of physical work and no reminders are sent.

## Private academic subject groups and frozen retirement

The V91 signed subject group check passed in 762 ms with five genuine
synthetic Keycloak accounts and fresh PostgreSQL 17.12 after 87 migrations.
Year and school scopes and the independent academic and group grants held.
Concurrent exact revisions accepted one writer, and retirement preserved the
stored order and prevented code reuse in the same school and year. Owner-only
SQL confirmed two pointers, three ordered immutable versions, eight expected
scoped audits and unchanged academic, timetable and learner rows. See
[the synthetic fixture](../infra/postgres/live-subject-groups.sql). These
groups are configured catalog groupings, not selection, assigned teaching or
delivered lessons.

## Exact already-released report-card source review

The V92 signed source review passed in 1,258 ms with five genuine synthetic
Keycloak accounts and fresh PostgreSQL 17.12 after 87 migrations. Only the
exact current release was eligible. A newer mark draft did not count, a
newer release did not replace the historical report JSON or rendered PDF,
and a withdrawn exact pinned delivery was distinguished from generic
unavailability. Attendance remained a marker only, with no row access.
Owner SQL verified unchanged source data and only four intentional module
audits. See the
[synthetic fixture](../infra/postgres/live-report-card-source-review.sql).
This does not certify whole-card freshness or modify family or PDF access.

## Private attendance evidence captured with report totals

The V93 signed attendance evidence check passed in 1,177 ms with five
genuine synthetic Keycloak accounts and fresh PostgreSQL 17.12 after 88
migrations. Two actual drafts had the same totals and different exact
underlying records. Owner SQL independently recomputed their salted
fingerprints, verified no legacy backfill, and checked previously seeded
peer and out-of-term rows and six intended existing audits. Family JSON
and normalized rendered PDF content stayed unchanged apart from the
published revision. Targeted PostgreSQL tests also verified atomic
rollback and isolation. See
[the synthetic fixture](../infra/postgres/live-report-attendance-evidence.sql).
No external API or review status changed in this capture-only step.

## Explicit attendance comparison for an exact released report

The V94 signed comparison passed in 2,931 ms with five genuine synthetic
Keycloak accounts and fresh PostgreSQL 17.12 after 88 migrations. A
deliberate comparison matched the originally captured rows, then differed
after two existing rows changed while totals stayed the same. Missing
authorization or disabled attendance gave no row results; the targeted
database suite also verified that omitted/false requests did not read
attendance or evidence. Legacy releases stayed not versioned. Family JSON
and rendered PDF remained unchanged and the comparison generated no
audit rows or writes. See
[the signed fixture](../infra/postgres/live-report-attendance-compare.sql).
These signals do not certify attendance completeness, and do not reissue
the report.

## Exact verified applicant cancellation

The V95 signed cancellation check passed in 790 ms with five genuine
synthetic Keycloak accounts and fresh PostgreSQL 17.12 after 89 migrations.
It exercised ordinary verified and deliberately unverified local identities,
exact application ownership, a closed entry form with retained status,
and independent applicant cancellation and staff decision races. Each
race accepted one action. Owner-only SQL verified six intended audits and
no unrelated changes to form, answer, custody, enrollment, placement or
fee records. See the
[synthetic fixture](../infra/postgres/live-applicant-cancellation.sql).
This stops the application workflow. It does not erase retained records,
withdraw an enrolled learner, or contact anyone.


## Current V95 canonical signed browser baseline

The exact V95 web files and API archive passed all four existing Chromium
scenarios on fresh Keycloak and PostgreSQL 17.12 with 89 validated migrations
through V95. One worker, no retries or skips: applicant about 5.1 s, signed
identity and tenant boundaries 0.16 s, school provisioning 3.2 s, and
registrar 14.9 s. Independent SQL confirmed both protected records stayed
unchanged and no corresponding audit rows appeared. The isolated services
were shut down. This local synthetic run is not hosted CI, physical-device
validation, or a production release.

## Minimal verified applicant status in Flutter

The V96 signed status check passed in 593 ms with five genuine synthetic
Keycloak accounts and fresh PostgreSQL 17.12 after 89 migrations. Exact
verified applicants without school membership received only their
application outcome and original submission time, including when entry
was closed. Unverified, wrong-account, wrong-form and inactive-school
requests did not disclose protected status. The legacy receipt remained
unchanged. Owner SQL confirmed no private domain, module, custody or
audit writes. See the
[synthetic fixture](../infra/postgres/live-verified-applicant-status.sql).
This is simulated native-client behavior plus an independent signed API
check, not proof of physical production sign-in.

## Reviewed applicant cancellation in Flutter

The mobile client rechecks the exact application and reviewed revision
before sending one cancellation request. Only an exact receipt for the
next withdrawn revision is accepted. A background lock, account change,
stale revision, or uncertain response clears the old view and does not
send a retry. The applicant can explicitly check status again. This
does not withdraw a learner, change enrollment, erase records, or
enable production mobile sign-in. The V97 snapshot passed 583 Flutter tests in one
worker, including seven new cancellation scenarios, with no fatal
analysis or formatting issues. Native tests used injected transports;
the cancellation API was verified separately with the signed V95 fixture.

## Common placement writer lock

V99 passed five new real PostgreSQL race and rollback scenarios and 12
existing promotion, graduation, rollover, and provenance regressions in
an isolated run. The separate canonical suite passed 177 tests with no
failures or skips on PostgreSQL 17.12. Both current writers waited for
the same school and learner, while a sibling and another school could
continue. Revoking existing grants during a wait denied the pending
operation without creating a placement or audit. A forced audit failure
rolled back the nested placement and released the transaction lock.
No migration was added. The lock is not an enrollment withdrawal policy.

## Signed public admission to privately issued invoice

The V101 native acceptance test followed one new synthetic public
application through an independent admissions decision, once-only
enrollment, a manually redeemed email-bound guardian invitation, class
placement, and an invoice issued from a newly published fee plan.
A second school and sibling stayed isolated, and the exact guardian
invoice response was private. The migration owner confirmed the full
lineage, the original ordered invoice lines, exactly 13 expected audit
events, and no payment, reversal, or custody writes. The checked
endpoints did not send notifications or collect money.

The signed case and a separate direct-loopback, no-proxy transport
regression passed on fresh Keycloak and PostgreSQL 17.12 with 89
migrations. See the [signed test](../apps/web/qa-admission-invoice-bridge-live/lineage.test.mjs)
and [fixture and audit](../infra/postgres/live-admission-invoice-bridge.sql).
This covers the admissions-to-issued-invoice portion of Scenario B.
It does not prove document verification, guardian checkout or settlement,
report notification delivery, or a continuous journey into later academics.

## Signed admission, attendance and promotion continuity

V102 ran the unchanged V101 bridge and its owner audit first, then used
the same case, newly enrolled learner, guardian, and issued invoice in
the same isolated database. An exactly assigned teacher recorded one
synthetic historical school-day mark. Only the linked guardian could
read it. An authorized registrar promoted the learner to the exact
successor class once; replay returned the stored result and an alternate
target was rejected. Both original and new placements were visible to
authorized staff. The original attendance and private invoice remained
readable with identical contents.

On fresh PostgreSQL 17.12, the owner audit independently verified the
13 prior actions and exactly three added actions, preserved the original
case, guardian, placements and invoice/fee lines, and found no control
record, payment or custody changes. See the [signed continuation](../apps/web/qa-admission-invoice-continuity-live/historical.test.mjs)
and [owner audit](../infra/postgres/live-admission-invoice-continuity.sql).
The fixture uses a disposable school calendar and historical-entry case;
it does not establish real effective enrollment dates. Learner homework,
examinations, reports, document verification, provider payment and
notification are not part of this continuous check.

## Verified student account and retained source-class homework

V103 reran the unchanged V101 and V102 checks and owner audits before
adding a separate sixth disposable verified learner identity to the same
case and student record. The school issued a private one-time
student-account invitation, and only its exact intended learner could
redeem it. A teacher assigned to the original class published one
assignment, and only the linked learner could save that learner's answer.
A guardian and a valid verified peer outside the class could not submit.

The exact case, original enrollment and guardian link, source
attendance, successor promotion and issued invoice stayed unchanged.
The migration owner verified exactly six new intended actions, for 22
total across the three checked phases, and no payment, custody or
outbound changes. See the [signed test](../apps/web/qa-admission-homework-continuity-live/retained-source.test.mjs)
and [owner audit](../infra/postgres/live-admission-homework-continuity.sql).
This uses the retained source placement and an open school-local due
date after promotion. It does not establish active enrollment in the
old class or prove the full chronological Scenario B, exam/report
workflow, document review or provider integrations.

## Signed exam and report release for the same admitted learner

V104 reran the unchanged V101, V102 and V103 checks and owner audits in
one disposable stack before adding a historical source term that covers
the previously recorded attendance. An assigned teacher entered the
mark and drafted the report; a separate registrar approved each, and a
third authorized identity released each. Own and exact linked-guardian
reads were private and unavailable before the respective releases.

The owner independently checked the pinned exam release, immutable
report revision and attendance fingerprint against the original
retained row. The prior 22 audit records and earlier invoice, homework,
attendance, enrollment and promotion were unchanged; only ten expected
actions were added. See the [signed test](../apps/web/qa-admission-exam-report-continuity-live/retained-source.test.mjs)
and [owner audit](../infra/postgres/live-admission-exam-report-continuity.sql).
This is retrospective synthetic continuity after the recorded promotion.
It does not prove source-class active enrollment, normal chronological
completion of Scenario B, provider checkout or document verification.
No notification was sent.

### Hosted signed historical report PDF and exact JSON

The [dedicated synthetic run](https://github.com/ankitraj6767/Eduverse/actions/runs/46232001874/job/141249647469)
on `49095f388d19c7c9c5f42796d88de831f9cd3b3b` passed V101 (2), V102
(1), V103 (1), V104 (1), and the opt-in V104 PDF v1 check (1) in the
same disposable PostgreSQL and Keycloak stack. The linked student read
the selected report through the exact cursor-and-version JSON route.
The student and the authorized linked guardian could retrieve the
current report PDF. Stale or wrong selections and unrelated identities
were rejected. The dedicated verification checked the expected PDF text
and raster output without publishing PDF artifacts. Both owner audits
remained unchanged across the reads.

The run verifies the retained historical report after promotion at this
private acceptance branch snapshot. It does not establish a release while
the source-class placement was still active, independent officer review,
a recorded payment in this same journey, external notification delivery,
or production readiness.

### Signed first report before promotion

The [active-class acceptance run](https://github.com/ankitraj6767/Eduverse/actions/runs/46234478509/job/141257366300)
passed two original admission cases and one first-release scenario on a
single disposable PostgreSQL and Keycloak stack. The assigned teacher
recorded the mark, a separate reviewer approved it, and an independent
publisher released the mark and report. The verified linked guardian
read the selected report and downloaded its private PDF. Unrelated,
wrong-scope, and unsigned reads were denied. The owner verified one
active original placement at release, no promotion, and the exact
report and expected audit history.

This first run verified release and download before promotion. The
[direct main retention run](https://github.com/ankitraj6767/Eduverse/actions/runs/46235371231/job/141260101944)
at `695091021dad87ed07ecf551454bacc22b6028fc` then repeated original admissions
(two cases) and first release (one case) on one disposable stack before
a signed registrar promotion. The original guardian could read the same
released JSON and download a PDF with identical extracted text and
rasterized appearance. The final owner audit matched the persisted
promotion to its exact receipt, the single successor placement, the
original placement and report, and the earlier audit events.

At `96de98c419a3b3a9df24e8e80c8a689b1cb227d8` the
[direct-main signed retention workflow](https://github.com/ankitraj6767/Eduverse/actions/runs/46315994791)
passed all four scenarios: report only, attendance and report, attendance
with homework and report, and attendance with homework and the original
learner’s own report. In that fourth scenario the same verified learner
could select the original private report after exactly one promotion.
The rendered PDF matched the original guardian’s earlier copy. The
independent owner verified the original sources remained unchanged and
the disposable workflow completed.

This does not qualify admissions custody or payment in the same journey.
It does not verify outbound notifications, real school data, native
release sign-in, or production readiness. No deployment occurred.

## Signed same-learner report replacement

The [signed same-stack replacement workflow](https://github.com/ankitraj6767/Eduverse/actions/runs/46411729487)
at `26c682dad198866ef09f5bbc2b9f401a7a2863e0` passed the reports-only path.
It first verified a newly admitted learner's original guardian PDF. The
first signed PDF and JSON stayed unchanged during the replacement draft
and independent approval. After the separate publisher released the new
revision, the guardian received the new PDF, while the older exact guardian
PDF was no longer available. A separate owner audit confirmed that the
immutable first release remained stored. The disposable stack was removed.

This is a one-learner report replacement qualification, not a run that
combines both revisions with later promotion, verified guardian checkout,
document officer review, notification delivery, or production sign-in.

## Exact private report availability

The optional availability API is off by default. At the first eligible
release of a newly created immutable report revision it can capture only
the exact active learner and guardians visible in one database snapshot.
A late link is not retroactively added. If more than sixteen verified
guardians are active, the report still releases but no notice is captured
for anyone. Pre-installation revisions, including drafts, do not signal.

Own and already selected linked-child reads return only year, term, and
version for at most twenty current signals. Each requires the same
current membership and exact unrevoked link, current released pointer,
same settings revision and still-deliverable report sources. Saving the
feature setting creates a new revision and hides earlier notices, even
if saved as enabled again. Unpublishing or revoking access hides the
signal. Releasing the same version cannot restore it.

The isolated suite exercised first-release races, an old-timestamp link
still uncommitted during release, the scheduler, recipient overflow,
exact scope, off/on, legacy and source withdrawal. It also reran the
existing report-card source checks and native PDF regression. No data
from the report is returned by the availability endpoint, and it
does not send notifications, alter existing family or PDF access, or
track reads.

The canonical V106 API suite passed 182 tests with no failures or skips
after 90 PostgreSQL 17.12 migrations. The independent signed test used
six verified synthetic Keycloak identities and two fresh report versions.
The owner confirmed two first-release records, five exact audience
bindings and fifteen expected workflow actions, with an unchanged
archived report and no outbound changes. See the [signed test](../apps/web/qa-report-card-availability-live/exact-linked-release.test.mjs)
and [owner audit](../infra/postgres/live-report-card-availability.sql).

At `c1452164264d8499d1a5b23313c0a4e803cc9845` the
[isolated PostgreSQL test](https://github.com/ankitraj6767/Eduverse/actions/runs/46317974825/job/141519207537)
ran six report-availability cases, with no failures or skips. Its
read-only synthetic observer could confirm an exact guardian witness only
after release committed. A wrong guardian, wrong version or revoked
link did not match, and the run verified that the disposable database
was removed. The observer is test-only: there was no external provider,
delivery attempt, permission change, or production enablement.

V107 adds a deliberate check inside an already authorized web report list.
It matches the current session and exact selected scope, validates a small
private response, and shows only a neutral point-in-time status. It
does not poll, change report access, show a badge, or include report
identifiers in the response returned to the browser. Existing detail
and PDF views do not depend on this check. The canonical web snapshot
passed 312 units, TypeScript, an optimized build and six Chromium
cases, including the two availability checks and the existing family
and PDF paths.

V108 adds the same deliberate check to the existing Flutter report list
for the verified learner or already selected linked child. The check
shows only a neutral result and is cleared when leaving the check,
changing scope, signing out or locking the app. Existing report details
and sign-in gates do not depend on it. The canonical Flutter snapshot
passed 592 tests, the fatal analyzer check and formatting. This is not
a production sign-in, native-device privacy or deployment verification.

## Rechecking transport route authority

V109 keeps the initially authorized manager, reader, or assigned-route
branch throughout a detail request. It checks that same authority after
the row lock and before returning, rather than switching to a broader
or narrower grant if the staff role changes while waiting. Three
PostgreSQL races verified revocation, deactivation, and loss of the
original permission. The canonical suite passed 186 tests on PostgreSQL
17.12 with 90 migrations. This does not add a mobile supervisor tool,
campus scope or a new API.

## Explicit assigned-only route reads

V111 adds the opt-in single `assignedOnly=true` to the existing route
capability, list and detail endpoints. It uses only current assigned
authority and exact active published grants, regardless of wider role
permissions. The unflagged and explicit-false requests keep the
original behavior. Repeated or malformed flags are rejected. The
canonical suite passed all 190 PostgreSQL and PDF tests, including a
real wait where assigned authority was revoked while broader access
remained. This is read-only and does not add campus or medical scope.

## Assigned transport supervisor workspace in Flutter

The read-only staff view uses the explicit assigned-only mode for
capabilities, pagination, and a selected published route. It keeps that
scope across account, school and lock changes and never falls back to a
broader or member view. Only route labels and the ordered school-local
stop schedule are displayed. The exact canonical mobile snapshot passed
598 tests, plus fatal analysis and formatting. This is not physical
device or production sign-in evidence and does not implement campus
boundaries, live tracking, staffing or medical access.

## Signed custom transport role delegation

In a disposable PostgreSQL and Keycloak stack, an authorized registrar
created a custom role through the API and assigned one published route.
Role assignment and route delegation were independently required.
An authenticated supervisor could not open other routes or the known
student, invoice, and exam mark examined by an authorized control.
The owner audit confirmed exactly six expected actions and preserved
unrelated data. This proves the exact role and route lane, not campus
or medical isolation, live operations and device behavior, or a
production release. See the
[signed test](../apps/web/qa-custom-transport-supervisor-live/role-and-route.test.mjs).

## Private campus catalogue foundation

V112 adds a school-local, default-off directory with independent read
and write permissions. Codes remain reserved after terminal retirement.
Exact revisions protect label changes and retirement; unchanged writes
do not add an audit event. It does not create campus memberships or
change access to any transport, academic, or other record. The native
PostgreSQL suite passed all 195 API and PDF tests after 91 migrations.

## Signed private campus catalogue acceptance

The [dedicated scenario](../apps/web/qa-campus-directory-live/exact-catalogue.test.mjs)
passed (1/1) using five verified synthetic Keycloak accounts and a fresh
native PostgreSQL 17.12 database with 91 migrations. It verified default-off
access, independent read and manage grants, exact tenant scope, one winner
for concurrent creation of the same code, revision-checked label changes
and terminal retirement. The [SQL audit](../infra/postgres/live-campus-directory.sql)
matched all nine expected events and found no changes to unrelated records.
This does not verify Docker Compose, production deployment, or campus
access and assignments.

## Private campus directory web workspace

Authorized readers can browse exact school entries; managers without read
access can create an entry without loading the catalogue. Exact rename
and terminal retirement require both grants and a fresh, session-bound
review of the entry and revision. The verified web build passed 316 unit
tests, type checking, an optimized build, and five Chromium checks
(three directory scenarios and two existing workspace regressions).
This does not verify production deployment, campus access or assignments.

## Private campus catalogue in Flutter

The read-only school workspace checks current campus read permission and
module availability before and after loading a page or an exact record.
An exact refresh retains its latest verified revision and does not
accept a regression. Account or workspace changes and app lock clear
the private view. The isolated mobile suite passed 606 tests. This
does not establish production sign-in, physical-device behavior, campus
access, or campus assignments.

## Exact assigned campus catalogue grants

V114 requires both default-off modules to be enabled. It permits
only exact known catalogue grants and an exact assigned read, with
separate permissions and no broad-read fallback. Issuance checks
manager and target in one database snapshot and rejects old reviewed
intent when target membership activity changes, including if the
previous issue never committed. Revocation is terminal. This does
not add a UI, campus context switching, or access to other records.
The native PostgreSQL 17.12 suite passed 202 API and PDF tests after
92 migrations. [Signed V114 acceptance (e8194bf)](TESTING.md#exact-campus-grants-two-phase-signed-acceptance)
passed both phases with five verified synthetic Keycloak actors on fresh
native PostgreSQL 17.12. The final owner audit matched the expected grant,
revocation and membership-epoch invariants without unrelated changes. This
is not hosted release evidence.
