# Offline attendance: proposed physical-device release gates

**Not enabled.** At baseline `0a4c01a85efcfae6f046398df65ccb9c2d8c57eb`, the
headless Dart model has 17 focused host tests for its in-memory transitions.
It does not persist or restore learner data, attest a device, prove a trusted
clock, authorize attendance, or run a network request. The existing reviewed
attendance and receipt flows are online. Do not claim Scenario E is complete
until the following gates have evidence on supported, signed Android and iOS
hardware. Use only synthetic schools, identities, and marks.

## Prerequisites before collecting evidence

- Define one explicitly prepared page (1–50 initially unmarked learners),
  one verified account/device/school/year/class/local day and a short,
  server-authorized expiry no later than that school-day cutoff. Require
  trusted elapsed time with a bounded boot context. If expiry or freshness
  cannot be proved after reboot, rollback or time change, refuse offline
  access. Do not promise immediate remote revocation while disconnected.
- Implement a dedicated encrypted private store with device-bound,
  user-authentication-gated key access, a trusted observer for foreground
  epochs, and durable cross-process operation exclusivity. Atomically reserve
  the exact operation and payload before any possible send. A reserved or
  possibly dispatched operation may never be replayed or silently replaced;
  retain the no-resend decision even when its payload must be purged.
  Never cache an unrelated roster or queue an automatic write.
- **Android:** the current main manifest disables backup; its extraction XML
  explicitly excludes shared preferences only in both modes. Android warns
  that some manufacturers can still transfer app data despite
  `allowBackup="false"`. Use `getNoBackupFilesDir()` for the proposed
  attendance store, plus explicit applicable extraction exclusions and a
  device-bound Keystore wrapping key requiring user authentication. Verify
  the merged release manifest and actual locations of the database, WAL,
  SHM, rollback journal, staging/temp or migration files and any durable
  markers. Test real cloud restore and OEM device-to-device transfer, not
  just the XML.
  [Android Auto Backup](https://developer.android.com/identity/data/autobackup) ·
  [Android Keystore authentication policy](https://developer.android.com/reference/android/security/keystore/KeyGenParameterSpec.Builder#setUserAuthenticationParameters(int,int))
- **iOS:** the current Runner plist has no Face ID purpose string. If Face ID
  is offered, review a purpose string (`NSFaceIDUsageDescription`) first.
  Use a non-synchronizing, device-only Keychain item gated by user presence
  (e.g. `kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly` with
  `SecAccessControl.userPresence` if biometric or device passcode meets
  policy). User presence alone does not bind a specific biometric enrollment;
  define and test policy for enrollment changes. Exclude the attendance
  directory and every on-disk artifact separately from backup; verify after
  recreation, replacement and migration. Test restore and direct migration.
  [Apple Keychain and user authentication](https://developer.apple.com/documentation/localauthentication/accessing-keychain-items-with-face-id-or-touch-id) ·
  [Apple user-presence behavior](https://developer.apple.com/documentation/security/secaccesscontrolcreateflags/userpresence) ·
  [Apple file backup exclusions](https://developer.apple.com/documentation/foundation/using-the-file-system-effectively)

## Synthetic journal boundary conformance (test only)

The [reusable test contract](../apps/mobile/test/support/offline_attendance_journal_conformance.dart)
and its [isolated fake fixture](../apps/mobile/test/offline_attendance_journal_conformance_test.dart)
use opaque synthetic operation/scope keys, never learner records, marks, keys,
network calls or local files. Two independently constructed test clients use a
shared in-memory fake transaction backend. The conformance contract requires
an exclusive committed reservation and acknowledged one-time dispatch claim
before the synthetic transport may be called; an uncertain acknowledgement is
not permission to send. Tests exercise faults before reservation commit, lost
reservation/claim acknowledgement, abandonment before send, simulated commit
before reply, competing clients and stale prepared snapshots. They count both
transport attempts and stored synthetic records, and require explicit
read-only observation of the original operation after ambiguity. A missing
observation never permits resend or replacement.

This is a proposed adapter boundary and a synthetic failure-injection harness,
not a production schema, persistence implementation, device identity, trusted
clock, or proof of OS process death or rollback detection. The untrusted
lineage fixture explicitly refuses a claim; it does not detect a restored
backup. A future approved secure store must independently demonstrate real
atomicity, cross-process ownership, authenticated payload binding, durable
non-resurrection, purge/expiry and device-specific restore handling. Run the
same contract against that independently reviewed adapter in synthetic-only
acceptance, then satisfy all physical evidence below. No runtime path imports
the harness and offline attendance remains disabled.

## Required hardware evidence

| Exercise | Required result and proof |
| --- | --- |
| Prepare, disconnect, edit, intentionally close/reopen | On an approved device within the same trusted boot and unexpired scope, only the exact **unsent** draft reopens after explicit local authentication. Another account, school, year/class, day, or disabled device authentication sees no protected data. Capture network counters showing zero writes before online review and fresh server reauthorization. |
| Crash and reconnect | Terminate the process before journal commit, between durable reservation and send, and after server commit but before its response. Prove atomicity for the first two (no partial dispatch permitted); any possibly dispatched record is verification-only. For the committed case reconnect, reprove current scope and explicitly call the exact read-only `POST …/batch/reviewed/verify`. Trace **no PUT after restart**; assert one prior committed update/audit and an exact historical receipt. A null result stays inconclusive with no PUT or replacement UUID. Read official marks independently; the receipt does not show their current value. |
| Reject replay, rollback and concurrent changes | Repeat with the same operation, old storage snapshots, clock rollback, reboot, mid-flight account/epoch change, and another process. No second dispatch or rollback to unsent; deny when provenance cannot be proved. Change a selected revision, placement, assignment, role, module or school-day policy on the server; a stale or denied write must leave marks and mutation audit unchanged. Revocation discovered on reconnection blocks disclosure or sync. |
| Backup, restore and transfer | Transfer to a second supported device via the platform's migration paths; try restore, including available same-device restore. The destination cannot recover the draft or usable keys; do not silently restore an earlier unsent state. Use a controlled synthetic artifact inventory to check database and sidecars, temp files, keys, traces and crash artifacts; no private payload in backups or diagnostics. |
| Re-lock and purge | Test OS lock, app switching/background, denied/cancelled authentication, device credential removal, deliberate sign-out (also offline), scope change and expiry. Verify protected screens are masked, stale callbacks reveal nothing, and cryptographic access is removed or quarantined even when deletion fails. Inspect synthetic task-switcher previews, logs, diagnostic bundles and storage paths without recording real student data. |

Record signed build/commit, device model/OEM and OS, policy and test-fixture
versions, steps, pass/fail, and redacted network/audit/storage evidence for each
supported configuration. A simulator, desktop test or manifest inspection
does not replace these checks. Keep offline disabled for any unsupported or
unverified configuration and retain the existing signed-auth and privacy
requirements in [Release gates](RELEASE_GATES.md).
