# QA-only static SQLCipher mobile native artifact geometry (not qualified)

The exact earlier target provenance gate (run 51779708026/job 160076055451,
source d453ded91f30bdbff2875c3269388f317eeafbda/tree
446d7feb7d75c4773f4ba094b37735f72356d3c6, trigger
dfbbcc06fb688ab92dddbcd771ea22c065f6f177, actual
69a655f4144a5b4688ac829c0776dcbba3cd3ddf) established the four public
sqlite3-3.9.4 SQLCipher4 binary digests, target header identities and
signed upstream SLSA/CycloneDX predicates. Android binary SBOM links
SQLCipher4 plus OpenSSL; the iOS device link is SQLCipher4 only.

The separate public archive V5 gate (run 51818853537/job 160200827869,
selected source 404a72c3dc7a53bb3b68b5758f8df6ae94dbd792/tree
cad69ee5d03380bf0a267c8579f6473e0e66031e, trigger
92cea91926511f7c27593046c1a7979c4094f61d, actual
2179c8235349dbb1743bb08a606d0462d672d53e) authenticated all 79 exact
public hosted archives from the retained disposable lock and bounded
metadata, with private scratch cleanup. Its aggregate metadata digest is
1e767d0ab71e76a297dffcd18f63f94f428f7e18d702cfaeda6de6d42181d800.
Neither qualifies an actual dependency graph, legal approval, native
loader behavior, build, package, installed device, or Scenario E.

## Additional isolated prerequisite

On Linux, after exact SHA-256 matches for each unchanged previously
attested binary, inspect only bounded binary geometry. No native library
is loaded or executed; no package solver, hook, SDK, build, app source copy
or repackaging is performed. Use no actual user data or key.

- ELF 32-bit ARM and ELF 64-bit AArch64/x86_64: exact little-endian
  ET_DYN class/machine, header/table geometry, finite program-header
  count, file/memory ranges and overflow refusal. PT_LOAD file <=
  memory size, nonempty memory, finite known flags, nonoverlapping
  occupied spans, file and virtual congruence, power-of-two alignment,
  header coverage and an executable file-backed segment. For the two
  64-bit ABIs require >=16 KiB segment alignment and 16 KiB file/virtual
  congruence; the 32-bit ARM prerequisite is separately only 4 KiB.
  This is a static loader-segment geometry check, not symbol or API
  availability, ZIP alignment, RELRO layout, actual 16 KiB runtime
  behavior or a claim that all APK libraries meet release requirements.
- iOS: thin little-endian generic arm64 MH_DYLIB; bounded 64-bit
  segments and sections with file/memory/relocation spans, unambiguous
  occupied ranges and executable mapped headers; exactly one device
  LC_BUILD_VERSION, minimum version with positive major <= existing product
  deployment target 15.0 and SDK positive major >= minimum. Refuse simulator,
  legacy alternate minimum-version commands, arm64e-only subtype,
  malformed sizes, duplicate version and unknown geometry. This does
  not verify OS symbol availability, signed code, install names,
  dependency linkage, Xcode build or actual device compatibility.
- No broad binary parser claim: non-load ELF headers and non-geometry
  Mach-O commands are not semantically interpreted beyond bounded
  declared file/memory or command framing. Unsupported/uncertain
  geometry, hash discrepancy or absent asset must fail closed. The occupied-
  span no-overlap rule intentionally refuses ambiguous layouts conservatively;
  a refusal is not a determination of general ELF/Mach-O format validity. Do not
  rebuild, substitute, dynamically probe or change the target policy.

The original mobile pubspec/lock and exact unchanged Android app build,
settings, wrapper and iOS project files are pinned, never modified.
The product Android SDK/NDK bounds are inherited from the reviewed Flutter
toolchain; this witness does not resolve or verify these platform packages.

Synthetic Python fixtures cover the three ELF ABI headers, incorrect
class/machine/endian/type, truncated or overflowing table, invalid count
and entry size, segment size/overlap/congruence/alignment, Android64 4 KiB
refusal, exact iOS device version and segment/section readback, malformed
load commands, simulator, legacy/duplicate/high minimum, invalid SDK,
truncation, file/VM/section bounds, and exact compressed-free binary hash
before parser entry. These tests do not use actual binary bytes.

## Separate one-use gate not installed here

Require terminal successful attempt1 exact prior target and archive
run/job identities and all eight steps, exact retained source/control/
trigger/actual ancestry/pins, frozen original product and platform pins,
clean detached hosted checkout, no credentials in pure verification, and
only the four exact public release URLs/digests downloaded into a private
isolated bounded scratch directory. No native binary execution. Report
only fixed per-target labels and cleanup success prior to any final
qualification marker. Do not print raw binary, paths, identifiers from
contents or diagnostics. The static parser alone does not prove execution,
a prior receipt, scratch cleanup or actual artifact suitability.

Remaining separate gates: actual locked graph and legal source/notice
review; reviewed Android SDK/NDK/JDK Gradle and unsigned packaging with
precise input-to-package transform and APK/AAB 16 KiB alignment; iOS
macOS/Xcode no-codesign packaging; secure CI signing; physical supported
Android/iOS devices with OS key/auth/expiry, backup/restore, encrypted
persistence and crash/reconnect acceptance. No product feature activation,
database, key, offline access, graph, legal approval, device or release
claim follows from this static geometry prerequisite.

References: Android Developers
https://developer.android.com/guide/practices/page-sizes
and Apple deployment target guidance
https://developer.apple.com/documentation/xcode/running-code-on-a-specific-version.
