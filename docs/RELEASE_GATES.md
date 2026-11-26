# Release gates

These gates apply to a first real school. Passing one synthetic slice does not
make a module, client, or deployment ready. Preserve evidence by commit and
environment, including attempted or failed checks.

| Gate | Required evidence |
| --- | --- |
| Source and CI | Clean-source API and client builds; green PostgreSQL, browser and mobile checks for the pinned commit. Run the Compose live workflow from a clean runner, including signed-token negative tests and teardown. Build and scan both OCI images on their target platform; prove the process is non-root and can run with its intended writable directories only. |
| Tenant boundary | Real signed OIDC tokens across synthetic schools and roles; deny wrong issuer, audience, signature and expiry; deny inactive membership, unassigned classes, a revoked family link, the wrong child, and swapped tenant/resource identifiers. Verify denials do not change records or append successful-action audit events. |
| Academic lifecycle | From class placement through attendance, scoped corrections, examination marks, report draft, review and release, preserve exact history through correction, withdrawal and promotion. Verify disabled modules do not delete records, and stale revisions cannot overwrite a newer decision. |
| Mobile | Verify Android and iOS signed builds on supported physical devices. Register owned HTTPS callback association files; check authorization at cold start, refresh, back navigation, entry with revoked roles, app switching, background and private content capture. Budget and test longer offline use separately. |
| Admissions documents | Bind every scan and download to an immutable object version and exact digest, reject mismatched or out-of-order callbacks and expired authorization, and verify storage encryption, scanning quarantine, access revocation and retention. Current synthetic metadata checks do not satisfy actual file storage tests. |
| Billing | Run sandbox payment, reconciliation, duplicates, idempotent webhook retries, failed payment, refunds and invoice history. Do not send live payments, notifications, or receipts from synthetic staging. |
| Production operations | User-approved hosting and access; actual TLS/OIDC settings; restricted ingress, separate migration/runtime permissions and managed secrets; alerting and audit retention; load and accessibility testing; verified backup restore and rollback/forward recovery. Never seed real learners while rehearsing. |

The private API and web container recipes and isolated CI runner are prepared,
not deployed. Start rollout with synthetic staging after a target is approved.
Use [the requirements](PRODUCT_REQUIREMENTS.md) and
[implementation tracker](IMPLEMENTATION_TRACKER.md) for module-level scope and
current verification.

## Local logical-restore rehearsal

On an approved disposable development machine with a full PostgreSQL 17 toolchain, run `bash scripts/test-recovery.sh`. Preview is the default. The deliberate `--apply-reviewed-synthetic` path restores one exact Cedar historical report revision into a completely new disposable current database and verifies that newer Willow attendance and Cedar link/quarantine restrictions survive. The script refuses existing database connection/runtime state, starts only a private Unix socket, and does not take externally supplied backups. Shell and mocked boundary checks passed; the current cloud image lacked PostgreSQL clients, so a native dump/restore run is still pending. This local logical script does not prove production recovery targets of 15 minutes (RPO) and four hours (RTO), identity recovery, or document decryption.
