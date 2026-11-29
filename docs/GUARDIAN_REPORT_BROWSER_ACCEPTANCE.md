# Guardian report browser acceptance

These are two opt-in, read-only QA checkpoints for the synthetic admissions-to-report-card journey. They are not deployment instructions, runtime authorization, or substitutes for the upstream signed tests.

## Before a live run

- Use an independently reviewed disposable checkout and runner. Bind the checked commit and lockfile, approved synthetic fixture and owner-audit versions, exact database and identity-provider images, and fixed report fonts to the same local stack. Use the package-matched sandboxed Chromium and trusted Poppler. The runner must deny external egress during the check. Never use production, school accounts, shared identity realms, or real student data.
- Retain all upstream checks. First prove that the same synthetic applicant becomes the intended learner, receives the reviewed placement, attendance and marks, and has a report independently approved and released. Confirm learner, guardian and school identity against the owner audit.
- Pick one checkpoint: `current-v1` after the exact first release, with `qa_v104_admission_exam_report_continuity_audit`; or `current-v2` after the separate exact second release, with `qa_admission_report_v2_audit`. Run the matching owner audit immediately before and after the browser check on the **same** stack. Both returns must be exactly `unchanged`. Do not run the first-release audit against a legitimately advanced second-release stack.
- Use the existing disposable guardian's normal local authorization-code login. Hand off its temporary credential only inside the original private runner workspace via the explicitly opted-in browser spec's private receipt. Never retain or pass the credential in arguments, shared environment, shell history, logs, or evidence. The receipt binds the selected phase to its expected audit name and is accepted for no more than 90 seconds after issuance. It doesn't authorize execution or prove an owner audit. If audit, lifetime, host isolation, browser sandbox, or cleanup cannot be verified, record the run as blocked or failed. Do not extend the reviewed signer lifetime.

## What counts as evidence

A real browser must open the exact released report of the linked synthetic learner. Opening the report must not fetch or download a PDF before the explicit click. The one click must yield one intact private PDF, with identical browser response and downloaded bytes, and the expected name, class, revision, captured marks and attendance. A different child, a different school, and an anonymous request must not reveal the report. The other revision must not be downloadable: v2 must not appear in the first checkpoint, and a saved v1 must show the neutral stale state in the second checkpoint rather than silently changing its target.

A pass record contains only the reviewed commit/provenance, checkpoint name, normalized pass/fail result, exact before/after audit statuses, and confirmation that all private scratch, downloads, browser state, and disposable services were removed. Do not log or retain raw page/response contents, tokens, passwords, private URLs, screenshots, traces, failure dumps, or reports.

Discard Playwright stdout and stderr without retaining a log. The test's
normalized errors do not cover every worker, fixture or timeout diagnostic.
Record only whether the browser command exited successfully, then require
both owner-audit statuses and verified cleanup independently. Do not turn a
failed browser exit into a pass by filtering its output.

Two independently passed checkpoints show the final state at each revision. They do **not** prove uninterrupted same-session behavior between draft, approval and release. That requires a separate, reviewed orchestration, including proof that v1 remains current until explicit v2 release. Type checks, fixture-only tests, Playwright discovery, and an isolated PDF renderer cannot close either live gate.
