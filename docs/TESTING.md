# Testing

The API integration suite requires a disposable PostgreSQL database and two accounts: a migration owner and the non-owner `edu_app` role. Supply the environment variables in the README, set `EDU_RUN_PG_TESTS=true`, then run `mvn -B -f apps/api/pom.xml verify`. The tests exercise HTTP routing, real Flyway migrations, permissions, duplicates, cross-school denials and RLS. The authenticated test principal is injected with Spring Security MockMvc; a real OIDC login flow is a separate acceptance test.

The **Live acceptance** GitHub Actions job runs real browser sign-in and API calls against a disposable, loopback-only stack with fresh synthetic credentials on every run. On Linux, install Java 21, Maven, Node 24, Python 3, OpenSSL, curl, GNU coreutils and Docker with Compose v2, then run from the repository root:

```sh
(cd apps/web && npm ci && npx playwright install --with-deps chromium)
bash scripts/test-live.sh
```

All modes of `scripts/test-live.sh` require stable Docker Engine
**28.0.0 or later** on an approved local Unix socket. The runner checks the
selected server before provisioning because earlier Engine versions did not
reliably restrict published loopback ports to the host. To check just this
preflight with a fake Docker CLI, run
`bash scripts/test-live-docker-preflight.sh`. This mock-only test does not
contact Docker or start services.

Leave ports 3000, 5432, 8080 and 8081 free and set aside any local `apps/web/.env*` runtime configuration (the example file can stay). The runner builds the API, generates fresh credentials, migrates and seeds synthetic data, then shuts down only its uniquely named Compose project. It prints pass/fail counts without uploading credentials, service logs, screenshots or traces. It does not use a live deployment or need any repository secrets. The runner also installs a short-lived synthetic RS256 key only in its disposable Keycloak realm. The API must accept same-key controls while rejecting an invalid signature, a wrong issuer, a wrong audience, and an expired bearer. Two synthetic registrars then check tenant and record isolation; a separate query as the migration owner verifies no protected revision or audit row changed. The JWT matrix is skipped by the manual browser-only setup below.

**Optional library gate:** Run `bash scripts/test-live.sh --library` after the same setup. This runs only the synthetic library journey on a fresh loopback stack: a staff member reviews and issues a physical copy, the student and linked guardian see only their authorized history, and a reviewed return updates both views. The runner then checks PostgreSQL directly for exactly one authorized issue/return pair and no changes to protected loans. With no option, the four standard scenarios and their isolation audit still run; official CI does not opt into the library gate.

### Optional signed admissions lifecycle (V101–V103)

Run from a clean Linux checkout as a non-root user with Java 21, Maven 3.9+,
the exact Node.js **24.22.3** binary used by the hardened signed checks,
Python 3 with `Asia/Kolkata` zone data, OpenSSL, curl, GNU coreutils and
a local Docker Unix socket (Engine **28.0.0+**, Compose **2.24.4+**).
The runner uses the repository's PostgreSQL 17.12 and Keycloak 26.8.2
images. Prepare the toolchain/build dependencies normally; no npm packages,
browser, Flutter SDK or real account is needed. Leave ports **15432, 8080
and 8081** free and at least 2 GiB free in the checkout and temporary
filesystems, plus Docker image/cache space.

```sh
bash scripts/test-live.sh --admission-lifecycle
```

This mode verifies frozen fixture hashes before provisioning. Keep the
checkout unchanged for the entire run. It refuses to start outside the
exact **2026-11-20 through 2027-09-25** school-local window. Do not reset the
clock or edit the frozen dates to get a pass. It runs V101 (admission through
private invoice issuance), V102 (attendance and promotion without losing
the invoice), then V103 (private retained-source homework), in that order
against one fresh disposable database and realm. Each stage must pass all
its signed cases (2, 1, 1) and its migration-owner audit before the next
stage starts. Earlier stages cannot be resumed, replayed or assembled from
different databases. Run a fresh disposable chain after any failure.

The five original verified signers and the new V103 learner are synthetic.
Short-lived bearer files and private logs remain owner-only, and the Node
processes get only the required fixture paths. Only counts and audit states
are reported. No document provider, payment movement, email, or deployment
takes place. This mode excludes V104 and does not change standard browser,
library or signed Flutter behavior. The three native stages have independent
passing evidence, but the checkout Compose launcher has **not** been
run end to end in this workspace.

For manual live browser acceptance, use only disposable Keycloak and PostgreSQL fixtures. Run `infra/postgres/demo-school.sql` with the synthetic Keycloak subject against the migrated database. For academic acceptance, apply `infra/postgres/demo-academic-access.sql` afterward, passing the same disposable Keycloak subject through the `registrar_subject` psql variable for both seed files. Point the web app at the live API and Keycloak using its documented environment variables, start it on localhost:3000, and run `EDUVERSE_SMOKE_ACADEMICS=1 npm run test:live` in `apps/web` with the synthetic registrar's password in `EDUVERSE_SMOKE_PASSWORD`. This checks actual OIDC, cross-school denial, student registration and name editing, creation of an academic year and class, persisted placement, attendance, and school-level disable/enable without losing marks. It also checks that the assigned staff member can record a group activity with JavaScript disabled, read it back for that date, and cannot view the unassigned sibling class’s log. The same synthetic fixture adds a private admissions pipeline and grants the registrar the minimum test capabilities to open, move, approve and enroll a synthetic admission case into the student directory. To exercise the optional invitation path, also pre-create a verified Keycloak user named `synthetic-new-member` with `new-member@example.test` and no school membership, and pass their synthetic password in `EDUVERSE_SMOKE_INVITE_PASSWORD`. The test verifies an administrator can issue an invitation, the intended account can redeem it without inheriting roles, another tenant stays inaccessible, and a used invitation cannot be replayed or revoked. Never use production credentials or data here.

