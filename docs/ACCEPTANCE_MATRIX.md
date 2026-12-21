# School SaaS acceptance matrix

The master specification requires these ten end-to-end scenarios before launch. This matrix maps repository evidence to the missing acceptance test; a partial result is not a pass. Existing evidence below was inventoried on main at `8c28b934`. All current acceptance work uses synthetic data. See [release gates](RELEASE_GATES.md) and [known limitations](KNOWN_LIMITATIONS.md) before enabling any production workflows.

| Scenario | Evidence already in the repo | Remaining acceptance requirement |
| --- | --- | --- |
| A. Independently configured schools | Tenant-scoped configuration, roles, public branding and module opt-in; independent campus catalogue. | Demonstrate the three specified school profiles on the same app build, including curricula, fees, locale, modules and independent users and data. |
| B. Student lifecycle | Signed admission-to-invoice, placement/promotion, homework and exam/report segments; report release and linked guardian access. | Connect the full chronology under distinct roles, including real sandbox document custody and settled payment, notification delivery, rollover and history checks. |
| C. Custom transport supervisor | Signed exact-route role proof, independent grant revocation, assigned web/mobile views and denied unrelated financial and exam reads. | Combine with independent campus and medical scope evidence, and run the matching signed navigation and direct authorization checks for both clients. |
| D. Multi-school guardian | Account-bound links expose only verified children; mobile school switching clears appearance and rechecks authority. | Prove branding, modules, child/fee/academic/notification isolation for one signed guardian across two schools, including stale requests and caches. |
| E. Offline Flutter attendance | Online reviewed batch receipts and headless draft-state safeguards; no offline store or full sync. | Prove encrypted device persistence, process restart, reauthorization, expiry/revocation, conflicts and exactly-once recorded results on real devices. |
| F. Financial integrity | Signed internal invoice and ledger evidence includes bounded recorded-payment replay, reversal and linked-family reads. | Qualify a sandbox provider callback, duplicate delivery, one receipt, accounting, settlement reconciliation and an approved partial refund without live money. |
| G. Dynamic website | Published branding/homepage, private program drafts and authenticated admissions flows. | Complete page creation, preview and publication across independently configured sites, including verified custom domains and private-data exclusion. |
| H. Security isolation | Tenant-scoped membership, PostgreSQL isolation and focused negative permission tests. | Demonstrate isolation and revocation across all implemented delivery paths (including search, media, reports, notifications, caching, workers and offline); include signed sessions and database connection reuse. |
| I. Academic rollover | Signed read-only rollover preview and individual placement/promotion history are recorded separately. | Approve and apply a real policy-driven rollover with exception handling, new-year enrollments and preservation of historical data. |
| J. Dynamic configuration | School branding and module toggles can refresh without a binary change; version-compatibility checks are tracked. | One installed release build must exercise compatible tenant updates across theme, module, dashboard, form, role and workflow, and reject or safely fall back from unsupported versions. |

## How to resume

1. Work from [next milestones](NEXT_MILESTONE.md). Keep a missing provider, credential or device gate separate from reversible repository work.
2. For each functional increment, record the exact commit, test command or workflow, exercised roles and boundaries, and what remains unverified in the [implementation tracker](IMPLEMENTATION_TRACKER.md).
3. Do not mark a scenario complete from a component test, successful compilation, or hosted build alone. Match all scenario requirements with signed, representative evidence before changing its status.
