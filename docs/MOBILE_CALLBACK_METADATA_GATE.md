# Mobile callback metadata and physical privacy gate

This preflight covers the debug-only callback policy reviewed at
`14ee4f6bc59dd4e3e0d2098fa6dea598fd3af08d`. Its tests use synthetic metadata.
The hosted Android and iOS results below are packaged metadata evidence only.
No simulator app was launched and no physical device was checked. Do not use
this preflight as evidence that release sign-in works.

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

## Hosted Android packaging evidence

[Hosted run 46388534717](https://github.com/ankitraj6767/Eduverse/actions/runs/46388534717)
passed at commit `1de917bfe0cb27d72bc427bbb9ebe46eafbe91b4`. It built
Android ARM64 debug, profile and release APKs and passed their actual merged
manifests, extracted by Android SDK `apkanalyzer`, through the callback checker.
The debug callback was present only in debug; profile and release did not
register it. This was a disposable hosted packaging check: build files were
removed and nothing was uploaded. It did not verify production signing,
installed-device behavior, iOS packaging, HTTPS callback ownership or
task-switcher privacy.

## Hosted iOS packaging evidence

[Hosted run 46396407795](https://github.com/ankitraj6767/Eduverse/actions/runs/46396407795)
passed at commit `5b7fd3e3b760b304bfe586600a5254f7d213105e`. The macOS ARM64
runner built a debug app for the simulator SDK and an unsigned release app
for the iPhone SDK. Their actual bundled `Runner.app/Info.plist` files
passed the SDK and callback metadata checks: the development URL scheme was
present in debug and absent in release. Build files were removed and nothing
was uploaded. This run did not cover iOS profile, app launch, physical-device
behavior, native signing, verified HTTPS callbacks, or release sign-in.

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


## Offline proposed release callback inputs

The helper below accepts a deliberately narrow dedicated HTTPS callback-host
shape. It does not enable the release workspace, inspect packages, contact an
identity provider, publish association files or verify signing, TLS, DNS
ownership, live OIDC behavior, operating-system association or any device.
Keep private release sign-in disabled until those gates pass.

Collect the two approved public association **bodies**, plus a redacted
projection of an independently reviewed separate release OIDC public client,
into local files outside the checkout. Do not pass a raw realm export or any
secret/token. Record independently where each public file came from; the
helper cannot verify its origin or whether it was served at the expected path.
Use a separately verified release certificate SHA-256 fingerprint, iOS
application identifier prefix, exact owned callback URL and reviewed
non-debug client identifier as expected inputs. The validator permits only
one Android package/certificate statement and one iOS app/path component.
Multiple certificates, application IDs, paths, additional relations or
provider settings need separate review rather than broadening this template.

```sh
python3 -B apps/mobile/qa/release_callback_inputs.py \
  --callback "$reviewed_callback_url" \
  --android-fingerprint "$reviewed_release_certificate_sha256" \
  --ios-application-prefix "$reviewed_application_prefix" \
  --client-id "$reviewed_release_client_id" \
  --assetlinks "$reviewed_assetlinks_body" \
  --aasa "$reviewed_aasa_body" \
  --oidc-projection "$redacted_reviewed_client_json"
```

The JSON projection is intentionally exact: client identifier, protocol,
enabled/public-client/standard-flow/implicit-flow/direct-grant/service-account
booleans, exact redirect URI list, only the S256 PKCE and post-logout redirect
attributes, and the API access-token audience mapper's protocol, mapper type
and config. The source-only synthetic tests in `apps/mobile/qa/test_native_packaging.py`
contain the accepted shape and rejection cases. A passing check does not
qualify omitted provider controls. Android's verified installed intent filter
must independently restrict the path; Digital Asset Links alone does not
restrict all Android versions to that one path. iOS needs verified signed
entitlements and actual Universal Link callback handling. Obtain physical
device proof for login, cancelled/wrong callback, refresh, sign-out and
revocation before changing the current debug-only policy.
