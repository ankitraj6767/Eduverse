# Synthetic encrypted restart policy fixture — candidate, unqualified

This is a standalone QA-only source candidate for part of master §18 and
Scenario E. It does not modify any application code, dependencies, product
schema, permission, credential or activation. It does not modify the separate
V4 crash/competition fixture. No execution is authorized by this document.

A separately reviewed one-use host control must use the already pinned Flutter
3.50.1 / Dart 3.14.0 Linux x64 SDK, exact existing lockfile, independently
attested SQLCipher 4.22.0 native asset SHA256, analyzer, isolated bundle
inspection and per-invocation native mapping proof. Compile only the new
`bin/restart_probe.dart`: its exact launcher is `bin/restart_probe`, fresh
ELF64 x86-64 AOT artifact `lib/libdartaotrestart_probe.so`, and the sole other
native file must match the same attested cipher. Reprove the exact separately
pinned Python QA supervisor before invoking it as the outer guard's dedicated
group leader. Require strict process-group/subreaper cleanup with zero
residual children, exact bounded output and final private scratch absence.
No Dart coordinator spawns children; the external supervisor directly waits
and reaps each AOT child before launching its successor. No raw stderr, paths,
keys, SQL, payload or receipts leave the private fixture.

## Exact synthetic checks

- A one-shot AOT child creates one private keyed encrypted database with a
  dummy PREPARED payload, immutable scope and operation identity, test-only
  boot and expiry fields, strict revision/phase constraints and an independent
  synthetic peer. It exits completely. A fresh independently started child
  reopens using the exact context and ephemeral key. Only the authorized
  PREPARED branch reads and compares the exact opaque fixture payload; output
  is fixed `PREPARED_AVAILABLE`, not the payload. File digest and absence of
  dummy plaintext sentinels/closed sidecars are tested before/after read.
- Six separate synthetic scope substitutions (actor, device, school, year,
  class, day), changed boot, missing grant, untrusted lineage, before-issue or
  expired tick, and wrong key all return fixed DENIED with the original
  encrypted database bytes unchanged. A subsequent exact within-window
  observation remains available. The injected context flags, tick and boot
  marker are explicitly NOT actual identity, authorization, clock or secure
  key provenance. These checks do not detect a restored snapshot.
- Independent reserved and claimed cases use explicit fixture-only CAS setup
  commands, not reconstructed permission. After every command terminates,
  a fresh read-only coordinator returns VERIFY_ONLY and never reads the own
  payload, reconstructs a dispatch right, emits a receipt, or sends anything.
  Replayed setup reserve refuses. Explicit fixture-only payload purge leaves
  the durable reserved/claimed operation, phase/revision and digest
  tombstone; fresh reads still return VERIFY_ONLY, exact tombstone observation
  is fixed, and replayed reserve/claim/purge refuse. Byte-identical negative
  read and no-op cases are required; setup writers independently compare
  the synthetic peer. The fixture includes no transport or write-on-reopen
  route, retry, replacement, automatic sync or actual marks.

The external harness deliberately retains a random mutable fixture key only
in its transient memory across process exits and passes it via an anonymous,
bounded stdin frame. This isolates cross-process persistence/reopen and
policy discrimination from hardware key lifecycle. Buffers are wiped best
effort; managed memory, cryptographic erasure and secure device storage are
not proven. Only synthetic constant scopes and payloads exist.

Do not infer actual app close/reopen, physical Android/iOS behavior, local
authentication, permissions, trusted boot/time, non-resurrection against
restored storage, backup exclusions, device-bound keys, synchronization,
production readiness, or completion of Scenario E from this fixture.
