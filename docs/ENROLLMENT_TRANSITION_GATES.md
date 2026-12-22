# Enrollment transition gates (design, not implemented)

The exact placement provenance view shows the stored V6 source placement and,
when present, an exact V24 outgoing promotion timestamp. A stored instant or
academic-year window does not establish current enrollment, participation, a
transfer, or a withdrawal. A manually added later placement is not a promotion.
No current workflow or authorization changes as a result of the view.

## Chosen withdrawal policy (design; not implemented)

The [product requirements](PRODUCT_REQUIREMENTS.md), §11.3, distinguish
withdrawal, transfer, promotion, graduation and alumni conversion, and
require preservation of historical academic and enrollment records.
Support two separate reviewed actions:

- **Placement withdrawal:** end participation in one exact existing
  school/year/class placement. Other independent placements remain intact.
- **School withdrawal:** end enrollment of this learner in this school,
  including prospective participation on already recorded future placements.
  Keep those placement rows; do not silently re-enroll the learner.

The effective date is the first excluded school-local calendar day, strictly
after the current reviewed school day (no retroactive or same-day exit).
For an exact placement withdrawal, the date must fall within its configured
year. Store the effective date and reviewed timezone separately from the
server-recorded instant; for undated actions, preserve the effective onset
instant at the start of that day in the reviewed timezone. Later timezone
changes must not shift a committed onset. For dated participation, compare
the domain's school-local date to the stored effective date.

Neither action deletes or rewrites placement, promotion, graduation,
financial or academic history. Do not implicitly convert to alumni, revoke
accounts/membership or guardian links, release operational obligations,
cancel invoices, or alter another student or school. Re-entry, reversal of
a committed withdrawal and retroactive corrections need separately
reviewed policy; they are not part of this first transition.

Use independent default-off draft and approval grants without automatic role
backfill, in addition to active membership, the applicable module and existing
academic management and student-read authority. A different authorized actor
must approve only the exact current reviewed intent, binding scope, learner,
placement where applicable, effective date, reviewed day/timezone and revision
to current eligibility. Stale or foreign intent, self-approval, permission
loss and invalid dates fail without changing records or adding a success audit.
An approved immutable event records one action and audit. Exact replay under
current authority may confirm an existing receipt but never add a transition.

## Required cutover seams (not implemented)

Separate prospective participation, authorized historical access and existing
obligation closeout. Do not install one blanket filter on all student reads.
The following design decisions still require exact writer/read inventories,
concurrent guards and synthetic end-to-end tests before any runtime action.

| Seam / existing source | Required cutover policy and proof |
| --- | --- |
| Academic placement and promotion (`Academics`, `StudentPromotions`) | Keep V6 placement FK targets and V24 promotion history. Deny incompatible prospective participation and later promotions from an exited source. Class/year withdrawal leaves other independent placements intact; school-wide withdrawal blocks new participation even through existing future placements and later placement writes. No silent re-entry. Recheck overlapping years, direct placement and promotion under the shared learner lock and exact source-year ordering. |
| Attendance and reviewed batches (`Attendance`, `AttendanceCorrections`, `FamilyAttendance`) | Exclude the learner from prospective rosters and new marks for dates on or after cutoff. After onset, allow an authorized reviewed correction of an existing pre-cutoff mark, not a first-time backfill. Mixed invalid batches roll back. Exact receipt verification remains subject to current original authority and cannot resend or create a mark. Preserve scoped historical reads. |
| Learning, exams and reports (`Homework`, `SchoolLearningCompletion`, exam and report services) | Stop new submissions, completion and prospective class experiences after cutoff; exclude post-cutoff exam sessions from learner participation and mark eligibility. Keep separate historical review/release of valid pre-cutoff work and existing released grades, reports and PDFs. Test current feeds and private historical detail independently, including siblings. Do not treat an old placement as active. |
| Fees and receipts (`FeeInvoices`) | Deny new billing/issue for the withdrawn scope after onset; pre-existing drafts remain unchanged for separately authorized resolution, not automatic issue or cancellation. Do not write off or rewrite issued amount, fee lines, receipts or reversals. Preserve independently authorized historical ledger access and existing payment-integrity rules. |
| Credentials and recognition (`SchoolCertificates`, `SchoolGraduationRecords`, recognition services) | Recheck eligibility for new assertions of current participation; keep prior released certificates, recognition, PDFs and graduation records. Do not infer enrollment exit from graduation itself. Coordinate withdrawal and concurrent graduation/promotion; no post-cutoff assertion that an exited learner is currently placed. |
| Accounts, guardian links and visibility (`StudentAccounts`, guardian membership/link services) | No implicit account, school membership or guardian/student link revocation. Keep separately authorized historical detail but withhold prospective feeds for the exited scope. Independent link/account revocation is still effective; other schools and linked siblings remain unaffected. |
| Operational obligations (library, calendar/PTC, `SchoolTransport`, `SchoolTransportAssignments`, `SchoolHostelInventory`, `SchoolHostelAttendance`) | Deny new enrollment-dependent lending, reservations, bookings or allocations after onset. Allow authorized returns, cancellations and release of existing obligations; preserve frozen transport history. Physical hostel occupancy and safety roll calls remain tied to the actual active allocation until independently released. No automatic capacity release, pickup/custody decision, finance or notification. |

