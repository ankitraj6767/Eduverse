# QA-only mobile dependency graph and public archive metadata witness

The exact disposable lock resolution succeeded at run 51786695990/job
160098362513, selected source 4011286ba726fc323850af43815f64328ad9d576,
tree 5ca4e31d3a5208fac66a9cc3c4d91fe782119a13, trigger
ff46abe61afcf7aa48653d0ac93b022dbd80bcdd. The fixed output SHA-256 is
08dec7102ad2ea4ea9a8f7f6d08080ae4ce7f212d93f8d01d1939034033f219b.
The retained QA-only lock is reconstructed from the exact original 77 rows
and seven qualified host rows, sorted canonically; its 19,298 bytes match
the actual independently observed digest. It is not the product lock.

This source has no workflow, network access, install, build, package hook,
native loading, or product dependency activation. The separate future control
must machine-verify attempt1 exact successful prior run/job and all eight
actual steps plus the selected source/control/trigger/actual pins, frozen
product inputs, exact retained lock SHA and exact current validator source.

Future narrow control requirements:

* Download only the 79 exact public pub.dev archive URLs, derived from
  the frozen names/versions, HTTPS-only with no tokens, bounded downloads
  and private scratch. The archive validator authenticates exact compressed
  SHA256 before bounded decompression and metadata reading. Strict POSIX ustar framing: canonical raw directory/path spelling, exact
  valid headers, checksums, zero padding,
  end-of-archive and zero tail. No extensions, sparse members, concatenated
  archive, extraction, symlinks, traversal, scripts or hooks. Unsupported
  archive encoding is a refusal, not a reason to reinterpret bytes.
* Verify unique names/versions, actual pubspec hash, root and nested
  license/copyright/notice filename+hash inventory and possible native hook
  paths. Review actual license text separately from verified archive bytes;
  do not infer SPDX from filenames or assert a sole applicable license.
* Obtain exact graph JSON only from separately reviewed pinned Flutter
  3.50.1/Dart3.14.0 toolchain in an isolated dependency-copy lock replay.
  Before invocation confirm exact package config/cache and lock, no build
  or native assets invocation, no package scripts or solve changes, no
  credentials, fresh cache and `--enforce-lockfile` replay. Reprove lock
  bytes after graph command. If the tool attempts resolution or executes
  hooks, stop; do not substitute an invented graph. The validator checks
  exact 84 locked rows plus root, kinds/sources/versions, unique closed
  dependencies and reachability. It does not invoke the graph command.
* Capture bounded metadata privately for review; no raw package bodies,
  source paths outside the archive, credentials or data in logs. Review
  actual new transitive source/hook paths, platform and SDK constraints,
  direct/dev/runtime graph, all shipped license/notice obligations. On
  unexpected archive/graph shape, fail closed and review exact evidence.

Technical inventory is not legal interpretation, compatibility approval, or
permission to distribute. Obtain qualified legal/owner approval for notices,
attribution, source-disclosure/copying terms and SQLCipher/OpenSSL distribution
obligations where applicable. The mobile provenance gate proved Android
SQLCipher4+OpenSSL and iOS SQLCipher4-only linked SBOM evidence; no Apple
OpenSSL binary link is inferred. Platform packaging, secure keys/local auth,
physical signed device, backup/restore, actual encrypted persistence and sync
remain separate gates. No actual graph/archive verification has been run by
this source.

## Diagnostic-only retry

The first archive-only hosted attempt 51800381538/job160141972300 verified
its prior lock receipt, frozen inputs and synthetic validator tests; it then
refused metadata for fixed sorted index 1 after download and compressed hash.
Scratch cleanup succeeded. No archive qualification or underlying cause is
claimed. This diagnostic retry adds a finite refusal category to the same
strict predicates and decoder failure paths, with no changed accepted archive
format, metadata semantics, package execution, raw member/license output or
graph invocation. An unclassified error remains a refusal.

## Plain GNU header-format compatibility candidate

