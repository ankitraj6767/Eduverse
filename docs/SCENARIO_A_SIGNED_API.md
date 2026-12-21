# Scenario A: signed three-school API rehearsal

This standalone lane uses the repository's Spring Security bearer filter,
issuer discovery, verification keys and audience validation with **real
Keycloak 26.8.2 access tokens**. It reuses the same native PostgreSQL
acceptance assertions as the ordinary injected-claims test. No historical
workflow or packaged application configuration is changed.

## Run on an approved disposable runner

Use Python 3.10+, Java 21 JDK, Maven 3.9+, an independently reviewed pristine
Keycloak 26.8.2 release extraction, and PostgreSQL 17.12. Follow
[local synthetic setup](LOCAL_DEMO_SMOKE.md) and the
[release gates](RELEASE_GATES.md). Create a **fresh, dedicated, loopback-only**
PostgreSQL instance with an empty database named `eduverse_test`, owner
`edu_migrate`, and login-only, no-RLS-bypass runtime role `edu_app` using
the reviewed role setup in `infra/postgres/01-role.sh`. Supply those
disposable passwords through `EDU_MIGRATION_PASSWORD` and
`EDU_DB_PASSWORD`, not in output or source. Stop and remove PostgreSQL and
its data after the test.

With the synthetic database environment selected:

```sh
export EDU_RUN_PG_TESTS=true
export EDU_DB_URL="jdbc:postgresql://127.0.0.1:${QA_PG_PORT}/eduverse_test"
export EDU_DB_USER=edu_app EDU_MIGRATION_USER=edu_migrate
python3 scripts/qa/run-signed-school-profiles.py "$REVIEWED_KEYCLOAK_DIR" mvn -B
```

The runner copies the verified distribution to private scratch, imports a
new realm with three school-scoped test authors and a separate Sky reviewer, all with random credentials. It binds
only to loopback, and never prints tokens. It stops its own Keycloak
process and removes the realm, credentials and bearers on exit. Direct
password grants are used **only** to acquire synthetic test tokens in
this local runner; this does not prescribe or test a deployed login flow.
Do not point the lane at a production or shared database. An opted-in run
without all four fixture bearers fails, rather than substituting injected
claims. The ordinary Maven test remains claims-only unless explicitly
opted in.

## Evidence and limits

The signed lane tests the actual Spring HTTP handlers through MockMvc
with the application security filter chain and production JWT decoder.
Three Keycloak identities establish exact school memberships; the
acceptance also checks no-bearer/invalid-bearer denial, public branding,
school-local students and module revisions, INR/GBP fee schedules,
two International campus records, cross-school denials, and the precise
persisted rows and successful audit subjects. A configured, ordered private
objective set is drafted for each school. The Sky author holds both grants
but cannot publish their own draft; a separate publisher can, without
altering the public school projection. The other two drafts stay private. Preserve the exact run SHA
and test report without logging request headers, token contents or
synthetic passwords.

The Grove fixture also checks a private group activity on one assigned class
and school-local date. An unrelated school cannot read or record the entry,
and a same-school unassigned class cannot be updated. Repeating the authorized
record operation leaves exactly one activity and one matching audit event.
Group activities contain no learner, assessment, attendance or custody data.

This is not a signed mobile or browser login, real provisioning, complete
OIDC negative-family qualification, deployed TLS verification, recurring
billing, official curriculum compliance, GPA conversion, curriculum
localization, or preschool attendance/assessment.
It does not close Scenario A or change production readiness.