The optional platform live test uses disposable users `synthetic-platform-operator` and `synthetic-school-owner`. Assign the operator the local realm role `eduverse-platform-admin` and explicitly allowlist that exact synthetic identity on the API. Configure the test owner with verified `school-owner@example.test`, set `EDUVERSE_SMOKE_OPERATOR_PASSWORD` and `EDUVERSE_SMOKE_OWNER_PASSWORD` only in the test environment, and run the same live suite. The test verifies private creation, no operator membership, prior code invalidation, school owner access, and rotation refusal after claim.

The synthetic fixture also publishes one application form. A live browser test signs in with `synthetic-new-member`, submits one verified application, checks its private receipt after reload, and confirms that an applicant has no school workspace membership merely by applying.

## Exact campus grants: two-phase signed acceptance

The [signed test](../apps/web/qa-campus-access-live/review-epoch.test.mjs)
passed once before and once after the [owner-only synthetic membership
rotation](../infra/postgres/live-campus-access-epoch.sql), with five
verified synthetic Keycloak accounts and native PostgreSQL 17.12
after 92 migrations. The tested API archive SHA-256 was
`3e501578527c240ddeb53d5807d438afa2e1a13567cdd0d1ffb32ef9614078ea`.

The final SQL audit matched seven expected events: four module changes,
two grants and one revocation. The committed old grant stayed inert,
the never-submitted old review did not create a grant, the fresh grant
ended revoked, and unrelated records stayed unchanged. This disposable
native run does not verify Docker Compose, physical devices or production
deployment.

## Scenario F: signed internal recorded-payment continuity

The [signed test](../apps/web/qa-recorded-payment-continuity-live/exact-issued-ledger.test.mjs)
passed 1/1 without skips. It used five verified synthetic Keycloak
accounts (issuer, recorder, reverser, family and peer) on fresh native
PostgreSQL 17.12 after 92 migrations. API archive SHA-256:
`3e501578527c240ddeb53d5807d438afa2e1a13567cdd0d1ffb32ef9614078ea`.

The case proves real invoice issuance, authorized replay and conflict,
one accepted entry from two concurrent attempts against the same
balance, append-only reversal, and exact linked-family, peer and foreign
scope. The [owner SQL audit](../infra/postgres/live-recorded-payment-continuity.sql)
returned `verified` for all seven expected events and unchanged controls.

This is internal recording evidence only. It does not verify full
Scenario F, any gateway or callback, movement of money, settlement,
accounting, refunds, reconciliation, or production behavior.

## Exact placement transition context: signed acceptance

The [signed test](../apps/web/qa-placement-transition-context-live/historical-transition.test.mjs)
passed 1/1 without skips with five verified synthetic Keycloak accounts
on native PostgreSQL 17.12 after 93 migrations. API archive SHA-256:
`a632b0d2a3a5fac50b1446d65d5e648d8f7bf2202c50a2d4c1d146af26e2af1f`.

The same learner's exact historical placement was checked before and
after an actual promotion, alongside separate direct-placement evidence.
Own and linked historical attendance and the family's issued invoice were
unchanged. The [SQL audit](../infra/postgres/live-placement-transition-context.sql)
returned `unchanged`: only the expected module opt-in, target placement
and promotion audit occurred; the context reads did not write. This proves
configured facts only, not enrollment or withdrawal eligibility,
production deployment, or new access to historical records.

## Offline attendance: headless Flutter prerequisite

The isolated attendance draft state model passed 17 focused Flutter tests,
exact formatting and fatal analysis. It creates one typed send intent only
after explicit review, fresh adapter proof and a modeled journal
acknowledgment. An uncertain attempt never resends; a new foreground
session can model only exact verification and bounded local retirement.
A historical receipt does not establish current attendance.

This slice is not wired to a screen, live storage, trusted device/session
proof, networking or the backend. The tests do not establish real reboot
recovery, production sign-in, the full Flutter suite for this change, or
complete Scenario E.

## Private academic programs drafts (V116)

The final backend passed five targeted tests without skips on native
PostgreSQL 17.12 after 94 migrations. The tested API archive SHA-256 was
`f8e3648de9d7044c341ef97945a6e9a2aa36cc44816ea8c295cbdf3ecb71c672`.

Drafts require an opted-in website and a dedicated permission that the
migration does not grant automatically. The API stores bounded, ordered
plain-text blocks and rejects recognized URL patterns; this is not
universal URL or identity detection. Any future renderer must escape
text and must not turn it into links. The targeted tests preserved the
V75 homepage, existing brand and admission forms. No editor, publication
URL, public website/menu change, or deployment is included. Full backend
regression and separate signed acceptance are pending for this change.
