# Synthetic Linux x64 SQLCipher host probe (not qualified)

This is a **standalone QA-only package** outside the mobile application. No
product dependency, runtime import, feature flag, provider, device or CI workflow
uses it. It accepts no paths, keys, learner information or network input. The
only database created is a temporary synthetic fixture. **Do not run this against
an existing database or use it to claim offline attendance is enabled.**

## Dependency and artifact gate (must be reviewed before execution)

Proposed exact direct dependencies: Drift 2.36.0, sqlite3 3.9.4, crypto 3.0.8.
No generator is needed for this tiny manually declared Drift fixture. The
project's existing verified Flutter 3.50.1 SDK supplies Dart; require the same SDK
and record its actual Dart version. This isolated package is **not resolved yet**.
There is intentionally no fabricated lockfile. In a new disposable Linux x64
directory, copy only this package, with a disposable package cache and private
permissions (`umask 077`). Resolve using the official pub repository, record the
candidate lockfile and digest, review the complete dependency graph and hosted
SHA-256 checksums, then freeze the reviewed lock and repeat with
`dart pub get --enforce-lockfile`. If resolution fails or needs a dependency
override, stop and report it; do not weaken or modify the product lockfile.

Use the exact checked-in hook `source: sqlcipher4`, **not** default SQLite or
experimental SQLCipher 5. Review the immutable upstream release, source version,
license/SBOM, signing and build provenance. Build the CLI only after the lock is
reviewed; build hooks download the native code asset, not product data. Follow
the official Dart `dart build cli` instructions, then inspect the complete
bundle **before** launching it. The expected original Linux x64 binary is:

- `libsqlcipher4.x64.linux.so`
- SHA-256 `c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f`
- SQLCipher CE 4.22.0, OpenSSL crypto provider (tagged build pins OpenSSL 4.1.1).

Verify the native artifact hash against the published release and the exact
bundled library, and verify its upstream build attestation (e.g. `gh attestation
verify --repo simolus3/sqlite3.dart <exact-library>`) and relevant SBOM. If the
bundle layout or bytes differ, do not run; report the discrepancy. On pinned Dart 3.14 Linux, the CLI layout is a byte-exact SDK
`dartcliruntime` launcher at `bundle/bin/probe`, a freshly compiled ELF64
x86-64 AOT snapshot at `bundle/lib/libdartaotprobe.so`, and exactly one other
regular nonsymlink native asset. The executable itself requires the expected
hash for that other native library and independently checks its canonical
executable mapping, loaded cipher version and keyed connection. Dart can otherwise silently fall back to
system SQLite. These checks complement, not replace, provenance verification.
Do not use `dart run`, a system library override or a different cipher build as
a workaround.

After review, the ordinary sequence on that disposable copy is:

1. `dart pub get` (capture candidate lock; **stop for lock review**).
2. With the approved lock, `dart pub get --enforce-lockfile`, `dart analyze`,
   `dart build cli`.
3. Inspect and attest the actual bundle as above. Run its `bin/probe` executable
   with no arguments, with native stderr discarded:
   `bundle/bin/probe 2>/dev/null` (adjust only the enclosing verified bundle path).
   Retain exit status and the fixed aggregate stage on stdout, never tee, capture
   or persist raw native stderr. Remove the whole disposable environment.
4. Verify that the product pubspec, lock, runtime and repository refs are unchanged.

## Narrow intended proof

The executable uses a random ephemeral **synthetic-only** key, verifies the
SQLCipher version before any persistent creation, disables native process-global
logging on that unkeyed in-memory connection (checks exact NONE and OFF success)
before generating keys, rechecks NONE before every keyed or negative read,
keys every disk connection before a schema read, requires keyed cipher status/HMAC/no plaintext header and
OpenSSL, then opens a tiny Drift NativeDatabase on a disposable file. It checks
the SQLCipher/SQLite integrity results, and absence of exact dummy sentinel
strings in the database and a real rollback journal. It rejects read-only
no-key, wrong-key and a first-page-corrupted copy, and verifies the original
exact synthetic row after closing/reopening.

Two independent same-process connections exercise a real SQLite write lock,
rollback, committed exact tag reservation/claim, duplicate or substituted tag
refusal and committed noncausal synthetic observation. There is **no transport**,
student data, real receipt, cross-process/crash or physical-device proof. A
successful host run does not prove encrypted mobile packaging, secure device key
lifecycle, backup/restore exclusion, trusted boot/clock, non-resurrection under
rollback, permission/sync policy, or Scenario E. The temporary SQLCipher PRAGMA
key material includes an in-process managed string; mutable key arrays are
cleared best-effort, no exception or statement is printed. It is not a reviewed
production key interface or guarantee of process-memory wiping.

Physical device gate remains governed by
[`docs/OFFLINE_ATTENDANCE_DEVICE_GATES.md`](../../docs/OFFLINE_ATTENDANCE_DEVICE_GATES.md).
In particular, no reviewed iOS same-boot observer across process restarts exists.

## Primary versioned sources

- [Drift 2.36.0 dependency declaration](https://github.com/simolus3/drift/blob/drift-2.36.0/drift/pubspec.yaml)
- [sqlite3 3.9.4 native release](https://github.com/simolus3/sqlite3.dart/releases/tag/sqlite3-3.9.4)
- [Exact release assets and hashes](https://github.com/simolus3/sqlite3.dart/releases/expanded_assets/sqlite3-3.9.4)
- [Tagged native cipher version source](https://github.com/simolus3/sqlite3.dart/blob/sqlite3-3.9.4/tool/compile/download_sqlite.dart)
- [Tagged OpenSSL version](https://github.com/simolus3/sqlite3.dart/blob/sqlite3-3.9.4/tool/openssl_version)
- [sqlite3 hook options and fallback warning](https://pub.dev/documentation/sqlite3/latest/topics/hook-topic.html)
- [SQLCipher 4.22.0](https://github.com/sqlcipher/sqlcipher/releases/tag/v4.22.0)
- [SQLCipher API and key checks](https://www.zetetic.net/sqlcipher/sqlcipher-api/)
- [Dart CLI build](https://dart.dev/tools/dart-build)
- [SQLite atomic commit and durability](https://sqlite.org/atomiccommit.html)
