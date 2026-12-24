# Synthetic cross-process journal qualification contract (not implemented)

This directory is a standalone QA-only **oracle/design**, not a journal adapter.
No production source imports it; no app dependency, runtime integration, storage
activation, device key, learner record, real authorization, network or deployment
is introduced. The companion Dart fixture is pure memory and models expected
results only. It is not a memory-as-disk substitute and does not prove actual
transactions, encryption, process loss or recovery. It has not been executed.

The separate qualified Linux SQLCipher file probe is the prerequisite, not this
gate. Its exact dependency lock remains unchanged (Drift 2.36.0, sqlite3 3.9.4,
crypto 3.0.8, Dart 3.14.0 Linux x64, official Flutter 3.50.1 archive). A future
host gate must repeat enforce-lockfile, strict analyzer, isolated fresh build,
exact Dart Linux launcher and AOT-snapshot inventory, signed SHA256
`c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f`,
canonical mapped native artifact and exact cipher/provider checks before
creating any synthetic key. No plain SQLite fallback, JIT workaround, packaged
mobile code, new dependencies, or change to the qualified probe.

## Intended durable adapter boundary (future QA implementation)

The adapter must use one isolated encrypted file and exact opaque synthetic
(scope, operation, payload, revision) identity, not realistic student/guardian
names or records. A composite (scope, operation) primary key and immutable
payload, state, and revision constraints guard every point access. An explicit
PREPARED snapshot can become RESERVED only once, with an exact row and expected
revision via one guarded CAS in BEGIN IMMEDIATE/COMMIT. A fresh keyed readback
must match the exact committed row before returning an acknowledgement; no
acknowledgement may be returned prior to successful commit. The acknowledgement
is a live process-local object bound to the exact operation, payload, committed
revision, and synthetic process epoch. **No restart, readback or serialized
draft can reconstruct the send right.** The durable row records the phase, not
an automatically usable acknowledgement. The oracle epoch is a witness only,
not a real boot identity, authorization or credential.

Claim requires the acknowledged exact RESERVED row and durable single CAS to
CLAIMED, with revision increment and exact committed readback before issuing a
single volatile fake-dispatch right. Consumption is synchronous at the caller
before any fake send. A same-local-owner stale/misbound handle burns its local send right; an unrelated
outsider cannot consume the genuine owner's private acknowledgement. Lock failure, zero update,
lost acknowledgement, process exit, malformed receipt, or uncertain outcome
never permits retry or replacement on the same attempt. A reopened recovery
client is observation-only even if the test witness confirms a PREPARED row
after a precommit crash. This is a **test coordinator restriction**, not a
claim that a restored DB authenticates its own lineage; actual fresh user
authorization/recovery rules are out of scope.

A mock endpoint maintained by the test parent (not a network service) witnesses
one exact send, one exact fake commit, and explicit read-only original receipt
observation. No real payload, network, clock, server or permission service.
The fake endpoint separately checks exact scope, operation and opaque payload
identity; ambiguous replies do not imply rejection. Read-only observation
consumes any remaining local send right; it can report exact historical
evidence, never prove causal delivery by this attempt. No automatic resend.

## Required subprocess protocol (design only)

- Parent exclusively creates a private, fresh, bounded scratch directory and
  synthetic DB; key is random ephemeral bytes in parent and authorized child process memory only,
  transferred through the private anonymous pipe below.
  No key, path or synthetic value is passed in argv, environment, a file or log.
  Invoke only the exact newly built QA executable, with a fixed internal worker
  mode and explicit environment (no application credentials, provider tokens,
  user data or inherited caches). No generic arbitrary path/key CLI.
- Child receives a bounded, versioned frame via an anonymous parent-to-child
  stdin pipe (exact fixed scenario enum, private canonical fixture path, fixed
  32-byte synthetic key and opaque synthetic IDs). No real inputs, network,
  persistent key or serialized acknowledgement; require complete framing and
  EOF, reject oversize/trailing/malformed fields before file access. Restrict
  path to parent's exact private fixture root and sole expected regular DB,
  refuse symlinks, alternate files or external paths; host control establishes
  private disposable root. Any test-only transferable handle for dual-claim
  adversarial exercise uses that same private pipe, never persists or grants a
  new production send capability.
