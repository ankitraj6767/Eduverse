# Offline mobile artifact version preflight

Run this optional check with Python 3 on a Unix host supporting `O_NOFOLLOW`.
Provide the intended build name (three numeric parts) and positive decimal build
code from the approved build invocation. Provide exactly one existing local
metadata file from the specific artifact under review:

- Android: the printable merged manifest from the final single APK
  (`apkanalyzer manifest print`). Do not use source XML, an App Bundle, a Play
  split, or treat split arithmetic as equivalent. The check rejects explicit
  split metadata and never calculates or adjusts a version code.
- iOS: the final built `Runner.app/Info.plist` (XML or binary), not a source
  plist or Flutter framework plist.

```sh
python3 -I -B apps/mobile/qa/check_artifact_version.py \
  --platform android --build-name 0.1.0 --build-code 1 /path/to/manifest.xml
python3 -I -B apps/mobile/qa/check_artifact_version.py \
  --platform ios --build-name 0.1.0 --build-code 1 /path/to/Runner.app/Info.plist
```

Version values in the examples are illustrative. An absent, different, or
unexpanded value fails. The check compares the Eduverse package or bundle
identifier and the two supplied version fields. It does not discover files, build
or extract artifacts, connect to a network, or upload anything.

A pass is **not** proof of metadata provenance, a signature, a compatible device
install, a callback registration, or store eligibility. Keep the metadata
associated with its exact artifact through the existing release procedure.
This preflight is independent of and does not replace any protected callback,
signing, device, or release gate.

Run the synthetic tests separately:

```sh
python3 -B -m unittest discover -s apps/mobile/qa -p test_artifact_version.py
```
