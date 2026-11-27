# Signed private Academic Programs draft check

This is opt-in acceptance for disposable development data only. It is not part of the default unit, browser, or migration runs and does not publish anything. Never run the seed or test against production, shared staging, or a database containing real users or school data.

1. Use a fresh private PostgreSQL 17.12 database and synthetic Keycloak realm with the verified V116 API archive (94 migrations). Have migration/setup and the final SQL audit run as the owner. Run the API as the separate `edu_app` role without RLS bypass. Keep the API at `127.0.0.1:8080` and the local issuer at `http://localhost:8081/realms/eduverse`; do not use a remote issuer, proxy, or inherited app settings.
2. Provision the synthetic realm identities with `scripts/lib/live-keycloak-fixtures.py --admission-lifecycle` and mint fresh fixture tokens with `scripts/lib/live-report-card-fixtures.py`. Use a caller-owned mode-0700 directory and a mode-0600 token file. Keep the tokens and fixture subjects out of terminal transcripts, logs and source control.
3. Seed only `infra/postgres/demo-school.sql` followed by `infra/postgres/live-academic-programs-draft.sql`. Bind the exact freshly minted registrar, reviewer, publisher and guardian subjects to `registrar_subject`, `reviewer_subject`, `publisher_subject` and `guardian_subject` for these fixture scripts. The V116 overlay checks the expected fresh two-school baseline. Do not run it a second time.
4. From the repository root, as a non-root user with Node 24.22.3 and the absolute fixture file path supplied privately:

```sh
EDUVERSE_SMOKE_ACADEMIC_PROGRAMS_DRAFT_FIXTURE="$fixture_file" \
  node --test --test-concurrency=1 apps/web/qa-academic-programs-draft-live/private-compose.test.mjs
```

5. Require exactly one passed test and zero skips, then run `SELECT public.qa_v116_programs_draft_audit();` as the owner and require `unchanged`. This permits only the expected two website opt-ins, three private draft snapshots and their audit records. Tear down the temporary database and realm, remove token files, and confirm the local services are stopped.

The test covers separate draft permissions, school membership and isolation, stale and concurrent revision decisions, and unchanged public branding, homepage and admission responses. It does not verify the web editor, browser behavior, release-device sign-in, or a deployment.
