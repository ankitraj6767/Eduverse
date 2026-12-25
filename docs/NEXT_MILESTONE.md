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
By main `2879b3aeaae5ab6f9fbfc1e83780f0bc28b24a41`, exact same-author current-intent and
same-reviewer immutable receipt GETs, exact-scope reviewer availability and
reviewed own conference reschedule API source also passed hosted synthetic
API validation (595 tests, 108 migrations, zero failures/errors/skips), with
withdrawal flags still false. The reviewed withdrawal clients and additional
prospective guards require separate exact hosted gates. A separate genuine
signed Programs publication browser case passed with protected owner checks
and cleanup; it is not the signed lifecycle journey. The existing [transition policy](ENROLLMENT_TRANSITION_GATES.md)
remains authoritative.

| Priority | Evidence needed before activation |
| --- | --- |
| 1. Participation and visibility | Inventory every prospective roster, attendance mark, exam session/mark, homework, course, calendar/notice/dashboard and derived guardian or learner feed. `ExamWithdrawalObservation` is a helper, not a complete exam-mark/report policy; `OwnCourseExamSchedules` covers only its own scope. Family and staff historical exact attendance/fee/receipt/released report/PDF reads must remain separately authorized, including valid pre-cutoff corrections, not disappear through one blanket filter. Prove school-wide future placements, exact class/year cutoff, siblings and peer schools. |
| 2. Credentials and transition concurrency | Protect new current-participation assertions in `SchoolCertificates`, `SchoolGraduationRecords` and `SchoolStudentRecognition` while preserving existing released records. Prove withdrawal versus promotion, placement and graduation lock order; do not infer alumni or allow automatic re-entry/retroactive correction. Exact ambiguous outgoing promotion remains a HOLD, not a fabricated eligibility decision. Complete Scenario I policy/exception handling and independent approval separately from V129 caller confirmation. |
| 3. Operational safety and closeout | New participation-dependent event and conference bookings (`SchoolEventRegistration`, `SchoolConferences`), trip start/new rider sets (`SchoolTransport`), and unresolved guardian-facing prospective views still need scoped proof. Preserve existing financial obligations, returns, releases and cancellations; frozen trip history, physical hostel occupancy, safe transfer and rollcalls remain tied to actual allocations. No automatic transport pickup/custody decision, capacity release, account or guardian revocation, payment change, or notification. |
| 4. Authority and concurrency | Keep `eduverse.withdrawal.lifecycle-enabled`, `eduverse.withdrawal.lifecycle-routes-enabled`, all individual domain guards and `eduverse.withdrawal.cross-domain-gates-approved` false until all relevant paths pass together. V127 app ACL is currently absent. A separately reviewed default-off permission/module and append-only SELECT/INSERT ACL is required; never grant UPDATE (including column), DELETE, TRUNCATE, blanket backfill or self-escalation. Existing schools without a legitimate holder need scoped operator/owner-approved onboarding; no production grant in testing. In a disposable PostgreSQL database only, prove actual concurrent approval and prospective writer waits, one terminal event/audit, exact same-reviewer replay, stale/day/DST/revocation rollback, and independent tenant/sibling history. |
| 5. Clients and providers | Consume the now-verified exact recovery GET routes from separately qualified author/reviewer Web and Flutter candidates. Prove missed-response recovery with no resubmission, reauthorization, scope switching and stale/foreign denial. Actual signed two-school integrated browser and supported physical device privacy/release callbacks remain separate. Product requirements §21 still requires approved custody/family verification, consent, retention/deletion/legal hold and sensitive media/medical access policy. Use synthetic identities and sandbox provider flows only; no real records or live payments. |

### Physical-duty activation hold (transport and hostel)

**This is a release risk, not an implemented custody policy.** V49 transport
assignments bind a learner to an exact route/stop, not an academic placement
or a verified handoff. V52 trips identify a service day and pickup/drop-off
direction independently; the `TransportTrips.transition(STARTED)` snapshot
freezes current matching assignments using any placement covering the service
day. It cannot establish whether a learner has an existing physical ride or
return duty, and a drop-off has no proven paired pickup/custody link. Existing
new-assignment guards do not prove this boundary. Never silently omit an
excluded rider, cancel an entire route, revoke the assignment, or refuse a
necessary return/handoff solely from academic withdrawal. Plan a separately
authorized exact route/date/direction review of conflicting existing
assignments, with explicit operator disposition under an approved school
custody/consent and transport duty policy. Keep frozen riders, marking and
closeout intact; no broader pre-start roster or guardian visibility. Test
overlapping/absent placements, cutoff between planning/start and pickup/drop-off,
already boarded riders, concurrent reassignment/role loss, and unaffected
other routes and tenants. A review must not itself certify physical custody.

