# Mobile SQLCipher target provenance and dependency-copy preflight (unqualified)

This is a QA-only proposed prerequisite, separate from the Linux x64 file,
journal and restart fixtures. It does not edit the product pubspec or lock,
import a dependency into the app, create a database, run a solver, build a
target, provision a device or activate any feature. There is no workflow or
execution authorization in this candidate.

## Exact prospective target artifacts

Use the fixed sqlite3.dart release `sqlite3-3.9.4`, upstream source
`953a51ba35a0144b47ca9715f5f3b8e4ea68ebd3`. The official release asset list
publishes the following distinct encrypted SQLCipher4 digests:

| Intended target | Exact release asset | Published SHA-256 |
| --- | --- | --- |
| Android armeabi-v7a | libsqlcipher4.arm.android.so | 05a19f280abf1826efde2a2bf137ff96fc4d580a8ae069e2e6b6bad30ec9b020 |
| Android arm64-v8a | libsqlcipher4.arm64.android.so | 3bf44cf74b12b0fca8d03db67b8c9f1698cdc88f0459cc4543837669888fe44e |
| Android x86_64 | libsqlcipher4.x64.android.so | a0754b0ea73603beb5361c90c4b91e5386cfec2244506e4da3c9a707b14dec12 |
| iOS device arm64 | libsqlcipher4.arm64.ios.dylib | e5946fbb87eef722357928c488814e27f495f2d1ac2811e6763dae5f8a190652 |

Flutter release Android supports the three listed ABIs. Android IA32 and
iOS simulator variants are not substitutes for a device target; plain
SQLite and experimental SQLCipher5 are not alternatives. The exact tagged
upstream build workflow specifies binary provenance and a separate
SQLCipher4 CycloneDX SBOM attestation across the merged output. The native
hook selects a bundled dynamic code asset for the target architecture/OS.

These are **published metadata/digests, not yet cryptographically verified
target attestations**. The browser-visible listing and tagged workflow alone
do not prove signatures or actual packaged bytes. The prior successful Linux
x64-only provenance run does not automatically qualify any of these targets.
An unavailable attestation, missing artifact, mismatched header/digest,
unsupported platform or differing SBOM is a hard stop.

Primary pinned sources:

- [Release assets](https://github.com/simolus3/sqlite3.dart/releases/expanded_assets/sqlite3-3.9.4).
- [Tagged build and attestation workflow](https://github.com/simolus3/sqlite3.dart/blob/sqlite3-3.9.4/.github/workflows/compile_sqlite.yml).
- [Tagged native-code asset hook](https://github.com/simolus3/sqlite3.dart/blob/sqlite3-3.9.4/sqlite3/hook/build.dart).
- [Flutter release Android architectures](https://docs.flutter.dev/deployment/android#what-are-the-supported-target-architectures).

## Proposed separate verification gate

After independent review, an exact one-use host control must download only the
four exact public release URLs and the official gh 2.108.0 Linux amd64 archive
pinned to the same SHA-256 used by the prior successful Linux provenance
gate. Use bounded HTTPS-only download, private fresh scratch, no token on
downloads, no checkout credential persistence, a repo-scoped read-only
attestation token only for the verification commands, no shared cache,
no raw diagnostics or artifact execution, and strict scratch absence after
cleanup. No actual user data or keys. A target native file is never loaded.

`verify_target_artifacts.py` is a proposed second stage for that control.
It verifies the exact public release digest, target ELF class/machine or thin
ARM64 Mach-O device platform, and hash-pinned CLI archive before executing
the latter, extracting only the verified archive bytes. For each target the CLI cryptographically verifies both
SLSA v1 and CycloneDX statements constrained to exact upstream repository,
tag, source/signer digest, signer workflow and GitHub's issuer, denying
self-hosted runners. The script additionally checks exact attested subject,
signature/timestamps and dependency-linked binary digest, SQLCipher 4.22.0
BSD-3-Clause and OpenSSL 4.1.1 Apache-2.0 in the aggregate SBOM. The exact
Android binary dependency links must be SQLCipher4 plus OpenSSL; the iOS
device binary link must be SQLCipher4 alone, matching the tagged upstream
SBOM generator's Apple exclusion. Aggregate OpenSSL metadata does not imply
Apple binary linkage. Output is bounded private JSON,
duplicate keys refused; only fixed target labels leave the private directory.
A release listing or manually provided JSON is not a verification receipt.

Only after **all four** target verifications pass in this process may the
script make a disposable dependency input copy. It checks the exact current
product pubspec and lock blob identities, copies the lock byte-for-byte,
adds Drift 2.36.0 and sqlite3 3.9.4 plus the sqlcipher4 hook solely to the
private pubspec copy, and reproves that the original files are unchanged.
No app code is copied and no package resolution or build is run. The copied
lock is **not** a resolved candidate lock. A later separately reviewed
product-copy resolution gate must check the complete transitive graph,
hosted hashes, minimum supported SDK/OS, licenses and existing dependency
compatibility. Stop on dependency overrides or unintended version changes.

## Packaging and physical-release gates remain separate

A further separately approved disposable target packaging preflight would
use the reviewed candidate lock and exact pinned Flutter/Dart toolchain.
Copy only the reviewed mobile platform build configuration and add an
isolated compile-only native asset reference in the private copy; no original
app imports/feature wiring, no opened database and no actual user data.
Archive and inspect the native artifact selection, complete target ABI set,
packaged file identities and precise transformation chain. A stripped or
signed output may differ from the upstream original: do not excuse any
digest difference or use a simulator/system library as a substitute.
The complete transformation from exact attested input to actual package
must be separately reviewed and verified.

Android requires a compatible Android SDK/NDK/Gradle/JDK and unsigned
release APK/AAB inspection; production signing remains a secure-CI/operator
prerequisite. iOS device arm64 requires macOS/Xcode and reviewed SDK/minimum
deployment target; unsigned/no-codesign inspection is not a signed IPA or
physical-device result. Signed app provisioning, supported physical Android
and iOS devices, loaded cipher mapping in the actual artifact, secure key
and local-auth policy, trusted clock/boot, encrypted sidecars, restart,
backup/restore, permission reproof, purge and sync are independent release
gates. No target provenance, dependency resolution, actual device or
Scenario E qualification may be claimed from this source alone.
