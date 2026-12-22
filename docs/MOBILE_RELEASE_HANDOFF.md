# Mobile release handoff

Use this checklist for the January deployment window or any subsequent
release. It indexes the existing gates; it does not activate a feature or
certify a release. Use only a dedicated synthetic school and disposable
accounts for acceptance. The owner of the deployment must approve the
release environment, public origin, signing and provider configuration.

## Decide exactly what is being released

| Evidence | What it proves | What it does not prove |
| --- | --- | --- |
| [Selected Flutter candidate gate](CANDIDATE_VALIDATION.md) | Clean analysis and the actual host/widget suite at the reviewed candidate commit and tree. Record the green run and exact source published on main. | Native app installation, OS privacy, browser OAuth, production API or store submission. |
| [Signed host applicant-status test](../apps/mobile/qa/SIGNED_APPLICANT_STATUS.md) | One real signed read-only applicant-status scenario against disposable Keycloak and PostgreSQL; owner audit and cleanup. | Broad signed mobile feature coverage, installed-device OAuth or device storage. |
| [Signed host staff admission case test](../apps/mobile/qa/SIGNED_STAFF_ADMISSION_CASE.md) | Separate [hosted run 51171178535, job 158041121937](https://github.com/ankitraj6767/Eduverse/actions/runs/51171178535/job/158041121937): one unskipped genuine signed **read-only** staff admission case scenario, unchanged protected-data owner audit and scoped cleanup. Source on main at `85dc4f9e50ed3635125f60698573208a2cfb8a9a`. | Device OAuth, secure storage, all admission lifecycle actions, other signed mobile journeys or deployment. |
| [Historical packaged callback checks](MOBILE_CALLBACK_METADATA_GATE.md) | ARM64 Android debug/profile/release merged manifests and iOS debug simulator/unsigned release bundled plist; development scheme absent where required. | Current release artifact identity/signature, app launch, production association or physical-device behavior. |
| [Physical privacy and callback acceptance](MOBILE_CALLBACK_METADATA_GATE.md#distinct-physical-privacy-acceptance) | Only after actual installed-artifact and supported-device evidence is recorded. | Offline attendance, provider delivery or store rollout. |
| [Offline attendance prerequisites and hardware checks](OFFLINE_ATTENDANCE_DEVICE_GATES.md) | A separate proposed gate for device-bound persistent drafts and restart/recovery. | The current host model or online reviewed attendance does not activate offline mode. |

Independent reviewed fee-plan and admission stage Flutter gates passed 2,277
and 2,279 host tests respectively, with clean analysis. Each count applies
only to its selected candidate; they are not additive or a claim that a
later candidate passed. School-wide notice withdrawal and native exam
qualification remain separate from these results. Review the actual run
and main source tree again at release freeze.

A green source build is not a deployment. A public profile screen does not
grant access to a private school. Native private-workspace sign-in is currently enabled only for debug
builds: keep private release access disabled until the callback and
physical gates have passed and the revised release policy is explicitly
reviewed. Do not register the debug callback in profile/release to get
around a sign-in problem.

## Operator sequence

1. **Freeze candidate.** Record the exact main commit/tree, pinned Flutter
   SDK and lockfile, successful API/Web/Flutter run links and applicable
   signed synthetic scenarios. Check the intended API base URL and public
   origin are deployment-owned HTTPS; no broad cleartext exception. Do not
   use current green counts as proof of a different artifact or commit.
2. **Choose signing and distribution.** Determine whether the requested
   Android/iOS artifact is a private test build or a production store build.
   Owner supplies the approved package/bundle identity, Android release
   signing certificate fingerprint, iOS application identifier prefix,
   and access to approved signing and distribution services. Retain no
   signing secret or credentials in Git, chat, or test artifacts.
   Build the frozen source and record actual file digest/signature for each
   supported release variant; inspect merged packaged metadata using
   [the preflight](MOBILE_CALLBACK_METADATA_GATE.md#offline-packaging-preflight).
3. **Release authentication approval** (private workspace only). Review
   the exact owned HTTPS callback host/path, separate public OIDC client
   with S256 PKCE and intended audience, public Android assetlinks and
   iOS AASA statements, and signed app-link/universal-link entitlements.
   Use the [offline proposed callback input validator](MOBILE_CALLBACK_METADATA_GATE.md#offline-proposed-release-callback-inputs)
   on separately reviewed local redacted inputs; it is not online verification.
   The deployment owner must establish hosting/DNS/TLS, served association
   files, correct OS verified association, installed callback path and
   signing ownership separately. Stop if any of those is missing.
4. **Install actual signed artifact.** On supported real Android and iOS
   hardware record clean installation, app launch, public profile and
   configured API reachability. Separately test authorized private login,
   expected callback, wrong-path callback refusal, cancellation, refresh,
   revoked/signed-out denial, release profile switching and re-lock.
   Exercise physical task-switcher/background/lock and foreground privacy
   as specified in the callback gate. Android screenshot checks and iOS
   scene snapshots are distinct: do not claim arbitrary iOS screenshot
   blocking. Check secure session storage, restart, sign-out and stale
   callbacks with synthetic data, not secrets.
5. **Online vs offline.** Verify loss of network and reconnect remain
   fail-closed for protected reads and any ambiguous reviewed writes;
   check recovery through the matching exact read-only route where
   implemented. Do not retry or automatically issue a replacement mutation.
   Offline attendance remains disabled unless its dedicated persistence,
   trusted clock, backup/restore, crash, replay, secure-key and physical
   device evidence has independently qualified. A device restart test of
   online sign-in is not that offline gate.
6. **Deployment and provider scope.** Verify only the approved staging
   deployment with synthetic data first. Keep production notification,
   payment, storage and other unapproved provider features disabled; a
   recorded notice or published schedule is not delivery. Any provider
   enablement, notification permission/consent, device-token lifecycle,
   billing or legal/privacy policy needs its own approved test and
   deployment gate. Do not infer push, SMS or email delivery from a widget
   result or install.
7. **Release decision.** Record artifact/version, target, environment,
   supported devices, gate evidence, owner acceptance and rollback/hold
   decision. Release only the explicitly qualified scope. If private
   sign-in, a device configuration, offline or provider gate is blocked,
   leave that scope disabled and record the precise dependency. Keep
   prior known-good artifacts and independently approved deployment/data
   recovery procedures; do not assume database rollback is automatic.
   Use [release gates](RELEASE_GATES.md) and [testing](TESTING.md) for the
   underlying API, browser, isolation and restore acceptance.

## Evidence record (one row per artifact and device configuration)

| Commit and artifact digest | Build mode and verified signature | Device / OS | Exact callback and association | Physical privacy / secure session / restart | Network loss and read-only uncertainty recovery | Optional offline or provider gate | Decision / blocker / evidence link |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Not yet recorded | Not yet recorded | Not yet recorded | Not yet recorded | Not yet recorded | Not yet recorded | Disabled unless separately qualified | Hold unqualified scope |

Use only redacted pass/fail/blocked results, test identifiers and links.
Do not collect token files, JWTs, signing keys, private screenshots,
production student data, or raw diagnostic bundles as release evidence.