V54 hostel occupancy records an actual active bed allocation, not enrollment
or verified physical presence. V63 room rollcall and marks follow that
allocation independently. New allocation guards do not authorize any
automatic release or transfer. `HostelAllocations.transfer` currently also
requires a current configured placement day, and member allocation visibility
uses a current-placement check. At year expiry an existing occupied bed can
therefore remain a real duty while ordinary transfer or member visibility
becomes unavailable. Do not modify those authorities or imply a right to see
a resident's location. Before withdrawal activation, the school/customer must
approve a separately authorized safe transfer/closeout protocol for the
exact physically occupied allocation and exact destination, current staff
authority and capacity, plus consent/custody and guardian disclosure rules.
Test expired/absent/ambiguous placement, exact transfer/rollcall/release and
history, role/link revocation, concurrent occupancy and peer/sibling isolation.
Existing physical actions and distinct family/privacy permissions remain
unchanged until such a protocol is reviewed and proven.

The temporary synthetic tests in `WithdrawalTransportAssignmentGuardTest`
and `WithdrawalHostelAllocationGuardTest` prove narrower current-placement
assignment/allocation guards and preservation of existing frozen/history
and closeout paths. They do not prove a safe trip-start or year-expiry duty
policy. Keep the withdrawal activation gate closed, not the existing physical
safety operations.

**Deployment sequence, after development target:** Freeze a reviewed full
commit and verify the exact hosted candidate/acceptance evidence first.
Rehearse backup/restore and owner/application role isolation on a disposable
target. Apply Flyway migrations in the verified order V127, V128, V129,
V130, V131; never insert an earlier migration after a later one is deployed.
V131 is inert forced-RLS storage; leave its runtime permissions, ACL and activation gates closed.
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

## Latest qualified checkpoint before handoff

