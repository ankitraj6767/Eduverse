# Eduverse

Eduverse is a configurable school management SaaS. This repository is under development and is not deployed. Read the [implementation tracker](docs/IMPLEMENTATION_TRACKER.md) for verified scope.

## Verified scope so far

- PostgreSQL tenant isolation, Keycloak sign-in, configurable branding and per-school module settings.
- Web staff directory, school roles, invitations, guardian relationships, academic placement, attendance, and initial admissions from case intake to student enrollment.
- Flutter public school lookup, private school invitation redemption, and permission-gated roster, family and admissions views. Mobile sign-in is debug-only until native callback and device release gates pass.
- [OpenAPI contract](contracts/openapi/school-directory.yaml) and [deployment gates](docs/DEPLOYMENT.md).

## Run locally

Use Java 21, Maven 3.9+, Docker Compose and the toolchains documented by each client. Copy `.env.example` to `.env` and generate a separate local secret for each key. Run `docker compose up -d`. Export `EDU_MIGRATION_PASSWORD` and `EDU_DB_PASSWORD` from your local environment, then:

```sh
export EDU_DB_URL=jdbc:postgresql://localhost:5432/eduverse
export EDU_DB_USER=edu_app
export EDU_MIGRATION_USER=edu_migrate
export EDU_OIDC_ISSUER=http://localhost:8081/realms/eduverse
export EDU_HTTP_BIND=127.0.0.1
mvn -f apps/api/pom.xml spring-boot:run
```

Create a synthetic local user in the imported Keycloak realm and find the user's ID (JWT `sub`). After the API migrates the schema, provision the demo fixture:

```sh
docker compose exec -T postgres psql -U edu_migrate -d eduverse \
  -v ON_ERROR_STOP=1 -v registrar_subject=YOUR_SYNTHETIC_USER_SUB < infra/postgres/demo-school.sql
```

Never use real student data in this setup. See [testing](docs/TESTING.md), [architecture](docs/ARCHITECTURE.md), [security](docs/SECURITY.md), and [deployment gates](docs/DEPLOYMENT.md).

### Web and mobile

Use the loopback-only commands in the [web workspace setup](apps/web/README.md) for a private local demo; the Next.js default is not loopback-only. See [Flutter setup](apps/mobile/README.md) for its separate requirements. Do not treat the local realm configuration or demo fixtures as production infrastructure.

Once the local services are already running, use the [read-only local smoke check](docs/LOCAL_DEMO_SMOKE.md). It does not start anything or verify sign-in.

### Optional local tenant provisioning

The private operator API is disabled unless `EDU_PLATFORM_PROVISIONER_SUBJECTS` contains the exact trusted OIDC subject, and the operator’s access token independently includes the Keycloak realm role `eduverse-platform-admin`. Grant that role only to separate verified operating accounts and use synthetic subjects locally. `POST /api/v1/platform/schools` creates an unpublished tenant and returns a single 24-hour owner code, bound to the verified owner email. The operator receives no school access. No email is sent and the response must never be logged or cached. Use the normal private join page to redeem it. A platform operator can rotate an unclaimed or expired owner code. Replacing an established owner is not available.
