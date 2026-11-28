# Deployment

Local infrastructure is for development only. Do not deploy it as-is.

Release gates: complete applicable end-to-end scenarios on web, supported Android and iOS; prove tenant/resource isolation and auditability; approve data retention and incident procedures; run backup/restore and rollback rehearsals; set up real OIDC and TLS with managed secrets; test provider integrations with sandbox credentials; then confirm hosting destination and any costs. No production data, publication or live payment is implied by local smoke tests.

The owner asked for deployment once the complete product is verified, not during incremental construction.

## Image build preparation

Freeze the exact **reviewed full commit ID** into a new protected directory
outside the checkout. Use an already-local Git commit; no remote objects,
worktree files, filters, or Git archive attribute transforms are used.

```sh
(
  set -eu
  python3 scripts/export-image-source.py --commit "${reviewed_sha:?set the approved full commit SHA}" \
    --output "${frozen_context:?set a new private path outside the checkout}"
  python3 scripts/export-image-source.py --verify --commit "$reviewed_sha" --output "$frozen_context" \
    --plan-for "${approved_platform:?set linux/amd64 or linux/arm64}"
)
```

Keep that context protected and unchanged, and reverify immediately before an
approved build. The exporter reads literal committed API and web blobs, checks
their Git object IDs and modes, and records a separate source receipt and
SHA-256 inventory. Existing per-context Docker ignore rules still apply. This
is point-in-time source custody, not evidence of an image build, image digest
or signature, trusted dependencies, or production readiness. Record the
actual platform/image digest and provenance separately from this receipt.

The offline plan binds the source receipt, Dockerfile Git and SHA-256
identities, declared base digests, and explicit target platform. A plan with
an unpinned external Dockerfile frontend or stage exits nonzero and contains
no proposed build commands. The current web recipe's floating external
frontend requires an independently reviewed immutable pin before this gate can
pass; base image pins do not fix that input. For a builder-bundled frontend,
record the approved builder/frontend identity separately. Independently
verify the selected platform manifests and dependency provenance on the
approved builder. Record the plan outside the frozen context; a successful
plan is not permission to build or evidence that any build occurred.

When building is authorized on an eligible builder, build the source-only,
non-root API image using the reviewed plan's per-platform command from the
frozen source root. This neither publishes an image nor starts a service. The build uses pinned multi-platform Java/Maven bases; the runtime contains only the packaged JAR and runs as UID/GID 10001. Set database and OIDC configuration at runtime via the chosen orchestrator and secret manager. Prevent external access to health and backend ports except for the intended gateway and health probe. The image does not add optional report fonts by default; follow [the offline PDF font instructions](REPORT_CARD_PDF.md) before enabling that feature. A real container build, staging runtime verification, migration ownership split and backup/restore drill are release gates, not implied by this Dockerfile.

`EDU_SCHEDULED_REPORT_RELEASE=true` enables the API and worker for explicitly scheduled report publication. Leave it off until approved synthetic staging verifies worker availability, expected delay, blocked tasks, role removal, concurrent execution and audit retention. This capability does not email, text, or send push notifications.

Build the standalone web image from the same reviewed source snapshot and
target-platform plan. The image uses a pinned Node LTS base and only traced standalone server files and static assets. The in-container health probe checks the public home page for liveness, not authentication, database or upstream API readiness. Configure and independently verify those dependencies in synthetic staging. No image was published or started by adding this recipe.

An isolated [synthetic staging template](../infra/staging/README.md) is available for offline review. Its guard and static configuration checks passed. Container startup, gateway/egress boundaries and provider connectivity remain unverified. Use no production identities, documents or live providers.
