# Next milestones

The [product requirements](PRODUCT_REQUIREMENTS.md) define the full scope. The
[implementation tracker](IMPLEMENTATION_TRACKER.md) lists verified slices, and
the [release gates](RELEASE_GATES.md) specify what must pass before real use.

These tracks can advance independently with synthetic records:

| Track | Next evidence | Stop line |
| --- | --- | --- |
| Student lifecycle | Preserve the verified dated graduation history while designing explicit, separately authorized withdrawal and placement lifecycle states. Prove that any later transition preserves records and revokes only the access it should. | A dated record is not withdrawal, enrollment closure, alumni conversion or a public credential. A rollover preview is not a move. |
| Admissions custody | Keep exact digest, scan ordering and quarantine tests green; prove object-version binding and retention on the chosen synthetic provider. | Do not publish documents, persist real applicant information or represent synthetic PostgreSQL bytes as a storage/scanning integration. |
| Financial integrity | Verify internal recorded-payment integrity on one issued invoice before proving external settlement reconciliation, failed payments and refunds with a dedicated sandbox gateway. | No live credentials, payment collection, email or SMS during development. |
| Mobile | Run signed Android and iOS builds and physical-device background, privacy and verified callback checks before making release sign-in available. Continue online screens and role-scope tests separately in the cloud. | Online attendance receipts are not offline sync. No offline learner records before local key, unlock, purge and backup exclusions are verified on hardware. |
| Release assurance | Run the pinned Compose workflow on the target CI runner, build and scan OCI images, and execute logical backup/restore, access, accessibility and load rehearsals. | No real tenant, live domain, production deployment or production sign-in until the release gates pass. |

For each completed slice, record the exact commit, runner, test counts and
remaining limits. Verify a denied mutation with stored records and its audit
trail where possible; a status code alone is not enough.