## Implementation and acceptance gates

1. Add a separately reviewed internal foundation only: immutable exact
   scope, intent and approval evidence; preserved placement references;
   exact learner/school constraints and RLS; bounded approval uniqueness
   and minimal audit. Default off, no grants backfilled, no reachable
   runtime transition or public write path. The V115 preview does not
   supply withdrawal authority or evidence of enrollment state.
2. Inventory all affected writers and temporal eligibility reads, then add
   prospective/historical/closeout checks under proven transaction ordering.
   Reuse the existing school authority/module and catalogue coordination
   where required; acquire `PlacementWriterLock` before V24 source locks.
   Graduation currently uses a shared V24 source lock and its separate
   graduation learner lock, not the placement lock. Prove compatible
   ordering before extending it. Recheck authority, exact eligibility,
   local clock and current revision after blocking locks, using fresh
   state rather than a snapshot taken before a wait.
3. Test both distinct scopes on synthetic two-school fixtures, distinct
   author/reviewer, linked siblings and past/current/future placements.
   Check the day before and first excluded day, zone changes/DST, stale
   review, wrong exact scope, self-approval, revoked grant, atomic batches,
   exact replay and real competing transactions (`pg_blocking_pids`),
   including direct placement, promotion and graduation. Verify one
   winning event/audit and no changes/audit on denial. Compare exact
   historical record/fee/receipt/report/link fingerprints and preserve
   unrelated scope, including the other placement after exact exit and
   peer school/sibling after school-wide exit.
4. Only after all relevant paths have scoped PostgreSQL, signed-session
   and browser/mobile verification, expose separately authorized reviewed
   draft/approval UI and the opt-in runtime. Do not authorize real records,
   provider operations, production deployment or release sign-in from
   these synthetic tests.

This is chosen product direction and a verification plan, not an
implemented live policy, migration, scheduled transition or completed
Scenario B. Cancellation of committed transitions, re-entry, external
settlement, custody, retention and physical-device qualification remain
separate gates.

## Placement writer ordering

Direct placement and promotion now acquire a common transaction lock for
one known learner in one school. Both recheck the current school and the
existing write and read grants after waiting. Promotion then takes its
existing source-year lock and checks the same grants again. Nested
placement reuses the common lock in the same transaction. Graduation
keeps its old shared source-year lock and never needs the new lock.

This orders existing application writes without introducing an enrollment
state, date, policy, or permission. Other learners and schools retain
independent locks. No history or existing eligibility rule changes. The
design assumes the application's PostgreSQL transaction path; it does
not cover out-of-band writers. The other cutover seams above remain open.

## Exact placement context (read-only)

