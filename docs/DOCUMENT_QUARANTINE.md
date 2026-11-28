# Admission document safety gate

Do not accept real student documents until the complete upload, malware-scan, access-control, data-retention, and deletion flows have been tested and approved. This work uses synthetic files and private storage only.

1. Create an upload intent with an opaque per-case key. Accept a bounded immutable object version and content digest once; do not quietly rebind it.
2. Storage attestation and scan callbacks require separately trusted machine identities. A scanned version, digest, or key that does not match the accepted object cannot approve it. Provider retries must be safe even if the scan arrives before the storage attestation.
3. Pending, unscanned, failed, unsupported, and malicious verdicts never allow download. A later unsafe verdict can revoke an earlier clean verdict. The storage adapter must not generate public links or transmit bytes before checking the current state and exact version.
4. Before hosting, prove that upload retries or overwrites cannot change the bytes behind a clean record, that download authorization is checked against the same school and case, and that expired grants and quarantine objects are cleaned up without sacrificing audit history.

Passing database state tests is not a storage or malware-scanner integration test.

The baseline API implements upload intents, immutable storage attestation, scan
event deduplication and quarantine metadata in PostgreSQL. Ingestion and
scanner callbacks use separate allowlists and trusted roles. A callback before
storage attestation gets HTTP 409 and records no verdict. Attestation always
moves the new object into SCANNING; it does not apply a previous verdict. The
scanner must retry after the exact object is bound. An exact duplicate is safe
after binding; an event ID reused with different contents conflicts. A
non-clean verdict for the bound bytes takes precedence over a clean verdict.
These state changes are tested with synthetic inputs. There is no production
storage signer or malware-scanner provider enabled.

## Opt-in synthetic encrypted byte store

For disposable development and test environments only, set
`EDU_ADMISSIONS_TEST_BLOB_STORE=true` and provision a fresh 32-byte AES key in
base64 as `EDU_ADMISSIONS_TEST_BLOB_KEY`. Never place the key in Git, requests,
logs or build arguments. With the flag off, the byte routes and scanner queue
are not registered. This backend is not a production object store, retention
plan, or scanner.

Authorized staff send a PDF, PNG, or JPEG body of at most 10 MiB for a pending
intent. The server bounds the stream, checks its file signature, and transactionally
stores immutable AES-GCM ciphertext. Its authenticated data binds the exact
school, case, document, generated version, SHA-256, length and media type.
Content begins in SCANNING regardless of its file signature. The separately
trusted scanner can read only its queued, exact version and digest and submit a
verdict through the existing callback protocol. A signature check is not a
malware scan.

The staff download path requires the exact active school/case permission and
current CLEAN state, checks authenticated ciphertext and re-computes the
digest, then reauthorizes immediately before returning a generic attachment
without caching. An unsafe later verdict hides the bytes without destroying
audit history. A saved local copy cannot be revoked remotely. Keep this feature
off for real records until a real scanner, protected storage, managed key
rotation, timeout/quota controls, and retention/erasure procedures have passed
their own end-to-end tests.

## Separate staff review gate (not connected)

A clean malware scan says the file passed the scan. It does not say the
document is suitable evidence for an admissions decision. The internal
checklist policy is an isolated, unit-tested prerequisite. No admissions
transition, storage route or permission uses it yet.

Before enabling the policy for a school:

1. Pin the case to a published, immutable checklist for its exact school and
   pipeline version. Evaluate only the case's current selection for each
   requirement. A free-text label must never select or satisfy a requirement.
2. Persist the reviewer decision independently of scanning. Bind it to the
   exact school, case, requirement, document, immutable object version and
   SHA-256 digest. Replacing a file or requirement needs a fresh staff review.
   Reject pending, quarantined, missing, rejected and revoked evidence.
3. Check current reviewer authority for the review operation. During a
   gated transition, check transition authority, the current selected object
   and the recorded staff review in the same transaction as the transition.
   Record the authorized actor and outcome without storing file contents in
   the audit trail.
4. Prove these operations in PostgreSQL with separate synthetic identities
   for admissions staff and the scanner and separate schools. Cover a
   ready checklist, an incomplete checklist, replacement, later quarantine,
   reviewer reassignment and conflicting edits. Keep the gate off until
   those checks pass and the existing flow for schools without a checklist
   is verified unchanged.
