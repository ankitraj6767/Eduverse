# Eduverse

Eduverse is a configurable school management SaaS. This repository is under development and is not deployed. Read the [implementation tracker](docs/IMPLEMENTATION_TRACKER.md) for verified scope.

## Initial directory slice

- Public school branding from a persistent PostgreSQL record.
- Tenant-aware school membership and dynamic permission lookup backed by database grants.
- Authenticated student creation and paginated listing, with database row-level security and an audit record for creation.
- [OpenAPI contract](contracts/openapi/school-directory.yaml).

## Run locally

Use Java 21, Maven 3.9+, Docker Compose and the toolchains documented by each client. Copy `.env.example` to `.env` and generate a separate local secret for each key. Run `docker compose up -d`. Export `EDU_MIGRATION_PASSWORD` and `EDU_DB_PASSWORD` from your local environment, then:

```sh
export EDU_DB_URL=jdbc:postgresql://localhost:5432/eduverse
export EDU_DB_USER=edu_app
export EDU_MIGRATION_USER=edu_migrate
export EDU_OIDC_ISSUER=http://localhost:8081/realms/eduverse
mvn -f apps/api/pom.xml spring-boot:run
```

Create a synthetic local user in the imported Keycloak realm and find the user's ID (JWT `sub`). After the API migrates the schema, provision the demo fixture:

```sh
docker compose exec -T postgres psql -U edu_migrate -d eduverse \
  -v ON_ERROR_STOP=1 -v registrar_subject=YOUR_SYNTHETIC_USER_SUB < infra/postgres/demo-school.sql
curl http://localhost:8080/api/v1/public/schools/cedar-school
```

Never use real student data in this setup. See [testing](docs/TESTING.md), [architecture](docs/ARCHITECTURE.md), [security](docs/SECURITY.md), and [deployment gates](docs/DEPLOYMENT.md).

### Web and mobile

See [web workspace setup](apps/web/README.md) and [Flutter setup](apps/mobile/README.md). The web client has a public school page and a staff student directory behind Keycloak sign-in. The first mobile slice looks up public schools and applies live tenant branding. Protected mobile operations are not yet implemented.