V115 adds a private, no-store read for an already known exact school,
academic year, class and learner placement. It requires active school
membership, the default-off `placement_lifecycle` module and all three
effective permissions: `placement_lifecycle.preview`, `academics.manage`
and `students.read`. The migration grants no role this new permission.

Authority and observations use the same database snapshot. The response
gives the observed school-local date and zone, whether the selected year
includes that date, whether an exact outgoing promotion was recorded,
and whether a different recorded placement has an academic year that
includes today or starts later than the selected year. It does not
identify those other placements or establish enrollment, participation,
eligibility, withdrawal, an effective date, or any other access change.

The local offline Maven suite passed 206 tests without skips after 93
migrations on native PostgreSQL 17.12, including four new opt-in PostgreSQL
cases and eight PDF tests. API archive SHA-256:
`a632b0d2a3a5fac50b1446d65d5e648d8f7bf2202c50a2d4c1d146af26e2af1f`.
Separate signed acceptance is pending; this is not deployment evidence.

## Reviewed single-learner rollover (design, not implemented)

The exact rollover preview checks the existing manual next-year policy and
can reject a stale fingerprint or school day. The V24 manual PUT accepts an
exact target year/class but doesn't consume that reviewed proof. A reviewed
write must reject drift before invoking existing V24 behavior, not treat a
preview as authority or introduce bulk execution.

| Eligibility input | Current application writer or boundary |
| --- | --- |
| Earliest next year and exact year/class identity | `AcademicService.addYear` and `addClass` insert catalogue rows; existing year/class rows have no update or delete API. An inserted earlier eligible year can invalidate the reviewed target without changing its rows. Any future edit/retire/import path must join the same boundary. |
| School-local day and availability | Branding updates school timezone. Module settings can disable the preview; role permission replacement and assignment/revocation can remove required effective grants. Recheck active school and membership, including any future active-state writers. |
| Exact learner placement and promotion | Direct placement and manual V24 promotion share `PlacementWriterLock`; V24 also holds its exact source-year lock. A different target placement or existing outgoing promotion changes eligibility. Dated graduation is not an enrollment-state writer. |

**Candidate transaction order.** Inventory and prove the order across *all*
participating writers before implementation. Start with school authority
coordination (existing role and relevant module locks in one documented
order), then a proposed shared school catalogue guard, then
`PlacementWriterLock`, then the existing V24 exact source-year lock. Take any
school clock row lock only in a verified compatible order, and read the
school-local day after blocking locks resolve. Role/module and catalogue
writers must use conflicting modes at their respective boundaries. A lock
on existing year rows cannot protect against insertion of a new eligible
year. Do not rely on a repeatable-read snapshot taken before a lock wait.
Under the held guards recheck current explicit action grant plus existing
authority, exact source and target, the reviewed fingerprint/day, eligible
status and absence of an earlier promotion. Invoke V24 in the same
transaction. Never label a stale or ambiguous replay successful; refresh the
existing promotion instead. Legacy manual promotion and preview are unchanged.

**Required synthetic PostgreSQL acceptance.** Use concurrent application
requests on separate connections with a verified blocked transaction, not
sleep-based ordering. Commit each competing winner before releasing the
reviewed write: (1) a newly configured earlier eligible year; (2) an
incompatible exact target placement or outgoing promotion; (3) revoked
effective permission, disabled required module, or changed school-local day.
Each stale/denied request must produce no additional target placement,
promotion, or audit and return no learner data. Also prove the opposite
ordering (a valid reviewed request makes one V24 promotion and audit,
preserving the source and previous records), unchanged manual behavior,
different-tenant independent locks, and denied wrong class/school and
read-only actor. This is a design gate, not implementation or Scenario I
completion.

**Implemented catalogue boundary only.** Academic year and class creation
share one exclusive transaction lock per school, with existing permission
checked again after waiting. These are the only current application year/class
writers. The matching shared primitive requires an active READ COMMITTED
transaction; a future consumer must read fresh state in a subsequent statement
and hold the guard through its work. It does not protect external SQL,
permissions, school time, or learner placement, and it does not change the
current repeatable-read preview or manual promotion. No reviewed apply exists.
