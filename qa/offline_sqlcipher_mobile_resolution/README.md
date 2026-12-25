# Disposable product-copy SQLCipher dependency-resolution witness (unqualified)

Separate QA-only proposed source; no workflow or execution authorization.
Do not activate before exact four-target provenance terminal success has been
independently verified and frozen in a separate machine-checked run/job
prerequisite. The product pubspec, lock and code remain unchanged.

The current product lock has 77 rows (72 hosted, five Flutter SDK). The
qualified Linux QA lock has 27 hosted rows, of which 20 overlap the product.
Their source, version and hosted content hashes agree exactly. The remaining
seven rows are convert 3.1.2, Drift 2.36.0, file 7.0.1, glob 2.2.0,
native_toolchain_c 0.19.7, process 5.0.6 and sqlite3 3.9.4. This is a
prospective exact 84-row union, not an independently resolved Flutter lock.

## Proposed separate one-use control

* Freeze exact source/base/tree and original product pubspec/lock and the
  prior qualified host QA lock; verify terminal target-provenance job receipt.
* Use hosted Linux x64, exact known Flutter 3.50.1 archive SHA256 and Dart
  3.14.0 version, private scratch/HOME/PUB_CACHE, no shared cache, no token or
  repo credentials in any package command, no app code, no data.
* Prepare a private copy of just the original product pubspec and lock,
  adding only Drift 2.36.0, sqlite3 3.9.4 and the sqlcipher4 hook. Recheck
  frozen source inputs. Run one ordinary `flutter pub get` on the copy,
  never an upgrade or dependency override. A different graph or failure is
  not a reason to loosen a pin.
* In a separate fresh copy/cache verify the exact output lock using
  `flutter pub get --enforce-lockfile`; it must remain byte-identical.
  The proposed `verify_lock.py` accepts only canonical hosted pub.dev rows
  with unique names and exact SHA256/version/source/dependency metadata,
  the five exact existing SDK rows, printable ASCII and exact LF separators
  (no alternate controls), exact original 77 rows and exact seven
  already pinned QA rows. It rejects any other change; checks exact overlay,
  absent overrides, separate non-repository roots and unchanged originals.
  The only returned evidence is fixed labels and final lock SHA256.
* Before qualification, review the actual dependency graph from the pinned
  toolchain, exact package archive SHA256 verification and licenses, minimum
  supported Dart/Flutter and native OS versions; review all new transitive
  source and native hook behavior. Preserve the exact resolved lock in a
  separately reviewed test-only witness, not the product lock. The validator
  alone is not a proof of solver execution, graph reachability, fresh cache
  verification, or source/license review; a separate control must establish
  these. Never print raw solver diagnostics or cache paths. Strict private
  cleanup and absence, no native target execution or build.

A later independently reviewed unsigned Android packaging control requires
this qualified lock and verified SDK36/NDK28.2.13676358/JDK17/AGP9.3.1/
Gradle9.5.0 environment, with exact three ABI input-to-package mapping.
A separate iOS device ARM64 no-codesign hosted macOS/Xcode gate requires
verified exact ARM64 Flutter archive, iPhoneOS SDK and dependency graph,
deployment target 15.0 and exact native input-to-package mapping. Signing/
physical devices, secure key and local-auth, backup/restore, real storage,
reconnect/sync and Scenario E are independent gates. No product change,
package resolution, target build, or release result is claimed here.
