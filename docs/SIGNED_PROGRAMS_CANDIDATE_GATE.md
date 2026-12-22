# One-case hosted signed Programs candidate validation (proposal)

This is a new, independent **source-only** validation proposal. It does not
modify or broaden the ordinary candidate guard, historical signed acceptance
runners, their pins, fixture identities, report expectations or existing
workflow permissions. Its sole purpose is to exercise the separately
reviewed six new signed Programs guardian test files before publishing them
on main. No production credentials, real records, deployment or provider.

## Publication and request sequence

1. Independently review this control workflow and verifier (including
   synthetic local Git tests), the six exact candidate blobs and corrected
   owner SQL. Publish the reviewed control as a standalone main commit only
   after that review. No manifest is submitted at this step.
2. Create an **unreferenced one-parent** candidate from current trusted
   main with exactly the six new mode 100644 blobs pinned in
   `scripts/qa/signed_programs_candidate.py`. No existing source changes,
   no branches, no tags, no PRs, no workflow changes in that candidate.
3. Create a separate one-parent manifest-only sibling on main. Its only
   change is `.github/qa/signed-programs-candidate.json`. Set the following
   fields (full lowercase 40-digit Git object IDs; no workflow inputs):

   ```json
   {
     "version": 1,
     "base": "<trusted current main parent>",
     "candidate": "<independently reviewed sibling commit>",
     "tree": "<exact candidate tree>",
     "paths": [
       "apps/web/playwright.programs-guardian-live.config.ts",
       "apps/web/qa-programs-guardian-browser-live/README.md",
       "apps/web/qa-programs-guardian-browser-live/guardian-programs.spec.ts",
       "infra/postgres/live-programs-guardian-browser-owner.sql",
       "infra/postgres/live-programs-guardian-browser.sql",
       "scripts/qa/run-signed-programs-browser.sh"
     ]
   }
   ```

   The full SHA, tree and six exact pinned new blobs must be rechecked
   against the intended review before advancing main. The workflow rejects
   mixed pushes, branch/PR/manual dispatch, alternate repositories,
   force-pushes, reruns, unknown fields, changed pins/modes or other paths.
   It accepts no caller-supplied code or input other than this committed
   trusted manifest. The unchanged ordinary CI may run for this metadata;
   this proposal does not modify its trigger exclusions.
4. The hosted job checks trusted control context and event payload, runs
   the local synthetic verifier tests, separately checks out the exact
   unreferenced SHA with credentials not persisted, verifies the candidate
   tree, parent and six literal reviewed blobs, then invokes the reviewed
   harness with scrubbed environment and no injected secrets. Standard
   actions use full commit pins (checkout and Java from existing reviewed
   repo workflow; Node v6 pin resolved from the official action repository).
   No Git ref/permission changes are needed in the job. No credentials,
   logs with private values, or test artifacts are uploaded.
5. Success requires the existing candidate harness's real Keycloak signed
   browser, one exact non-skipped/non-flaky Chromium case, owner audit
   and teardown success. Only then independently review exact actual
   evidence for source publication on main; a green verifier by itself is
   not acceptance.

## Actual runner gates and limits

The existing signed lane uses Ubuntu 22.04 because Chromium sandboxing
is unavailable in its previously tested Ubuntu 26.04 image. The candidate
harness additionally requires a local Unix Docker daemon version >=28,
exact loopback service bindings, non-root, Java 21, Node 24, Maven, pinned
service images and actual Chromium sandbox. Whether that hosted image
currently meets all requirements is not yet verified. No remote daemon,
weakened sandbox, older engine, external network services or production
fallback is permitted. If prerequisite checks fail, report the exact
blocked lane rather than claiming a signed result. Hosted checkout of an
unreferenced same-repository commit is also an explicit gate; fail closed
if it cannot be retrieved.

The six reviewed files are pinned from source proposal
`734aa7a50fa4e085f7ae76ef1011252aa57eab41`, corrected owner comparison from
`f08598b736e9ef159e0864cea31f2c44464c3289`. The first hosted qualification (run 51135357767, job 157916676854)
passed the manifest, 11 synthetic guard tests, exact reviewed checkout
and Java/Node setup, and reached the archived build stage. It failed at
the combined web dependency/Chromium installation phase before any signed
browser proof. Local npm 11.21.3 in a scrubbed temporary environment
reproduced double-loading the same user/global config path; distinct
private empty config files succeeded. The revised runner blob comes
from `6011f37daac4db240bc03b854bfb5e4651fdf8a5`: it uses distinct
private npm config files and separates safe dependency/Chromium phase
failures, with no raw logs, credentials or weaker sandbox/engine checks.
The corrected hosted qualification (run 51137652768, job 157924644659)
got past the archived dependency and Chromium installs, then failed
with the earlier generic service readiness diagnostic. It did not
establish which service was unavailable. The next reviewed runner
revision `611a361756d679d3e2960c470477482d2f71a485` matches the canonical
local signed readiness deadlines (Keycloak 180s, API/Web 120s), requires
exact HTTP 200 over fixed local IPv4 routes without curlrc or proxy,
checks the seeded public fixture separately and reports only a bounded
phase/status category. No raw response, credentials, service logs, or
network fallback. During independent source review before submission,
non-root uid 1000 with umask 077 reproduced archive extraction changing
the two synthetic mode-100644 bind sources to mode 0600; the canonical
signed fixture explicitly uses mode 0444 for these non-secret files so
different container users can read their read-only file mounts. Revised
runner `8a393b0a96e7741e8ebc5fa5febaf993acbadc22` explicitly validates
regular non-symlink paths and chmods only the archived realm JSON and
database-role script to 0444, retaining mode 0700 scratch directories,
private generated credentials, and the same exact container topology.
This is a reproduced prerequisite defect, not proof of which service
failed in the previous hosted run. The subsequent signed result remains
unverified until the following exact hosted result.

## Actual signed browser qualification

The [corrected hosted run](https://github.com/ankitraj6767/Eduverse/actions/runs/51142673324/job/157942248074)
passed 11 local-Git guard checks, the exact pinned candidate checkout,
and the real disposable Keycloak, PostgreSQL, Spring API and production
Next.js Chromium rehearsal for candidate
`6fdceef41d96c78b6d2a1dd8e4bc3a2deb27987d`. The exact one guardian
browser case passed with zero skipped, flaky or repeated attempts. The
owner comparison passed for that exact commit, and the hosted job
completed successfully with its required teardown gate. It exercised the
synthetic guardian invitation, exact linked-child access, private draft
and unrelated school denial, link revocation, and unchanged public
Programs projection for two schools. This is an isolated signed
synthetic browser result and not deployment, real learner data, device
qualification, or full Scenario A acceptance.
