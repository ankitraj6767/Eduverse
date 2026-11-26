# Next milestone: role-scoped student lifecycle

The baseline live smoke covers Keycloak login, two-school isolation, student registration, academic placement, attendance and verified-email invitation redemption. The emphasis now moves from school-wide administrative access to narrower student and class scopes.

1. Model guardian assignments as verified, revocable relationships to specific students. Require explicit school authority for linking, audit changes, and expose no unrelated student records. Test a guardian linked to learners in two schools and denied access outside that set.
2. Model staff assignments to particular classes. Attendance and roster access for a classroom teacher must not imply the ability to browse the full school's student directory. Keep bulk marking and attendance correction approvals separate from the initial individual-write path.
3. Implement admission inquiry to application to decision with configurable stages, synthetic attachments, and server-enforced transitions. Enroll only on explicit acceptance and preserve the decision history.
4. Extend optional school modules without hiding access controls only in the UI. Use the same application binaries for different school configurations and verify disabled features never delete their data.
5. Test Android/iOS device OAuth and lifecycle privacy on a staging domain with verified Android App Links and iOS Universal Links before turning on production mobile sign-in.

Use synthetic data. Do not start production deployment while release gates remain open.
