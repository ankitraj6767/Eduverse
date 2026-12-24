# Partial real Linux process probe (source candidate, not yet qualified)

`bin/journal_probe.dart` is a separate explicitly targeted, one-shot QA-only executable. `journal_contract/supervisor_fixture.py` is its separately pinned external process supervisor.
The qualified file probe, package declaration and frozen lock are unchanged.
The revised one-shot source has **not been analyzed, built or executed**; it
authorizes no host or product activation and does not qualify the 20-case
pure oracle. Earlier self-supervised revisions passed SDK/lock/analyzer/build
and exact asset attestation, but failed strict descendant cleanup. V3 host
run 51674617280/job 159735037098 observed one already zero-exited adopted
child before any kill. The pinned Dart 3.14.0 Linux exit-handler shutdown
source has a plausible un-reaped wakeup-child defect; this is not direct
identity proof. The revised fixture removes Dart Process.start from its
coordinator and delegates all worker lifecycle to Python, rather than
relaxing the outer no-residual requirement.

A separately reviewed one-use host gate must enforce the same pinned Flutter
3.50.1/Dart 3.14.0 SDK, lock and official independently attested SQLCipher
native digest. Build `dart build cli --target=bin/journal_probe.dart` into a
fresh private output; independently pin and copy the Python QA supervisor.
The complete Linux bundle must contain the exact pinned
SDK launcher at `bin/journal_probe`, freshly generated ELF64 x86-64
`lib/libdartaotjournal_probe.so`, and sole other native asset with the exact
attested SHA256. Repeat strict analyzer, native mapping proof and private
scratch cleanup; never bypass with JIT or plain SQLite. The external Python
supervisor runs as the outer guard's dedicated process-group leader; it
launches direct AOT children in that same group and waits for each status
and exact bounded stdout EOF. The host guard retains subreaper/group kill,
strict zero residual and scratch absence. Parent and workers
must run with no inherited credentials, private temp root, umask 077, no core
dumps, no raw stderr captured, and only allowlisted fixed stdout results.
The outer gate must verify all children are reaped and the entire scratch
tree is absent before a success marker. No host execution authorized here.

## Partial selected cases

The test parent is a synthetic coordinator, not a production app. It generates
a new 32-byte random key and 16-byte opaque reservation identity for each
private scratch DB. Child receives a versioned bounded (max 1076-byte) frame
via stdin; only fixed internal command markers `--worker`, `--initialize`,
`--verify-prepared`, `--verify-reserved` or `--verify-claimed` are in worker
argv. Exact key,
reservation and canonical private fixture path are never passed via argv,
environment, file or log. The child requires exact frame and EOF, private
canonical temp-root direct child and regular nonsymlink exact `journal.db`
(or absent nonsymlink path solely during initialization). Separate one-shot
initialization and verification children prove native provenance on every
invocation and never spawn children of their own.
Best-effort mutable frame/key clearing is not process-memory erasure.
Private pipe trust and controlled host invocation are fixture assumptions,
not an authenticated production protocol or device policy.

Parent creates exact synthetic rows for original and unaffected peer with
a composite scope/operation primary key, immutable payload and strict phase/
revision constraints. Workers open the same keyed file and guard exact scope,
operation, payload, revision and reservation identity in one BEGIN IMMEDIATE
CAS. A COMMIT and exact row readback precede the fixed acknowledgement marker.
Parent starts a fresh independent one-shot AOT process to reopen/read the
exact committed row and check SQLite
and cipher integrity before issuing a live synthetic acknowledgement.
An ACK is a volatile parent-owned right, never reconstructed from a disk row.
Committed-before-ACK is explicitly a witness marker, not a send right.

Four cases use deterministic worker markers then direct parent SIGKILL,
exact negative signal exit and bounded EOF, followed by independent await/reap:
- Reservation DML before commit: PREPARED revision 0 after reopen.
- Reservation commit/readback before ack: RESERVED revision 1, adversarial
  duplicate reservation CAS refuses, no recreated ACK.
- Claim DML before commit: RESERVED revision 1 after reopen; parent consumed
  its old live reservation right, no fake send.
- Claim commit/readback before ack: CLAIMED revision 2; adversarial duplicate
  claim CAS refuses, no recreated send right.
All four have no send, no mock endpoint record, one original read-only mock
observation, exact peer preserved. A real rollback journal is witnessed before
each DML cutoff; the source does not claim it was hot or prove on-disk page
damage, power loss or platform restore. Parent independently verifies from a new one-shot child after
worker termination. It remains alive and intentionally discards rights at
the observed crash cutoff; this is child-process loss, not whole-app/device
reboot or coordinator-process crash.

A fifth case holds an actual claim transaction in one worker after DML.
A competing separately started worker must return SQLITE_BUSY specifically
at BEGIN IMMEDIATE. Parent releases the first via SIGUSR1 only after the
second terminal BUSY, then requires exact claim ACK/committed readback. Stale
replayed claim CAS refuses; one mock send/record, exact read-only result,
contradictory mock observation refuses, no duplicate. The test parent is
allowed to pass one exact synthetic handle to both backend workers solely to
exercise contention; no production transferable send capability is defined.
No actual transport/server/network or external service exists.

The parent consumes a live right before claiming and before mocked dispatch;
the fake endpoint and counters live only in parent memory. No automatic
retry is attempted after a worker outcome is unknown. This source is a
partial real-process durability fixture, not an implementation of every
oracle case (e.g. same-owner bad handle/foreign request and full coordinator
crash are still distinct future acceptance tests). It does not prove a real
offline attendance adapter, encrypted mobile packaging, trusted time or
boot, device key lifecycle, backup/restore, anti-rollback, retained real
data, real synchronization, production readiness, or Scenario E.
