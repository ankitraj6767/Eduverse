# Homework: one signed school-class-learner acceptance path

From `apps/web` with the project dependencies installed:

```sh
npm run build
bash qa-homework-lifecycle/run.sh
```

The script starts the built Web app and an in-memory fixture on loopback ports
3347 and 8347. It uses separate ordinary OIDC logins for authorized class staff,
a linked guardian and the learner. It exercises the same production Web
Server Actions as the forms using React's transport encoder and the local
build's action manifest. It does not call any fixture write endpoint directly.
Both listeners and their disposable records are removed at the end.

The single assignment ID goes from a private draft to explicit publication.
Both learner and guardian see the right class work, never a published
assignment for a different class. The learner submits and revises the answer;
staff verifies the exact answer and privately drafts and releases feedback.
The guardian never sees the answer or feedback. Withdrawal takes the same
assignment out of both member views, while the latest answer and grade remain
available in the exact staff review. The scenario also checks missing
publication confirmation, stale publication revision, private response headers
and sign-in.

This is actual production Web execution against an in-memory school API
fixture, not a browser/Flutter interaction test, native Spring/PostgreSQL
test, provider integration, production deployment, or a replacement for
earlier native gates. The sample dates are fixed fixtures, not evidence of
school-local deadline enforcement. This scenario exercises class assignments,
due-date input, plain-text instructions, resubmission, staff grading, teacher
feedback, and guardian visibility from original requirements §11.9. It does
not verify student-specific assignments, rich text, attachments/native
photo or document uploads, late submission policy, rubrics, version history
beyond the current retained answer, reminders, completion tracking or
assignment analytics.
