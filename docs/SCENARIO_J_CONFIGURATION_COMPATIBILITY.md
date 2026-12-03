# Scenario J: installed-app configuration compatibility

[Scenario J](PRODUCT_REQUIREMENTS.md#scenario-j--dynamic-configuration-without-app-release)
and [section 8.5](PRODUCT_REQUIREMENTS.md#85-server-driven-application-configuration)
require supported server configuration changes and safe handling of
incompatible versions **without reinstalling or updating Flutter**. This is
a release decision checklist, not a runner, an executed verification or an
approval to change a live school. Keep the gate open until each row below
has evidence on both supported, physically tested release platforms.

## What is established, and what is not

- The [workspace appearance contract](../contracts/openapi/workspace-appearance.yaml)
  returns schema version **1** for an active member of the exact school. It
  supplies only a decorative accent. The
  [Flutter host regressions](../apps/mobile/test/workspace_appearance_test.dart)
  cover compatible appearance, unsupported/malformed or wrong-school
  evidence, school switch and lock/reopen. The base theme is a safe cosmetic
  fallback; it must never become a fallback authorization policy. Public
  school branding also has a separate field-level cosmetic fallback. Neither
  proves a versioned bootstrap for permissions, navigation, dashboards,
  forms or workflows.
- Ordinary Clients CI, loopback signed HTTP or Dart contracts, and
  [callback metadata checks](MOBILE_CALLBACK_METADATA_GATE.md) are useful
  prerequisite evidence. They do not demonstrate installed, signed release
  behavior on a supported Android and iOS device. An image restart,
  database restore preview or generic deployment rollback does not test
  this scenario, either.

## No-start checklist for the authorized release owner

Use only an approved isolated synthetic environment, trusted signed release
artifacts, a separately authorized test operator, fresh synthetic accounts
for two schools and supported physical Android and iOS devices. Use the same
installed release build on each device for the complete sequence: record
its build/version and opaque artifact SHA-256 before and after, and do not
reinstall, sideload another binary, switch to a debug flavor or clear app
data to manufacture recovery. Use the agreed owned HTTPS/OIDC setup. Do
not copy credentials, raw tokens, signing data, user identities or record
contents into the evidence.

1. **Establish supported configuration.** Record exact server revision and
   schema version. Sign in and baseline two separately authorized synthetic
   schools with distinct settings. Document retained or denied actions
   using code/status and redacted observation, not stored record bodies.
2. **Apply a supported change server-side.** For each row below, record
   supported before/after behavior on the same installed binary and the
   independent server authorization result. Do not count a setting that
   appears only on the Web interface or requires a new binary.
3. **Exercise an incompatible version.** Use only an approved synthetic
   fixture capable of presenting an unsupported schema to an already
   authorized test device. Do not relax TLS, signature checks or grants or
   inject anything into a live endpoint. While refreshed, cold-started and
   after switching schools, assert no unknown component, action or cached
   cross-school content is rendered. Where fallback is explicitly approved
   as decorative (for example appearance), require the neutral base theme,
   not a previous school's accent. Unknown or unproved authorization
   stays unavailable; permitted actions must still be independently proved
   by the native read or write authority. If the required versioned surface
   or isolated fixture does not exist, mark the row **blocked**, not passed.
4. **Restore via an authorized configuration path.** Restore the reviewed
   compatible configuration and verify fresh readback and refreshed
   clients on the same binaries. Verify revoked permissions are still
   denied and records were not altered implicitly by fallback or recovery.
   A fixture merely returning a supported schema again proves client
   recovery only; record separate evidence of an actual versioned product
   rollback when that capability exists. Do not roll back the database,
   OCI image or application binary to cover a missing configuration path.

| Required row | Minimum visible/authority evidence |
| --- | --- |
| School theme | Fresh exact-school published appearance under supported version; neutral decoration under unsupported version; no other school's appearance or grant on switch or lock. |
| Already implemented module | Same binary reflects enable/disable when capability refreshes; native denies disabled-module actions and existing records remain intact. |
| Dashboard layout | Approved allowlisted layout changes on-device; unknown layout cannot mount unrecognized or extra privileged controls. |
| Supported dynamic form | Installed UI binds the exact supported published schema; an incompatible or stale form cannot quietly substitute fields or submit. |
| Custom role | Updated actions are constrained by tenant, school and resource grants; an unknown role or stale removed grant does not authorize a protected request. |
| Approval workflow | Supported authorized workflow change takes effect and preserves historical decisions; unavailable or incompatible config cannot approve, skip or silently widen a step. |
| Fallback and restoration | Compatible → incompatible → compatible tested across school switches and signed release app lifecycle, no privilege/stale data leak, before/after artifact SHA-256 identical per platform. |

For each observation record the reviewed Git SHA, exact backend/config
revision or synthetic fixture fingerprint, platform/build/device and OS,
redacted case/time/result, and runner evidence reference. Keep missing,
failed and unsupported rows explicit. Run no workflow, release or
deployment solely because this checklist was read.
