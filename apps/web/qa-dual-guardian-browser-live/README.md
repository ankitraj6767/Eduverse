# Two genuine guardians, isolated school access (proposal)

Independent synthetic browser acceptance for the private-workspace gap in
Scenario A. This is not a complete Scenario A, real user provisioning,
production deployment, payment, provider, mobile or physical-device proof.

On a separately reviewed disposable non-root Linux host, use the exact
approved clean commit, local Unix Docker engine 28+, Compose, Java 21,
Node 24, Maven and pinned sandboxed Chromium, with ports 5432/8080/8081/3000
unoccupied. The new test uses the genuine same-stack Keycloak/Spring
identity and PostgreSQL records, and Next production BFF. It does not
use injected claims or mock API. The owner fixture seeds two prelinked
synthetic guardian accounts; this is a relationship revocation and
isolation test, not proof of initial invitation/redemption or role removal.

The existing signed Programs and historical canonical test files,
runners, fixtures, exact case/report checks and all guard/pin files stay
unchanged. Do not invoke this candidate via their lanes or alter any
ordinary candidate allowlist. Independent source/control/run approval
is required before executing on an approved disposable host.

The launcher archives only the approved clean commit, uses a fresh
private workspace, local loopback services and credentials, does not
inherit an application environment, prints only fixed status categories,
and requires exact one-case report (zero skip/flaky/retry) and exact owner
snapshot/audit proof. It tears down volumes and private scratch even on
failure. No logs, browser credentials, artifacts or raw owner data are
uploaded. Any setup/test/audit/teardown failure blocks proof.

After separate review, explicitly opt in with the exact checked-out
commit SHA:

```sh
EDUVERSE_DUAL_GUARDIAN_SIGNED_BROWSER=1 \
EDUVERSE_DUAL_GUARDIAN_APPROVED_SHA=<reviewed-full-sha> \
  bash scripts/qa/run-signed-dual-guardian-browser.sh
```

The test signs in two distinct verified synthetic guardian identities
independently in separate browser contexts and the Cedar registrar in a
third. Each guardian sees only their own school in the chooser, exact
private workspace accent and one linked learner, with both unlinked
peers and other school's learner absent from rendered/response text.
Direct foreign workspace and roster routes require exact private 404
with no-store. Both public school homes remain available. The registrar
explicitly revokes only the existing Cedar relationship once, with
fresh readback. Existing guardian sessions then prove Cedar's membership
continues but its linked roster is empty, while Willow's same linked
learner and brand remain. The owner verifies exact seeded school/role/
membership/module/invitation/learner/relationship fields unchanged except
Cedar revoked_at, Willow active, and exactly one correctly attributed
revocation audit. No new membership role or grant is assigned to either
guardian. No assertion of full database immutability or production safety
is made.

The previously qualified Programs launcher is the isolation pattern,
including private npm config paths, narrowly readable non-secret bind
sources, phase-specific readiness and strict exact browser report. This
new proposal has not been executed on a hosted real stack.
