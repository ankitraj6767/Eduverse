# Next milestones

The [product requirements](PRODUCT_REQUIREMENTS.md) define the full scope. The
[implementation tracker](IMPLEMENTATION_TRACKER.md) lists verified slices, and
the [release gates](RELEASE_GATES.md) specify what must pass before real use.

These tracks can advance independently with synthetic records:

| Track | Next evidence | Stop line |
| --- | --- | --- |
| Student lifecycle | Keep the verified V129 single-learner caller confirmation and V127/V130 inactive or separately gated slices. Complete the prospective/historical/closeout matrix and independently reviewed withdrawal across exact school and placement scope, followed by signed role and client acceptance. | A dated record is not withdrawal, enrollment closure, alumni conversion or a public credential. Exact caller confirmation is not independently approved bulk rollover. No withdrawal flag, runtime ACL or grant backfill before every relevant guard is proven. |
| Admissions custody | Keep exact digest, scan ordering and quarantine tests green; prove object-version binding and retention on the chosen synthetic provider. | Do not publish documents, persist real applicant information or represent synthetic PostgreSQL bytes as a storage/scanning integration. |
| Financial integrity | Verify internal recorded-payment integrity on one issued invoice before proving external settlement reconciliation, failed payments and refunds with a dedicated sandbox gateway. | No live credentials, payment collection, email or SMS during development. |
| Mobile | Run signed Android and iOS builds and physical-device background, privacy and verified callback checks before making release sign-in available. Continue online screens and role-scope tests separately in the cloud. | Online attendance receipts are not offline sync. No offline learner records before local key, unlock, purge and backup exclusions are verified on hardware. |
| Release assurance | Run the pinned Compose workflow on the target CI runner, build and scan OCI images, and execute logical backup/restore, access, accessibility and load rehearsals. | No real tenant, live domain, production deployment or production sign-in until the release gates pass. |

For each completed slice, record the exact commit, runner, test counts and
remaining limits. Verify a denied mutation with stored records and its audit
trail where possible; a status code alone is not enough.

## Lifecycle critical path and January handoff

This is a source/evidence queue, not permission to deploy or a declaration of
completed features. At source `1f036e091bd3993a00eec386545c5714a8275af7`, the
default-off grouped guard covers new placement/promotion, direct/reviewed
attendance marks, homework submissions, learning completion/quizzes,
one own-exam schedule read, fee draft/issue, library loan/reservation,
transport assignment and hostel new allocation. The exact draft,
revision, independent review and approval route is separately disabled.
The current exact recovery and client candidates still need their own
hosted gates, and the existing [transition policy](ENROLLMENT_TRANSITION_GATES.md)
remains authoritative.

| Priority | Evidence needed before activation |
| --- | --- |
| 1. Participation and visibility | Inventory every prospective roster, attendance mark, exam session/mark, homework, course, calendar/notice/dashboard and derived guardian or learner feed. `ExamWithdrawalObservation` is a helper, not a complete exam-mark/report policy; `OwnCourseExamSchedules` covers only its own scope. Family and staff historical exact attendance/fee/receipt/released report/PDF reads must remain separately authorized, including valid pre-cutoff corrections, not disappear through one blanket filter. Prove school-wide future placements, exact class/year cutoff, siblings and peer schools. |
| 2. Credentials and transition concurrency | Protect new current-participation assertions in `SchoolCertificates`, `SchoolGraduationRecords` and `SchoolStudentRecognition` while preserving existing released records. Prove withdrawal versus promotion, placement and graduation lock order; do not infer alumni or allow automatic re-entry/retroactive correction. Exact ambiguous outgoing promotion remains a HOLD, not a fabricated eligibility decision. Complete Scenario I policy/exception handling and independent approval separately from V129 caller confirmation. |
| 3. Operational safety and closeout | New participation-dependent event and conference bookings (`SchoolEventRegistration`, `SchoolConferences`), trip start/new rider sets (`SchoolTransport`), and unresolved guardian-facing prospective views still need scoped proof. Preserve existing financial obligations, returns, releases and cancellations; frozen trip history, physical hostel occupancy, safe transfer and rollcalls remain tied to actual allocations. No automatic transport pickup/custody decision, capacity release, account or guardian revocation, payment change, or notification. |
| 4. Authority and concurrency | Keep `eduverse.withdrawal.lifecycle-enabled`, `eduverse.withdrawal.lifecycle-routes-enabled`, all individual domain guards and `eduverse.withdrawal.cross-domain-gates-approved` false until all relevant paths pass together. V127 app ACL is currently absent. A separately reviewed default-off permission/module and append-only SELECT/INSERT ACL is required; never grant UPDATE (including column), DELETE, TRUNCATE, blanket backfill or self-escalation. Existing schools without a legitimate holder need scoped operator/owner-approved onboarding; no production grant in testing. In a disposable PostgreSQL database only, prove actual concurrent approval and prospective writer waits, one terminal event/audit, exact same-reviewer replay, stale/day/DST/revocation rollback, and independent tenant/sibling history. |
| 5. Clients and providers | Verify exact recovery GET routes, author/reviewer Web and Flutter candidates, missed-response recovery with no resubmission, reauthorization, scope switching and stale/foreign denial. Actual signed two-school integrated browser and supported physical device privacy/release callbacks remain separate. Product requirements §21 still requires approved custody/family verification, consent, retention/deletion/legal hold and sensitive media/medical access policy. Use synthetic identities and sandbox provider flows only; no real records or live payments. |

**Deployment sequence, after development target:** Freeze a reviewed full
commit and verify the exact hosted candidate/acceptance evidence first.
Rehearse backup/restore and owner/application role isolation on a disposable
target. Apply Flyway migrations in the verified order V127, V128, V129,
V130; never insert an earlier migration after a later one is deployed.
Before V130 migration or code rollout, stop all earlier class-staff writer
binaries and direct/out-of-band writers; verify quiescence. Roll out all
participating replacement binaries before resuming ordinary writes. After
transition ledger use, never downgrade to a writer that bypasses the ledger
or drop/reset the ledger; recovery requires a tested forward fix or approved
restore preserving recorded evidence. Keep the separate `eduverse.class-staff.reviewed-enabled`
route flag false until exact deployment verification. Any later withdrawal
migration/grant/ACL follows V130 verification and a separately approved
full matrix; do not expose the route or flip the cross-domain assertion as
a substitute for passing tests.

Use January 1–5 for the owner’s planned deployment, verification and fixes
only if all applicable release gates and target costs/credentials are
confirmed. Verify protected OCI source/image provenance, real OIDC/TLS,
signed mobile packages and callbacks, physical-device privacy, sandbox
transactions, observability and rollback before any production claim.
If a prerequisite is missing, keep the relevant feature or production launch
blocked and report the concrete missing evidence; do not lower the bar to
meet a calendar date.
