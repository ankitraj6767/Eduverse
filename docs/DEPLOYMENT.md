# Deployment

Local infrastructure is for development only. Do not deploy it as-is.

Release gates: complete applicable end-to-end scenarios on web, supported Android and iOS; prove tenant/resource isolation and auditability; approve data retention and incident procedures; run backup/restore and rollback rehearsals; set up real OIDC and TLS with managed secrets; test provider integrations with sandbox credentials; then confirm hosting destination and any costs. No production data, publication or live payment is implied by local smoke tests.

The owner asked for deployment once the complete product is verified, not during incremental construction.

## Image build preparation

Build the source-only, non-root API image locally with `docker build -t eduverse-api:local apps/api`. This neither publishes an image nor starts a service. The build uses pinned multi-platform Java/Maven bases; the runtime contains only the packaged JAR and runs as UID/GID 10001. Set database and OIDC configuration at runtime via the chosen orchestrator and secret manager. Prevent external access to health and backend ports except for the intended gateway and health probe. The image does not add optional report fonts by default; follow [the offline PDF font instructions](REPORT_CARD_PDF.md) before enabling that feature. A real container build, staging runtime verification, migration ownership split and backup/restore drill are release gates, not implied by this Dockerfile.

`EDU_SCHEDULED_REPORT_RELEASE=true` enables the API and worker for explicitly scheduled report publication. Leave it off until approved synthetic staging verifies worker availability, expected delay, blocked tasks, role removal, concurrent execution and audit retention. This capability does not email, text, or send push notifications.

Build the standalone web image locally with `docker build -t eduverse-web:local apps/web`. The image uses a pinned Node LTS base and only traced standalone server files and static assets. The in-container health probe checks the public home page for liveness, not authentication, database or upstream API readiness. Configure and independently verify those dependencies in synthetic staging. No image was published or started by adding this recipe.

An isolated [synthetic staging template](../infra/staging/README.md) is available for offline review. Its guard and static configuration checks passed. Container startup, gateway/egress boundaries and provider connectivity remain unverified. Use no production identities, documents or live providers.
