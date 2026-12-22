# Enrollment transition gates (design, not implemented)

The exact placement provenance view shows the stored V6 source placement and,
when present, an exact V24 outgoing promotion timestamp. A stored instant or
academic-year window does not establish current enrollment, participation, a
transfer, or a withdrawal. A manually added later placement is not a promotion.
No current workflow or authorization changes as a result of the view.

Before an authoritative withdrawal is enabled, agree whether it ends an exact
placement interval or school-wide enrollment. Define the inclusive effective date
in a reviewed school timezone. Store that effective school date separately from
the trusted recorded-at instant; neither can be inferred from a placement timestamp,
academic-year boundary, or recorded promotion. Preserve all historical rows and
permissions that do not depend on current participation.

| Seam | Required cutover decision and acceptance proof |
| --- | --- |
| Academic placement and promotion | Direct placement and promotion must honor the same reviewed exact-student/year policy and lock discipline, including competing promotion or overlapping years. No mutation or removal of an existing placement FK target. |
| Attendance and reviewed batches | Define the cutoff for roster and new marks, including offline revalidation and exact replay. Distinguish legitimate pre-cutoff reviewed corrections from new post-cutoff participation; keep stored attendance and authorized historical views. |
| Learning, exams and reports | Separate new homework/learning submissions, assigned future experiences, exam/result drafting and report production from already released academic records; test active class and sibling negative controls. |
| Fees and receipts | Require a specific policy for new billing and pre-existing drafts. Never write off or change an issued invoice, receipt, reversal, or authorized historical fee view as an implicit withdrawal effect. |
| Credentials and recognition | Reprove current eligibility for new releases. Preserve separately authorized prior certificates, PDFs, recognition and dated graduation records; do not turn historic artifacts into live state. |
| Accounts, guardian links and visibility | Do not revoke login, school membership, guardian/student linkage, or other children’s access implicitly. Preserve historically authorized reads and review only exact former-vs-current prospective learner feeds. |
| Capacity and operational cleanup | Decide valid returns, checkouts, reservations, transport, hostel work and cancellations explicitly. Do not silently close or delete obligations, held capacity or allocations. |
| Deployment proof | Use synthetic two-school, distinct-role, sibling, historical and competing-write fixtures. Exercise date/timezone changes, stale review, real lock waits, unchanged legacy history and no write/audit on denial. |

This is a decision and verification checklist, not a live policy, data migration,
scheduled transition, or claim that Scenario B is complete.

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