The second diagnostic-only hosted attempt 51810201748/job160173194754
verified compressed hash and refused fixed index 1 with TAR_MAGIC. That
category does not establish which actual magic was present. This candidate
recognizes the exact documented plain GNU ustar magic (in addition to the
existing POSIX magic), only for regular files/directories with the entire
GNU additional header area zero. GNU extra fields overlap POSIX prefix fields;
never reinterpret them as a pathname. Other magic, GNU sparse/longname/link,
PAX, multivolume and nonzero GNU extension bytes remain refused. Existing
checksum, numeric, canonical path, padding, end framing, tarfile identity,
bounded metadata, exact hash and lock requirements remain. Synthetic GNU
positive and matching-checksum/hash negative fixtures add evidence only,
not actual hosted qualification.

Format references: GNU tar manual Appendix E (https://www.gnu.org/software/tar/manual/tar.html#Standard),
CPython tarfile source (https://github.com/python/cpython/blob/3.12/Lib/tarfile.py).

## Exact observed noncanonical version compatibility candidate

The third hosted archive attempt also refused fixed index 1 TAR_MAGIC. A
separate read-only fetch of the exact public first pinned archive, with
compressed SHA-256 verified and bounded complete single gzip decoding, showed
only the eight header identifier bytes 7573746172003020, regular first type,
and valid unsigned header checksum. This is the exact USTAR magic plus
ASCII zero-and-space version, not canonical POSIX or GNU and not attributed
to a particular producer. Direct no-proxy network was unavailable; the
managed network path was used without redirects. No archive member names,
license contents, extraction, or execution were used for this evidence.

The only added compatibility literal is this observed eight-byte identifier,
with POSIX prefix interpretation and mandatory zero 12-byte trailer. Every
existing framing, type, path, checksum, size, padding, end, compressed hash,
metadata identity and tarfile cross-match requirement remains in force.
CPython TarInfo.frombuf parses the fixed fields independently of the version;
libarchive dispatches GNU exact magic separately and otherwise USTAR magic
to the USTAR reader. This is compatibility evidence, not a standards claim.
Dart tar strict mode rejects a space version; current archive writer emits
canonical 00. Synthetic reconstructed headers test the exact identifier and
prefix/regular/directory readback; unsupported versions, unsafe prefix and
extension types/trailer remain refused.

References: https://github.com/python/cpython/blob/3.12/Lib/tarfile.py and
https://github.com/libarchive/libarchive/blob/master/libarchive/archive_read_support_format_tar.c
(USTAR dispatch), https://github.com/simolus3/tar/blob/main/lib/src/header.dart
(strict version validation), https://github.com/brendan-duncan/archive/blob/main/lib/src/codecs/tar/tar_file.dart
(canonical writer). No actual all-archive qualification or graph/approval claim.

## Authenticated longname and exact identity comment compatibility candidate

The V4 hosted witness refused fixed index 13 TAR_TYPE after the earlier
headers passed. A bounded, hash-authenticated local sweep of all 79 public
archives (three transient download refusals passed on one retry) found 72
metadata passes and seven strict refusals: six exact type L archives at
indices 13,23,24,35,49,63; one PUBSPEC_IDENTITY at 33, whose actual version
was the exact expected scalar followed by an inline comment. No other
categories were observed. Separate authenticated aggregate probes established
21 L records across those six archives, every observed noncanonical 0-space
magic, canonical longname marker, no link/prefix/extra fields, full ASCII
canonical path, seven lengths exactly 100 and fourteen >100 and <=1024,
no in-size NUL, nonempty zero padding, immediately followed by one plain
record with exact first 99 effective bytes and NUL in its name field, no
prefix, 19 regular and two directory, no effective trailing slash. All
mode/uid/gid/mtime fields were octal and mode bounded. No raw path or legal
text was emitted. CPython's GNU longname handling reads padded blocks before
NUL termination, so a nonempty all-zero padding gives the exact observed
length-delimited path. This is a pinned evidence-based compatibility subset,
not general GNU extension support or a standard/producer attribution.

Only the observed L form and exact expected scalar + ASCII-space/comment
are admitted. A pending L must be immediately followed by its matching
plain record; no chains, other extensions, links, extraction, execution,
raw-path metadata output, path aliases or ambiguous truncation. All prior
bounds, checksums, padding, tail, hash and tarfile identity remain.
Synthetic cases exercise observed 100/>100 regular+directory and strict
refusals. Local tests/sweeps are diagnostic, never hosted qualification,
actual graph, product adoption or legal approval.