- Parent/child synchronization is a fixed enum handshake over anonymous
  pipes only, not sleeps: worker reports PRECOMMIT after actual guarded DML
  and separately verifies rollback-journal evidence; COMMITTED before local
  acknowledgement after actual COMMIT and exact readback; parent confirms
  stage before SIGKILL or releasing the next step. Never print raw paths,
  SQL/parameters, keys, diagnostics, snapshots, receipts or stderr. Limit
  protocol bytes/time/child count; parent kills/reaps all children and removes
  the entire scratch tree on success or failure. Mutable key buffers are
  cleared best effort; no process-memory wipe or key-store claim.
- For contention, independently started workers open the same exact keyed
  synthetic file and contend for the same snapshot/claim, deterministic
  barriers ensure the first writer actually holds the transaction. A real
  SQLITE_BUSY or zero-row CAS is expected for the losing attempt; never
  convert contention into resend. After termination, another independent
  process opens the exact file and checks both cipher and SQLite integrity,
  exact row and revision, and unchanged unrelated synthetic scope. No
  automatic journal repair/recreate or wrong-key fallback.

## Future host cases and evidence cutoffs

The pure oracle supplies 20 expected results, not the implementation. The
future process harness must independently reproduce its externally observable
phase/revision, dispatches, mock records and observations, plus actual keyed
file evidence. Cutoffs use deterministic child handshakes:

1. Kill after reservation DML before commit: reopened PREPARED revision 0,
   zero sends/records; recovery observation only.
2. Kill after reservation commit before acknowledgement: RESERVED revision 1,
   zero sends; restart cannot manufacture a reservation acknowledgement.
3. Kill after acknowledged reservation before claim: same persisted row,
   volatile acknowledgement lost; zero sends.
4. Kill after claim DML before commit: RESERVED revision 1, zero sends;
   old reservation handle not recovered.
5. Kill after claim commit before acknowledgement: CLAIMED revision 2, zero
   sends; uncertainty is not permission to send again.
6. Kill after claim acknowledgement before fake dispatch: same CLAIMED row,
   zero sends; lost volatile right cannot reconstitute.
7. Fake endpoint commits before reply loss: one fake send/record, exact
   original read-only observation; no retry.
8–11. Scope, operation, payload or revision substitution refused before
   reservation, original row unchanged.
12. Competing exact claim: one transaction winner, one fake send; actual
   independent process/SQLite contention required beyond this oracle.
13. Observation consumes remaining volatile reservation right.
14. Contradictory receipt payload is not original evidence; exact original
   receipt can be observed separately, no additional send.
15. Substituted fake dispatch consumes the one volatile right, authorizes
   zero sends, no replacement payload.
16–19. A same-owner misbound scope, operation, payload or revision claim
   consumes the volatile acknowledgement; retrying the correct original
   handle cannot claim or send, exact reservation unchanged.
20. An unrelated synthetic process cannot consume the owner's private
   live right; the genuine owner can claim and mock-send exactly once.

In precommit cases, a real rollback journal and actual on-disk mutation or
SQLite hot-journal evidence must be witnessed before claiming journal recovery.
If only a process died before commit, report precisely the observed app-process
crash/reopen case, not a hot-journal or power-loss test. Do not implement artificial
disk corruption, fake storage, device provisioning or production patch in this
gate. Cross-process SIGKILL does not establish filesystem power-loss semantics,
trusted boot/clock, mobile secure key lifecycle, backup/restore exclusion,
rollback/non-resurrection, permission revalidation, sync or Scenario E.
SQLite's own [atomic commit](https://sqlite.org/atomiccommit.html),
[transaction](https://sqlite.org/lang_transaction.html),
[EXTRA synchronous](https://sqlite.org/pragma.html#pragma_synchronous) and
[crash testing](https://sqlite.org/testing.html) documentation distinguish
application crash testing from actual power-loss simulation with a custom VFS.

No host gate is authorized by this design. Review the exact source and separate
one-use synthetic harness before running it. Do not infer progress on any
product acceptance scenario from this oracle or future host-only fixture.
