# Mobile callback metadata and physical privacy gate

This preflight covers the debug-only callback policy reviewed at
`14ee4f6bc59dd4e3e0d2098fa6dea598fd3af08d`. Its tests use synthetic metadata.
No packaged artifact or physical device has been checked with it yet. Do not
use this preflight as evidence that release sign-in works.

## Offline packaging preflight

On a separately approved runner, keep the source commit, build mode, original
APK/app digest, signing evidence, and the extracted metadata from the **same
artifact** together. Use the Android SDK's `apkanalyzer manifest print` on the
actual APK; on iOS hand the checker the packaged main `.app/Info.plist` (not the
repository plist, entitlements, or a plug-in bundle). An extracted package
identity merely checks that the file has the expected identity field; the host
preflight cannot prove its origin or code signature. No services are needed
for the checker itself.

```sh
apkanalyzer manifest print "$apk" > merged-manifest.xml
python3 scripts/check_mobile_callback_metadata.py --platform android \
  --variant "$reviewed_build_mode" merged-manifest.xml
python3 scripts/check_mobile_callback_metadata.py --platform ios \
  --variant "$reviewed_build_mode" "$app/Info.plist"
```

Repeat independently for debug, profile and release. Today only debug has
`com.eduverse.mobile`; debug Android must declare the exported AppAuth receiver
with its VIEW/DEFAULT/BROWSABLE scheme filter. Profile/release must not include
the receiver, an alias targeting it, or any activity handling that debug scheme.
Flutter's Android profile mode may inherit the debuggable flag from Gradle's
debug build type. This does not allow the callback in profile. Android release
must also be nondebuggable. Profile/release iOS must not register the debug
scheme. If ownership or
configuration deliberately changes, review the real policy before updating this
check. It does not prove that the OS resolves the intended universal/app link,
that the OAuth callback path works, or that HTTPS association files, package
signatures, entitlement ownership, PKCE handling or production sign-in exist.

## Distinct physical privacy acceptance

Use approved signed artifacts and a dedicated synthetic school, never a real
learner or personal account. For each supported Android version include one
device below API 33 (FLAG_SECURE fallback) if supported, and API 33+ (recents
suppression as well); test iOS supported devices separately. Use a conspicuous
**synthetic** private marker and a different public marker. Verify no private
frame in OS task switcher during rapid app switching, lock/screen-off and an
interrupted browser handoff. On resume with held authorization, the workspace
must stay masked; after a revoked scope, cancel, logout or failed recheck it
must not reveal or reopen the old marker. Then confirm public screen remains
usable and a still-authorized normal resume can reveal the current marker only.

Android while private is armed must exercise OS screenshot and task-switcher
protection separately. iOS currently uses a scene-scoped cover for lifecycle
snapshots; do **not** claim arbitrary foreground screenshot blocking. For
production callback acceptance, separately verify the exact approved HTTPS
host/path with the actual installed artifact and OS association, normal
browser sign-in, wrong URL denial and cancellation. A mock Flutter channel,
plist check or hosted signed Dart proof cannot pass these physical gates.
Retain only redacted pass/fail/blocked and artifact identifiers; do not capture
tokens or data.

Source anchors: current Android Gradle `128f5bc5`, profile/release manifest overlay
`4ab0b6d7`, iOS project `48d5c0bf`, debug plist `7384ff04`, normal plist
`a7733cad`, Android capture `65869628`, iOS scene cover `18953866` and
Dart debug-mode configuration entry `9ffbc484` (Git blob prefixes).
