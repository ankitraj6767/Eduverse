# Next milestones: assessment, report cards, and release readiness

The exact backlog is in [PRODUCT_REQUIREMENTS.md](PRODUCT_REQUIREMENTS.md); the
[implementation tracker](IMPLEMENTATION_TRACKER.md) describes verified slices.
These tracks can advance independently with synthetic records:

1. **Assessment:** Complete staff calendar and revision-based marks entry,
   approval and private release screens; add student and guardian exact-release
   views. Extend the model to explicit grading scales, weighted components,
   correction/recheck history and versioned report cards. Test that a draft
   never leaks through a calendar, page payload, PDF, or export.
2. **Records and operations:** Continue year transitions, attendance approvals,
   configurable admissions with real quarantined file bytes, and billing
   workflows. Treat charges, receipts, and outbound notices as separate
   integrations; use only test providers until authorized.
3. **Private web and mobile:** Expand role- and field-scoped access tests across
   different tenant configurations. Verify Android and iOS device OAuth,
   background privacy, and verified HTTPS callbacks in a test environment before
   enabling production sign-in.
4. **Release assurance:** Run synthetic backend/Chromium CI, expand coverage of
   disallowed workflows, and verify backups, restore, accessibility, capacity,
   incident monitoring and secrets. The live Compose runner is checked in; the
   new CI workflow must still pass against the actual runner. Keep deployment
   separate until the end-to-end release gates are met.

Do not seed production with real school records during development.
