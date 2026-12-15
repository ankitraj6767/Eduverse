# Isolated synthetic staging candidate

This is an offline-reviewed template, not a deployed environment. It contains two
application images only, no test credentials and no hosting or service
provisioning. Do not merge it with the development Compose file or substitute a
production account, database, issuer, records, or credentials.

## Before any start

1. **Approve bounds and access.** Identify the owner, hosting destination,
   region, spend limit, retention, teardown date and private tester access.
   Use a separate project/network, fully fictional school/student/guardian
   accounts and records, and authorized registries/services. Do not copy a
   production database, secret, or OIDC realm. Leave payments, email, SMS,
   push, blob/scanner callbacks and scheduled publication off. Platform
   provisioners are deliberately unset; seed fixtures through a separately
   approved trusted synthetic-data procedure if needed.
2. **Review both immutable artifacts.** Build and audit both candidate images
   from the same reviewed revision using the repository Dockerfiles. Publish
   only to the separately approved registry, then record the verified
   platform/image digest, provenance and vulnerability review. Set
   `STAGE_PLATFORM` to the exact reviewed build-plan platform, either
   `linux/amd64` or `linux/arm64`. Both services use that same explicit
   [Compose platform](https://docs.docker.com/reference/compose-file/container-spec/#platform);
   there is no host-architecture default. For a multi-platform image index,
   verify the selected platform manifest for each image, not just the index
   digest. The guard validates the input shape and supported platform; it
   cannot prove either artifact exists, bind a digest to the build plan,
   verify a signature, or verify the host can run that platform.
3. **Approve and configure platform boundaries.** Web maps only to
   `127.0.0.1:13000`, behind the operator's private HTTPS gateway/allowed
   testers on a current Docker engine ([28+ fixes older loopback-publishing
   behavior](https://docs.docker.com/engine/network/port-publishing/)). Allow no browser or host route to the API. Do not route
   `/actuator` or API through the gateway. Configure validated certificate
   and canonical Host handling; strip client-supplied forwarding headers,
   restrict accepted hosts and avoid logging auth headers, cookies, or
   tokens. The API is reached by the web server on an internal Compose
   network. The two extra bridges let web/API reach approved dependencies;
   **they do not deny other traffic.** Before execution, separately enforce
   default-deny ingress/egress: allow trusted DNS resolution and only the
   reviewed OIDC discovery/token/JWKS HTTPS destinations for web/API, plus
   API-only PostgreSQL on port 5432. Deny other destinations, public
   ingress, and unauthorized lateral traffic. Verify enforcement on the
   chosen platform, including behavior on IPv6 and Docker-managed firewall
   chains. This web-only topology does not expose an endpoint for native
   mobile staging tests.
4. **Configure real TLS, synthetic-only identity.** Use an approved issuer
   dedicated to staging, with usable trusted HTTPS discovery/JWKS, unique
   synthetic subjects and a staging web confidential client. Register the exact
   login callback `<STAGE_WEB_ORIGIN>/auth/callback` and, if the issuer
   advertises an end-session endpoint, the exact post-logout redirect
   `<STAGE_WEB_ORIGIN>/workspace`. Do not use wildcards, a loopback URL, or
   the internal container name for either redirect. Verify sign-in and sign-out
   through the same private HTTPS gateway. A redirect to the local signed-out
   workspace alone does not prove that the identity provider ended its session.
   Require PKCE, validate the intended API audience, and test wrong
   issuer/audience and cross-school denial. No development IDP, implicit login
   bypass, or DNS setup is included.
5. **Approve a dedicated managed PostgreSQL instance and migration plan.**
   This template connects only as `edu_app` to
   `eduverse_synthetic_staging` with `sslmode=verify-full`, a verified
   hostname and the provider's separately approved CA-only bundle. Do not
   add the database endpoint's leaf certificate or any private key to it.
   The offline guard checks certificate type, not provider identity, expiry
   or live TLS verification. A trusted one-off migration step must apply and validate versioned migrations on
   the disposable database before any application start. Independently
   verify the migration/schema owner is not `edu_app`, and that runtime
   has only the needed grants with no ownership, no superuser, no role
   administration, and no RLS bypass. Revoke public schema creation and
   check tenant-scoped access via actual runtime connections; approve
   backup, rollback and teardown separately. This file does not run that
   migration step or supply its account.
6. **Choose protected secret delivery.** The reference mount configuration
   targets a dedicated Linux host with unmapped container UIDs and Compose
   [2.33.1+ for `gw_priority`](https://docs.docker.com/reference/compose-file/services/#gw_priority). Copy `public.env.example` outside the checkout
   and fill the literals; keep secret contents only in externally managed
   files. Supply separate regular mode-0400 files owned by UID 1000 for the
   web session key and client secret and UID 10001 for the DB password and
   CA bundle. Bind-mounted file ownership matters; Compose does not remap
   file-backed secret ownership here. Use restricted parent directories
   and a protected, stable mount. For rootless/user-remapped or remote
   hosts, map and independently review permissions/mount semantics rather
   than weakening the guard. Generate the web key from 32 random bytes
   encoded as unpadded base64url. The app entrypoints load only their own
   files; the secrets are not in the image, Compose interpolation, or
   command arguments, but authorized host/process administrators can still
   access runtime process environments. Review logging and rotation.

## Check already-collected migration metadata without starting services

Staging starts with Flyway disabled. After a separately approved migration
rehearsal, an authorized operator can collect the same redacted metadata
projection used in the isolated API/DB evidence: `version`, `script`, and
`success::text` from `public.flyway_schema_history`, ordered by
`installed_rank`. Use only the dedicated **synthetic** staging database and
an independently verified collector. The resulting file must be unheaded
ASCII TSV, one row per migration, with LF endings and no other columns.
Do not include SQL text, credentials, database URLs, role/user names,
learner records or a dump.

From the repository root, compare that existing file to the exact reviewed
local commit for the candidate image pair:

```sh
python3 -I infra/staging/check_migration_history.py \
  --commit "${reviewed_sha:?set the reviewed full local commit SHA}" \
  < "${history_tsv:?set the trusted, private metadata projection}"
```

The offline check refuses missing, failed, extra, duplicate, reordered or
nonmatching rows and does not print row contents. Save the reviewed commit,
reported count and source-inventory SHA-256 together. The digest fingerprints
the committed migration blob inventory; the tool neither authenticates the
metadata file nor validates migration contents or the database. It opens
no connection, runs no SQL and is not Flyway validation. A passing comparison
does not verify schema ownership, a real runtime role, applied checksums,
synthetic network or release readiness. Keep separately verified Flyway
validation, runtime grants and staging smoke evidence as required in the
pre-start checklist; do not start or roll out on the strength of this tool
alone.

## Decide whether an image rollback is safe

Before a synthetic rollout, retain the previously tested **web/API digest
pair** and record each pair's reviewed full source commit, target platform,
and the migration state it was tested against. Do not use local aliases or
combine images from different candidates as rollback evidence. The rollback
pair must also match the selected `STAGE_PLATFORM`. Inspect the
migration delta from the prior to the candidate commit in the local checkout:

```sh
(
  set -eu
  export GIT_NO_LAZY_FETCH=1 GIT_NO_REPLACE_OBJECTS=1
  for sha in "${rollback_sha:?set the prior full commit ID}" \
             "${candidate_sha:?set the candidate full commit ID}"; do
    test "$(git rev-parse --verify --end-of-options "$sha^{commit}")" = "$sha"
  done
  git diff --name-status --no-ext-diff --no-renames "$rollback_sha" "$candidate_sha" -- \
    apps/api/src/main/resources/db/migration
)
```

This is a read-only source check, not schema or image compatibility proof. A
failed inspection stops rollback approval. An empty delta does not prove
compatibility with newer writes or configuration. If the older pair has not
passed the relevant signed accesses, tenant isolation and write checks against
the **post-migration** synthetic schema and data, do not switch to it.
Application startup has Flyway disabled here; changing image digests will not
undo a migration. Use a separately approved forward fix or isolated verified
restore plan instead. Do not run automatic down migrations or overwrite an
existing database.

## Review without starting anything

Run the offline template contract and input guard tests from the repository
root with Python and PyYAML available:

```sh
python3 -m unittest discover -s infra/staging
```

The contract checks the committed template, including its loopback-only web
port, private API, distinct bridges, required shared image platform, secret
inputs, and DB TLS mode. It does
not resolve Compose settings, start services, or prove network enforcement.

Use a local reviewed regular config file outside the checkout and the exact
manifest, no development overlays. Use literal assignments with LF or CRLF
line endings. The Python guard bounds the config read to 32 KiB and rejects
symlinks in the config and secret mount paths. It requires appropriate host
read access for the secret files, never prints secret values, and does not
use the network or run containers. It checks opened file descriptors and
reads bounded bytes from those same descriptors. This is a point-in-time
input check, not a guarantee about a later Compose read or mount. Keep the
approved files and parent
directories protected and stable; reverify after any change:

```sh
python3 infra/staging/guard.py --env-file /approved/path/eduverse.stage.env
env -i PATH="$PATH" docker compose --env-file /approved/path/eduverse.stage.env \
  -f infra/staging/compose.yaml config --quiet
```

The second command is optional when Docker Compose is unavailable; it is
a config parse, not a build or deployment. Do not substitute `up`,
`pull`, or any provisioning command as a config check. Revalidate the exact
artifacts and contents immediately before any future, separately authorized
rehearsal. Offline checks prove neither live dependency connectivity nor
deployment readiness. In the approved environment, collect separate proof
of gateway-only access, container starts/probes, signed login, grants,
egress denial, backup/restore, rollback, and the applicable
[release gates](../../docs/RELEASE_GATES.md).