Published product source [`944e07c8`](https://github.com/ankitraj6767/Eduverse/commit/944e07c8b3c89b7c470f3225f36708bafda6aa86) has an ordinary integrated 788-test API result and the canonical synthetic Live browser suite repeated 4/4 after an explicit registrar review-interaction test correction. The separate exact selected API/Web/Flutter qualification counts and native/client limits are recorded in the [implementation tracker](IMPLEMENTATION_TRACKER.md#current-hosted-evidence-checkpoint-2026-12-23-ist). Subsequent actual Flutter source [`5740a6b8`](https://github.com/ankitraj6767/Eduverse/commit/5740a6b871cd86a9e225a1989a5591e37ddf3467) passed 2,399 selected host tests, including exact own teacher dated periods, original-only lesson workflow and learner Today. Further staged candidates (including V15 dedicated signed verification, Web Today and recorded fee/stage summary clients) are not included in this product checkpoint until their exact hosted selection and publication are verified. All A–J remain incomplete.

- Continue the native/client scoped lifecycle matrix, including prospective withdrawal guards and historical/closeout reproof; do not activate them or infer cohort or alumni conversion. V15 scope-marker enrollment, recorded receipt/stage summaries, explicit learner Today and teacher dated periods, selected-known rollover preview, and exact group history are narrow independently qualified functionality, not broader new policy.
- Release assurance has partial, disposable evidence: V131 current-source logical backup/restore **preview** (109 migrations and seven synthetic fixture inputs), frozen-source API/Web packaged liveness and bounded local-only Web smoke. Preview does not apply repair or qualify production restore; packaged signed-out health and 48/48 local GET observations are not representative authenticated load or SLO/capacity, current vulnerability scan, signed mobile/device release, target OIDC/TLS or deployment proof. Re-freeze the actual target product tree and verify input pins, current trusted scanner/database freshness, target backup/restore and rollback, and approved representative load and accessibility on the intended target before production.
- Keep all previously recorded physical-duty, custody/consent/retention, external-provider, notification and device-key/backup policy holds. No new live account, money, real applicant data, custody, domain or production exposure to turn a test result into a launch claim. These are separate deployment dependencies, not reasons to weaken current verified controls.

## Later readiness priorities at inspected actual `d20be208`

See [later exact evidence](IMPLEMENTATION_TRACKER.md#later-actual-source-checkpoint-2026-12-23-ist). Canonical synthetic Live recovered to 4/4 and repeated, but do not treat newer selected manifests, prior failed gates or unmerged source as product qualification. The native invoice pair **read-only** recovery is now published; the separate writer and mobile issuance, private homework list/point/publication client, selected cohort and manager timetable client lanes still require their actual native/client gates and exact publication. Keep the staff intake, draft-generation and other high-risk review/recovery actions bounded by existing policy; no automatic resend, new entitlement, live applicant or monetary transaction.

Before the December 31 development target, prioritize:

1. Finish the currently selected native and client gates and correct genuine regressions without lowering assertions, preserving exact approved-behavior boundaries. Re-run ordinary integrated native, Web/browser, Flutter, and canonical signed tests on the final frozen source and verify any failures explicitly. Use one repeatable authorized staff/learner/guardian synthetic journey for existing policy where feasible, including unchanged peer records and exact receipts; do not substitute a synthetic counter or new policy for a missing journey.
2. Complete safely isolated existing-policy client parity and readback paths (exact private homework, invoice issue/draft recovery only after writer authority and exact native recovery, selected known cohort preview and timetable scopes). Do not add cohort execution, physical duty conversion, automatic approval or inferred dates. Resolve remaining repeatable UI/accessibility and current-authority edge cases with real hosted tests.
3. Prepare the January 1–5 owner-side deployment handoff: exact frozen commit, migration/old-writer quiescence, documented configuration flags and permissions, target backup/restore and rollback, current vulnerability scan with trusted inputs, representative authorized load, signed release-device privacy/callback and acceptance checklist. A disposable OCI health check and 48 anonymous GETs are not load/SLO or production qualification.

The highest-risk still-open master requirements are provider-backed financial settlement/refund and document scanning/retention/notification delivery (B/F/H), durable encrypted offline attendance and signed installed-device revalidation (A/D/E/J), end-to-end custody/physical transport/hostel/guardian disclosure and checked withdrawal cutover (B/C/H/I), independent cohort governance and approved existing-school permission provisioning (I), and actual target public domain/OIDC/TLS, release infrastructure and compatibility (G/J/H). These require separately approved policy, real sandbox/provider credentials, physical devices or target environment evidence; do not invent or activate them to satisfy the date. Keep withdrawal, V130 reviewed route and V131 runtime/ACL holds closed until their established separate gates pass. No new real records or provider actions in this synthetic qualification.

Subsequent inspected actual `9886201a` has the native reviewed timetable creation and invoice writer authority source and the manager-timetable/selected-cohort Flutter read-only source qualified (806 API / 2,461 Flutter exact separate suites; see tracker). Those narrow candidates no longer block their own source publication. Continue current client creation/issue/draft and homework gates without claiming installed-device or production readiness; the target readiness priorities and policy/provider holds above are unchanged.

Actual inspected source `3c1d8b3a` additionally qualified the read-only manual timetable placement/conflict preview Web path (2,821 unit / 410 ordinary Chromium). This is not creation or a reservation; no automatic write, teacher discovery, real timetable, installed-device or production claim follows. Reviewed creation is already qualified native source at `deff0630`; separate Web and Flutter reviewed-create parity remains unqualified.

As of actual source `dbb5cc7d` (December 23, 19:13 IST), reviewed staff draft invoice pair and invoice issue Flutter host parity is qualified, native private homework and exam read/write current-authority source is qualified, and assigned report publish-only Web observation is qualified. [Exact source/test tracker](IMPLEMENTATION_TRACKER.md#subsequent-inspected-source-december-23-2026-ist-1913). Do not wait on these same narrow source slices or confuse them with full feature/production acceptance. Continue private homework and reviewed timetable creation client qualification, current private learning read/write and guarded client parity, and the previously documented policy, provisioning, device, provider, operational and cross-domain readiness gates. No real financial transaction or production rollout is authorized by this checkpoint.

As of actual source `c8ea783a` (December 23, 21:05 IST), the [subsequent source checkpoint](IMPLEMENTATION_TRACKER.md#subsequent-inspected-source-through-december-23-2026-ist-2105) records those independently verified narrow source slices. Continue the currently selected reviewed Homework Web, calendar exact private record/uncertain status Web, original lesson observation mobile, mark metadata and subject group mobile parity and native manual class setup qualification. Do not duplicate already qualified native reads/writers or convert observed historical receipt/status into causal success, current enrollment or new approval. The January owner-side deployment window remains distinct: exact integrated verification, signed devices, actual provider/target configuration and backup/restore, migration/old writer quiescence and unresolved authorization/custody/approval policies still require explicit evidence. Protected ordinary fixture gaps need legitimate exact qualification, not weakened decoders/tests or broadened guards.

Subsequent actual source through [`b92a1ca2`](https://github.com/ankitraj6767/Eduverse/commit/b92a1ca22ae76bcaa7d288d03888c0d81ddf1e45) (December 23, 2026 IST): the [recent academic setup and report checkpoint](IMPLEMENTATION_TRACKER.md#subsequent-inspected-academic-setup-and-report-source-december-23-2026-ist) records separately qualified native manual class/year/term/subject creation and known-current observation, native private report context/draft and cohort/roster authority, exact helpdesk category configuration, Flutter private report authoring and manual class/year/term/subject-group workflows, and Web reviewed homework/calendar/subject-group source. These no longer block their own narrow source publication. Flutter manual subject creation and the remaining reviewed manual Web workflows, stock read/movement candidates, and other source still under qualification are separate; do not infer publication from a candidate or replay an uncertain mutation. The latest combined ordinary verification remained pending at this inspection. Every A–J acceptance scenario, existing default-off activation/ACL and prior-writer quiescence, independent approval/custody/consent, real provider/sandbox reconciliation, signed-device privacy/offline persistence and actual approved target release environment, current scan, representative load and rollback evidence remain open and distinct from development progress. No actual production, data, payment, eligibility, device sign-in or configured active-year claim follows.

At subsequent actual [`418d8fb3`](https://github.com/ankitraj6767/Eduverse/commit/418d8fb321dafb5d8714f247a2ca4241abdc74b7), existing stock register/read and retained history current authority, plus Web current private report draft status, are separately source-qualified. The latest completed ordinary API for `b92a1ca2` is 907/109 plus historical 7/101; ordinary verification of `418d8fb3` remained pending. See [exact tracker evidence](IMPLEMENTATION_TRACKER.md#subsequent-inspected-academic-setup-and-report-source-december-23-2026-ist). Stock movement recording and exact operation observation remain separate source/gate work, not a physical-stock or live inventory claim. Report status is not publication or family access. No acceptance, device, provider or release requirement is relaxed.

At subsequently inspected actual [`4dde5ad8`](https://github.com/ankitraj6767/Eduverse/commit/4dde5ad8ecddc2b92a0ea769c965ebc056e24402), the [stock/academic/signed survey checkpoint](IMPLEMENTATION_TRACKER.md#subsequent-verified-stock-academic-setup-and-signed-survey-checkpoint-december-23-2026-ist) records separately qualified stock native/mobile recording and exact recorded observation, Web manual academic year/term/subject setup, Flutter manual subject/category configuration, current native survey state/list scopes and the separately genuine signed one-case confidential sparse staff survey witness (exact owner comparison and disposable cleanup, not a universal anonymity or unanimous-threshold proof). Ordinary canonical Live repeated 4/4; current ordinary API/Clients remained pending at inspection. These narrow source gates no longer block their own published slices. Continue held native placement read-only and offline receipt observation, other existing-policy queues, and final integrated frozen-source verification rather than duplicating passed gates. All A–J remain incomplete: existing prospective withdrawal/old-writer/ACL activation and independent approval, real custody/consent/retention and providers, signed installed-device privacy/offline/callbacks, target release, fresh trusted scan, representative authorized load and actual backup/restore/rollback evidence still separate. No real funds, records, physical stock or production launch follows from these synthetic/host gates.

Subsequent actual `8cf1622f` adds separately qualified existing library title catalog read/state current-authority (925/109). Existing archive/active-loan and circulation policy are unchanged; no physical availability/return or mobile title state parity is implied. See [tracker checkpoint](IMPLEMENTATION_TRACKER.md#subsequent-verified-stock-academic-setup-and-signed-survey-checkpoint-december-23-2026-ist); newest ordinary verification still active at inspection. All A–J and device/provider/target gates remain open.

At subsequent actual `41a60381`, existing manager-only survey publication Flutter (2,623 host tests), known learner placement history/read-only selected class observation (929/109 and ordinary 929/109 + historical 7/101) and existing private admission case read authority (928/109 separate selected) are now qualified. Canonical Live repeated 4/4; latest ordinary API/Clients remain pending at inspection. [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#subsequent-verified-stock-academic-setup-and-signed-survey-checkpoint-december-23-2026-ist). Do not treat selected placement review as write permission or new eligibility, expand admission/PII policy, or infer signed-device/universal survey anonymity. Hold mobile placement mutation and withdrawal activation/old-writer coordination; receipt native and mobile and other separate candidate scopes need exact qualification. All A–J/device/provider/actual target and release requirements remain incomplete.

At subsequent actual `5985ee91`, existing library title state Flutter (2,636 host tests), off-platform recorded receipt native current authority/known exact operation observation (935/109 exact retry and ordinary 935/109 plus historical 7/101), and exact protected mobile bearer lifecycle (2,642 host tests) are qualified, with canonical Live again 4/4. [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#subsequent-exact-library-off-platform-receipt-and-protected-mobile-bearer-checkpoint-december-24-2026-ist). Newest ordinary API/Clients and separate mobile receipt recording/source gates remain pending at inspection. Preserve all existing approval, physical-duty, custody/consent/retention, withdrawal/ACL/old-writer, current scan/load/target recovery and actual signed-device/provider prerequisites. No real funds, actor attribution, physical availability, installed-device or production claim; all A–J remain incomplete.

At subsequent actual `e7695559`, the test-only original native manual placement PUT receipt framing regression passed 935/109 selected and 935/109 plus historical 7/101 ordinary API (prior `5985ee91` ordinary API also passed those counts). [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#subsequent-actual-original-placement-receipt-regression-proof-december-24-2026-ist). The original native runtime and policy are unchanged; mobile receipt/placement qualification and broader integrated client/Live proof remain separate. Continue those held scopes without inferring new enrollment, eligibility, withdrawal activation or release readiness. All A–J and previously documented device/provider/actual target gates remain incomplete.

Subsequent actual `43bc0d6d` publishes the exact seven genuine signed browser evidence paths for the narrow two-lesson learning publication/own first completion/next continuation, peer separation/foreign denial and archived-history witness. [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#separate-genuine-signed-learning-browser-witness-december-24-2026-ist): one case passed, zero retries/skips/flaky, owner comparison and disposable cleanup. This separate gate no longer blocks its own source qualification; broader learning/course/assessment/curriculum, all A–J, device/provider, authorization, custody, final integrated and actual target/recovery requirements remain open. No actual student data or production claim.

Subsequent actual `895eb4fd` qualifies only the ten-case fake offline attendance conformance boundary (ordinary Flutter 2,652, Web 2,876/410, API 935/109 plus historical 7/101, Live 4/4); actual `a7b37220` qualifies only inert default-off withdrawal history noninterference (936/109 selected). [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#subsequent-synthetic-journal-and-inert-withdrawal-regression-checkpoint-december-24-2026-ist). Current actual ordinary gates pending; combined Flutter receipt/placement remains held after one privacy-test failure. Continue exact privacy correction/qualification and separate real-device journal persistence/restore, withdrawal approval/cross-domain/old-writer/ACL and final integrated release prerequisites. Offline attendance and withdrawal remain disabled; all A–J incomplete, no production deployment.

At subsequent actual `27ad62bb`, the corrected combined reviewed manual placement and exact known-reference off-platform recorded-fee Flutter source is published after 2,679 selected host tests, clean analyzer and packaging; earlier privacy failure is retained. Prior ordinary `a7b37220` API 936/109 plus historical 7/101 and canonical Live 4/4 passed. [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#subsequent-corrected-reviewed-mobile-placement-and-recorded-fee-qualification-december-24-2026-ist). Do not retry the separate conference case as passed: fixture refused before browser, no source publication. Continue native library/hostel and Flutter term/recognition selected qualification, latest ordinary integrated and remaining release/device/provider/approval/custody gates. All A–J incomplete, offline and withdrawal remain disabled, no actual enrollment, funds or deployment.

Separate selected native staff library loan/hostel inventory read authority now has 943/109 exact selected gate and Flutter test-only term/recognition has 2,654 exact selected host tests; [tracker evidence](IMPLEMENTATION_TRACKER.md#subsequent-corrected-reviewed-mobile-placement-and-recorded-fee-qualification-december-24-2026-ist). Neither candidate is counted as published actual at this inspection; qualify exact integration and retain all A–J and release/device/provider gates.

At subsequent actual `2ed819c0`, prior `27509753` reviewed course publication Flutter, `4ebe5527` exact orphan helpdesk authority and current immutable pipeline-copy **review only** Flutter are separately qualified (2,695, 947/109 plus ordinary historical 7/101, and 2,701 respectively). [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#later-assigned-course-orphan-helpdesk-and-admission-pipeline-review-checkpoint-december-24-2026-ist). Do not count the separate pipeline creation source, failed conference v3 confirm-move case, or stock 409/410 exact browser trace gate as passed; continue exact selected correction/qualification and latest ordinary integrated gates. All A–J, activation/guard/approval, actual device/provider/target and recovery gates remain incomplete, no production deployment.

At subsequent actual `e240aa44`, previous immutable pipeline copy creation / stock Web read source, existing legacy correction and saved report approval, and latest approved report release, legacy recorded mark approval, internal receipt reversal **review only**, and process-wide conference Web fence are independently source-qualified. [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#later-reviewed-academic-and-internal-financial-client-checkpoint-december-24-2026-ist). Preserve their narrower tested scopes; do not infer first-mark/SPLIT write, mark release, receipt reversal, payment/refund or delivery. V5 old-runtime conference failure with exact-no-move witness remains failed; V6 current-runtime signed qualification and latest ordinary gates pending. All A–J, installed device, provider, policy/activation/approval, target and recovery requirements remain incomplete. No real money or deployment.

At subsequent actual `8cc23b83`, genuine corrected-runtime V6 narrow signed conference journey has a separate one-case browser pass with owner comparison and cleanup; old-runtime V5 failure remains negative evidence. Prior ordinary `e240aa44` API954/109 plus historical7/101, Flutter2,773 and Live4/4 passed, Web pending at inspection; latest actual Live4/4 passed, API/Clients pending. [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#genuine-corrected-runtime-signed-conference-and-subsequent-ordinary-checkpoint-december-24-2026-ist). Continue exact selected mark RELEASE/native receipt gates and analyzer correction/qualification for held append and reversal Flutter; no publication of unqualified candidate. All A–J, policy/activation, device/provider, actual target and operational prerequisites remain open; no real appointments, funds or deployment.

At subsequent actual `2a8aa7f3`, existing LEGACY approved mark release, internal recorded reversal and assigned draft lesson append Flutter (2,794/2,782/2,817 separate selected host counts), prior native exam-create authority/mark release/lesson append framing (959/109), exact student record read authority (963/109) and test-only lesson correction framing (964/109) are qualified. Current ordinary API964/109 + historical7/101 and canonical Live4/4 passed; current Clients pending. [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#later-exact-legacy-mark-release-internal-reversal-lesson-append-and-native-readframing-checkpoint-december-24-2026-ist). Preserve prior failed attempts, no claim mobile exam creation or student editing from native source. Continue separate existing-policy client and integrated gates; every A–J, release/device/provider/target, activation/approval/custody and recovery prerequisite remains open. No actual grades, funds or production deployment.

Later actual `27a89011` adds test-only native reviewed timetable-copy framing/atomicity evidence (selected 964/109, focused class 7; ordinary pending), not new runtime/mobile functionality or deployment. All prior limitations remain.

At subsequent actual `d7c82b71`, existing private report-template authority (969/109 selected, ordinary 969/109 + historical7/101), corrected combined Flutter explicit ordinary exam draft creation/known student name correction, timetable-copy review adapter only and fake offline conformance (2,873 host tests; previous 2,866+3 failed retained), native class EVENT test-only exact DRAFT0 receipt framing (964/109 pre-template selected), and exact host-only packaging source QA (15 methods) are published. Ordinary d7 canonical Live4/4 passed, API/Clients pending at inspection. [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#later-qualified-report-template-academic-mobile-and-host-only-release-checkpoint-december-24-2026-ist). No timetable apply/teacher access, mobile calendar creation, real grades/identity/enrollment changes, actual offline persistence, signed/built device or target recovery/deployment inferred. Every A–J remains incomplete.

At subsequent actual `97acfce7`, [dedicated genuine signed recorded-fee browser proof](https://github.com/ankitraj6767/Eduverse/actions/runs/51610445664/job/159521103524) passed one exact disposable real Keycloak/Chromium/API/PG case, zero skip/flaky, 16 verifier tests OK, exact selected owner comparison and cleanup: separate authorized staff record and reverse one fabricated internal receipt, linked family sees retained status/balances, sibling/peer/foreign isolation. All seven source pins match actual. No real funds/refund/provider/accounting/delivered notification or deployment. Prior ordinary d7 and manifest-only ordinary API969/109 + historical7/101 passed; actual 97a ordinary gates pending. [Exact tracker evidence](IMPLEMENTATION_TRACKER.md#genuine-signed-internal-recorded-fee-browser-proof-subsequent-actual-december-24-ist). All A–J stay incomplete; signed device/offline persistence, external provider/target and policy/activation prerequisites unchanged.


---

# Private institution profile — default-off preparation

This narrow school configuration lane records a self-described **primary institution
category** and **primary curriculum framework** as private, neutral metadata.
It is one conservative step toward the onboarding wizard, not complete institutional
onboarding or Scenario A. The closed choices include preschool, K12, international
and custom frameworks. Multiple simultaneous frameworks, board affiliation verification,
curriculum standards, accreditation, activity assessment/daycare, automated fee schedules,
GPA policy, multilingual operation and simplified guardian dashboards are separate work.
No free text, student information or external identifiers are accepted.

## Access and rollout

The migration adds `schools.profile.configure` to the catalogue and an independent
`institution_profile` module with default false. Both are required at each private
read and write, in the exact school, under current active membership and school state.
The existing permission resolver uses the first segment of permission keys, so this
new endpoint checks the independent module explicitly. Neither module enablement,
the literal permission alone, school owner role label, branding permission nor
academic-management permission provides profile access.

No existing role is granted or backfilled, no module is enabled, no existing school
row changes and no profile is populated. The existing platform provisioning rule
copies the permission catalogue to future protected owner roles unchanged. A future
owner may therefore see the literal grant after verified redemption, but cannot use
this endpoint until the separate default-off module is explicitly enabled. Existing
schools with no holder require the separate exact school-owner consent, recipient
role/grant and operator review in [Existing-school permission rollout](EXISTING_SCHOOL_PERMISSION_ROLLOUT.md);
that proposal is not a live grant workflow. Do not assign access or enable a module
for a real school as part of source delivery. Explicit module enablement must use
the existing reviewed module configuration flow, after school consent and authorized
recipient approval. It does not populate a profile or enable any other module.

## Private reviewed configuration

Only `GET /api/v1/schools/{school}/institution-profile` and its reviewed `PUT`
are introduced. See the [closed API contract](../contracts/openapi/institution-profile.yaml).
GET returns exact school UUID, latest revision, primary category and framework.
Absent metadata is revision 0 with both fields null, not an inferred profile.
PUT echoes the exact previous revision and both previous values, plus both explicit
target values. Both target fields must be chosen or both null. A deliberate clear
appends a new revision, preserving prior history; an identical current target is a
no-op and does not append an audit. A stale expected revision or previous value is
a conflict, even if desired values happen to match the latest state. No automatic
rebase or retry. A successful response identifies the recorded current revision
and exact values, not proof that a previously unconfirmed attempt succeeded.

Each actual change atomically appends an immutable school-scoped revision and one
audit event with the exact version resource and school target. Current grant and
module authority are rechecked after waits and before the private no-store receipt;
late denial rolls back both. It never changes school branding/public content,
module settings, grants, school membership, student data, academic curricula,
grading rules, balances, fees, workflows, compliance or eligibility.
No public endpoint exposes these profile values.

The source-only API tests use disposable PostgreSQL restrictions and synthetic
actors, separate explicit grants and module state, wrong-school/no-grant denial,
exact closed wire, concurrent CAS, append-only history, private receipt and late
revocation/rollback cases. The future-owner catalogue copy check is a synthetic
role fixture and not a new actual provisioning or invite acceptance proof.
No real school, owner, affiliation, payment or provider has been accessed.
Web and mobile owners' reviewed setup editors require separate typed client work
and hosted qualification after the API gate.
