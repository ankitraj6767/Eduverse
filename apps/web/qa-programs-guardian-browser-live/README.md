# Proposed independent signed Programs guardian browser rehearsal

This is a new, opt-in **disposable synthetic** acceptance harness. It is not the historical canonical live suite, not an ordinary candidate Web lane, and not a production deployment or a completed test. Review the exact candidate source, pinned images and launcher before execution. Do not add its protected runner/config/fixture paths to an ordinary source manifest.

## Approved runner only

Use a dedicated non-root Linux runner with Java 21, Maven 3.9+, Node 24, Docker Compose v2 and a local Unix-socket Docker Engine at least 28. The normal repository Chromium sandbox dependencies and pinned Playwright 1.65.1 browser must be supportable by that runner. No remote browser, reused/shared PostgreSQL/Keycloak, deployment environment, production data, real users, or external communications.

On the **clean, exact reviewed checkout**:

```sh
EDUVERSE_PROGRAMS_SIGNED_BROWSER=1 \
EDUVERSE_PROGRAMS_APPROVED_SHA=<reviewed-full-40-character-commit> \
bash scripts/qa/run-signed-programs-browser.sh
```

The approval SHA must match the checked-out commit. The launcher archives that commit privately, not uncommitted files or local `.env`; builds the archive using the existing Maven POM/npm lockfile; installs the Playwright-pinned Chromium into private scratch; validates fixed local Compose topology and exact PostgreSQL 17.12/Keycloak 26.8.2 image tags; refuses occupied loopback ports. It provisions only fresh random disposable credentials, uses the existing **identity-only** Keycloak fixture branch (no synthetic JWT signing matrix), then adds the unchanged verified admissions-guardian test identity. The application runs on loopback with the separate non-RLS-bypass `edu_app` role, and owner setup/audit run separately as `edu_migrate`.

No password, one-time admission code, bearer token, cookie, private HTML, SQL row, browser log, Playwright trace, screenshot, or video is published. Only safe exact-case/count diagnostics and a fixed SQL owner outcome are emitted. Teardown of the new Compose project, volumes, subprocesses and private scratch is mandatory; a teardown failure makes the launcher fail and the entire runner must be isolated. Do not point this harness at an existing canonical stack, even a local one.

## What this test actually proves, if green

- Two distinct synthetic schools each have one exact published Programs revision and a different later private immutable draft. The owner seeds the public projection directly (this is **not** publication-workflow proof; separate native tests prove mutation behavior).
- Anonymous visitors follow each school's real public Programs link, see only the published title/items and never private draft or linked-child text in the response.
- A real Keycloak registrar signs in, issues one scoped invitation through the real web UI; a separate verified guardian signs in with real Keycloak, is initially a non-member, redeems the one-time code for one known Cedar child, and can see only that linked child.
- The **same signed guardian session** opens each Cedar and Willow public Programs page (both intentionally public), reads the exact same content as the anonymous browser, and cannot open either private draft/publication view, the other school’s child workspace, or the unlinked peer's private record.
- The registrar explicitly revokes only the exact relationship using the existing UI. A fresh guardian read retains the Cedar membership but sees no linked child. Both public Programs pages remain unchanged. This is link access, not legal-custody or consent verification.
- The separate owner audit requires unchanged school branding, modules, catalogue, four draft revisions/two publication pointers, roles and student rows; exactly one redeemed invitation, one terminal revoked relationship, a current guardian membership in Cedar only, no new role, and exactly the four expected invitation/redeem/link/revoke audit events at exact actor/school/resource.

The suite uses real Spring security/JWT validation, PostgreSQL RLS, Next production BFF/OIDC, and pinned sandboxed Chromium. It has its own one-case report checker; the existing canonical four-case report identity, immutable runner/pins, test directories and historical workflows are untouched.

A green ordinary mock Web run or injected-claims test does **not** count as this proof. The proposal requires independent source/host review and actual signed execution before it can be claimed. It does not prove publication workflow, provisioning at scale, full three-school Scenario A, mobile release authentication, production legal compliance or regulatory readiness.
