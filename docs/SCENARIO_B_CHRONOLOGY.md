# Scenario B: active-class acceptance before promotion

This is a release criterion, not a passing run. See [the product requirements](PRODUCT_REQUIREMENTS.md),
[document custody boundaries](DOCUMENT_QUARANTINE.md), and [prior evidence](RELEASE_GATES.md).
Use a qualified, disposable stack and synthetic records only.

| Checkpoint | Required evidence |
| --- | --- |
| Same-case admissions | A verified guardian submits a new application. A separately authorized admissions officer reviews the exact immutable document version and digest on that same case. Management approves it independently, enrollment creates one learner, and the verified guardian is linked to that learner. A scanner's clean verdict, a preseeded case, and an application without custody writes do not establish this. |
| Original class | Place the same learner in their active source year and class using normal school-local date rules. Issue the exact invoice. An assigned teacher records attendance and publishes homework; the linked learner submits it. The teacher enters marks, the exam reviewer approves them, and the principal publishes the report. Confirm that the linked guardian sees the exact original report and an unrelated child or school cannot open it. |
| Before the first promotion | After the guardian's read, take one consistent independent verification of the same learner, source placement, issued invoice, attendance, homework submission, released marks and report. **Both** an outgoing promotion from this placement and a successor placement of this learner must be absent. Keep a redacted result and the evidence needed for exact comparison, not raw rows or personal data. |
| Promotion and history | Use the ordinary authorized promotion action. Verify one successor placement and one matching promotion record, not a standalone future placement. Compare the pre-promotion records to the post-promotion history: the exact original enrollment, placement, attendance, homework, marks, report and invoice must remain intact. |

## Qualifying the first case's document review

For a fresh synthetic case, verify the same school and submitted case, bound document,
immutable version and checksum before approval. An independent owner check must
match the fresh CLEAN verdict to the intended scanner's private attribution under
V117. A legacy verdict with no scanner attribution or an exact replay by another
scanner is not evidence of who recorded the original verdict. Keep only the
redacted owner result; do not expose scanner identity in staff responses or reports.

Keep scanner and officer evidence separate. If testing with the encrypted fixture,
the `admissions.document.clean-download-requested` audit shows an authorized
document request, not successful delivery or that an officer verified the
document. Verify the exact version's delivered bytes and independent officer
review before management moves the same case. If review cannot be evidenced,
stop at custody; a CLEAN verdict or allowed disposition alone cannot pass.
Recheck that this is the case enrolled into the original active placement.

The [isolated PostgreSQL selection qualification](https://github.com/ankitraj6767/Eduverse/actions/runs/46275611423/job/141386072721)
proved only private storage mechanics: exact two-slot constraints, rollback,
and a waiting stale update that affected no row after a newer generation
committed. V123 starts with no rows, issues no staff grants, and is not wired
to a review action. This result does not establish authenticated selection,
a trusted delivery issuer, a recorded officer decision, or the full same-case
Scenario B flow.

The existing V102 test records attendance and promotes before the V103 and V104
homework and report checks. Those tests prove retained access, not the active-class
order above. Do not reorder or change the frozen tests to claim this checkpoint.
Timestamps alone, matched display labels, and owner-seeded records also do not prove it.

The latest [main signed retention run](https://github.com/ankitraj6767/Eduverse/actions/runs/46238764210)
verifies three isolated variants, including the [same-case attendance, homework
and report sequence](https://github.com/ankitraj6767/Eduverse/actions/runs/46238764210/job/141270587817).
That variant uses genuine signed roles. After the original admission and invoice,
an assigned teacher records attendance and a separate reviewer approves the
correction. The same newly linked learner submits the assigned original-class
homework before the teacher's marks and report release. The guardian reads the
original report and PDF. A single later registrar promotion preserves the exact
homework and attendance history, marks, report and PDF; independent owner checks
compare the original and retained state. The report-only and attendance-plus-report
variants also passed independently.

This is bounded synthetic evidence, not full Scenario B completion. It does
not include a separately recorded officer review of delivered document bytes,
guardian payment or delivered notification.

Full Scenario B still requires a verified guardian payment before attendance work and a
delivered guardian notification after publication and before promotion. An issued
invoice, local report availability and a downloadable PDF are not substitutes.
Their real signed acceptance, fixture review, and deployment authorization are separate.
