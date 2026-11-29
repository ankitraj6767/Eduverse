#!/usr/bin/env bash
# Strict branch-only qualification. No Spring, issuer, app connection, listener,
# fixture identities, provider, deployed migration, or real application data.
set -euo pipefail
umask 077
set +x
base=e7f126414bc1c7a17a0a97c4a21719e467180c6a
ref=refs/heads/verify/guardian-intent-owner-v124
wf=.github/workflows/guardian-intent-owner-v124.yml
local_path=infra/postgres/held-guardian-intent-v124
candidate=V124__inactive_guardian_payment_intents.sql
stage=sealed-source
work=
container=
nonce=
ready=0
socket=unix:///var/run/docker.sock

docker_local() {
  timeout --kill-after=5s "$1" env -u DOCKER_CONTEXT -u DOCKER_HOST -u DOCKER_TLS_VERIFY \
    -u DOCKER_TLS -u DOCKER_CERT_PATH -u DOCKER_CONFIG -u DOCKER_API_VERSION \
    docker --host "$socket" "${@:2}"
}
finish() {
  local status=$?
  trap - EXIT INT TERM
  set +e
  if [[ -n $container ]]; then
    local remaining filter
    filter="name=^/${container}$"
    remaining=$(docker_local 10s ps -aq --no-trunc --filter "$filter" 2>/dev/null) || status=1
    if [[ -n $remaining ]]; then
      if [[ $remaining =~ ^[a-f0-9]{64}$ &&
        $(docker_local 10s inspect --format '{{index .Config.Labels "org.eduverse.held-v124-nonce"}}' "$remaining" 2>/dev/null) == "$nonce" ]]; then
        docker_local 15s rm -fv "$remaining" >/dev/null 2>&1 || status=1
      else
        status=1
      fi
    fi
    remaining=$(docker_local 10s ps -aq --no-trunc --filter "$filter" 2>/dev/null) || status=1
    [[ -z $remaining ]] || status=1
  fi
  if [[ -n $work ]]; then rm -rf -- "$work" && [[ ! -e $work ]] || status=1; fi
  if [[ $status == 0 && $ready == 1 ]]; then
    printf '%s\n' 'Held V124 PostgreSQL: inactive owner writes denied, rollback readback and scoped cleanup verified.'
  elif [[ $status != 0 ]]; then
    printf 'Held V124 PostgreSQL unverified (%s).\n' "$stage" >&2
  fi
  exit "$status"
}
trap finish EXIT
trap 'exit 1' INT TERM
[[ $# == 1 && ( $1 == --preflight-only || $1 == --run ) ]]
[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_REPOSITORY:-} == ankitraj6767/Eduverse &&
   ${GITHUB_EVENT_NAME:-} == push && ${GITHUB_REF:-} == "$ref" &&
   ${GITHUB_WORKFLOW_REF:-} == "ankitraj6767/Eduverse/$wf@$ref" &&
   ${GITHUB_SHA:-} =~ ^[a-f0-9]{40}$ && ${GITHUB_WORKFLOW_SHA:-} == "$GITHUB_SHA" ]]
[[ -z $(git rev-parse --show-prefix) &&
   $(git rev-parse HEAD) == "$GITHUB_SHA" && $(git rev-list --parents -n1 HEAD) == "$GITHUB_SHA $base" &&
   $(git rev-parse HEAD:apps/api) == 284f87b3aa3ad40bde33d8d5530dbc9505d34825 &&
   -z $(git status --porcelain=v1) ]]
expected=$(printf '%s\n' "$wf" "$local_path/SEALED.sha256" "$local_path/$candidate" \
  "$local_path/rollback-only.sql" "$local_path/run.sh" | LC_ALL=C sort)
[[ $(git diff --name-only "$base" HEAD | LC_ALL=C sort) == "$expected" ]]
while IFS=$'\t' read -r change path; do
  [[ $change == A && -f $path && ! -L $path ]]
done < <(git diff --name-status --no-renames "$base" HEAD)
[[ $(git hash-object compose.yaml) == 312a36ee55e36eca8a906f0f2109faca4f94a126 &&
   $(git hash-object infra/postgres/01-role.sh) == 7057d4cd9ae045bd2fc90935f2c947faa53406ff &&
   $(git hash-object "$local_path/$candidate") == 75845d646c62a9ad26fa412d116cb849a5ff7ab5 ]]
sha256sum --strict --status -c "$local_path/SEALED.sha256"
migration_dir=apps/api/src/main/resources/db/migration
mapfile -t migrations < <(git ls-tree -r --name-only "$base" -- "$migration_dir" | LC_ALL=C sort -V)
[[ ${#migrations[@]} == 100 &&
   ${migrations[0]} == "$migration_dir/V1__tenant_directory.sql" &&
   ${migrations[-1]} == "$migration_dir/V122__inactive_admission_human_review_receipts.sql" ]]
for source in "${migrations[@]}"; do
  [[ $source =~ ^apps/api/src/main/resources/db/migration/V[0-9]+__[-a-z0-9_]+\.sql$ &&
     -f $source && ! -L $source ]]
done
if [[ $1 == --preflight-only ]]; then
  printf '%s\n' 'Exact held V124 PostgreSQL overlay accepted; no services started.'
  exit 0
fi

stage=qualified-local-docker
[[ ${RUNNER_ENVIRONMENT:-} == github-hosted && ${RUNNER_OS:-} == Linux &&
   ${RUNNER_TEMP:-} == /home/runner/work/_temp && -d $RUNNER_TEMP && ! -L $RUNNER_TEMP &&
   -S /var/run/docker.sock ]]
work=$(mktemp -d "$RUNNER_TEMP/eduverse-intent-v124.XXXXXXXX")
stage=private-db-start
export POSTGRES_PASSWORD EDU_DB_PASSWORD
POSTGRES_PASSWORD=$(openssl rand -hex 24)
EDU_DB_PASSWORD=$(openssl rand -hex 24)
tag=docker.io/library/postgres:17.12
docker_local 120s pull "$tag" >"$work/pull.log" 2>&1
image_id=$(docker_local 10s image inspect --format '{{.Id}}' "$tag" 2>"$work/image.log")
[[ $image_id =~ ^sha256:[a-f0-9]{64}$ ]]
nonce=${work##*.}
container="eduverse-intent-v124-$nonce"
cid=$(docker_local 30s create --network none --name "$container" \
  --label "org.eduverse.held-v124-nonce=$nonce" --tmpfs /var/lib/postgresql/data:rw,size=384m \
  --env POSTGRES_DB=eduverse --env POSTGRES_USER=edu_migrate \
  --env POSTGRES_PASSWORD --env EDU_DB_PASSWORD \
  --mount "type=bind,source=$PWD/infra/postgres/01-role.sh,target=/docker-entrypoint-initdb.d/01-role.sh,readonly" \
  --mount "type=bind,source=$PWD/$local_path,target=/held-guardian-intent-v124,readonly" \
  "$image_id" -c listen_addresses= 2>"$work/create.log")
unset POSTGRES_PASSWORD EDU_DB_PASSWORD
[[ $cid =~ ^[a-f0-9]{64}$ ]]
[[ $(docker_local 10s inspect --format '{{.HostConfig.NetworkMode}}' "$cid" 2>"$work/network.log") == none &&
   $(docker_local 10s inspect --format '{{len .HostConfig.PortBindings}}' "$cid" 2>"$work/bindings.log") == 0 ]]
docker_local 20s start "$cid" >"$work/start.log" 2>&1
for ((i=0;i<40;i++)); do
  if [[ $(docker_local 2s exec "$cid" cat /proc/1/comm 2>/dev/null) == postgres ]] &&
      docker_local 2s exec --user postgres "$cid" pg_isready -q -h /var/run/postgresql -U edu_migrate -d eduverse >"$work/ready.log" 2>&1; then break; fi
  sleep 1
done
((i<40))
pg() {
  docker_local 30s exec -i --user postgres "$cid" psql -X -qAt -v ON_ERROR_STOP=1 \
    -h /var/run/postgresql -U edu_migrate -d eduverse "$@"
}
stage=pinned-native-schema
[[ $(pg -c "select current_setting('server_version_num')" 2>"$work/version.log") == 170012 ]]
# Replay Git blobs, not mutable working-directory reads; no Flyway claim.
schema_deadline=$((SECONDS+360))
for source in "${migrations[@]}"; do
  ((SECONDS<schema_deadline))
  { git cat-file blob "$base:$source" | pg --single-transaction --file=-; } >"$work/base.log" 2>&1
done
stage=negative-owner-rollback
[[ $(pg -v qa_guardian_intent_v124=disposable-e7f1264-rollback-only \
  --file=/held-guardian-intent-v124/rollback-only.sql 2>"$work/probe.log") == verified_rollback_only_v124_inactive ]]
stage=independent-readback
[[ $(pg -c "select case when
  to_regclass('public.guardian_payment_intent') is null
  and to_regprocedure('public.reject_inactive_guardian_payment_intent_change()') is null
  and not exists(select from pg_catalog.pg_trigger where tgname='guardian_payment_intent_inactive')
  then 'verified_v124_catalog_absence' else 'unverified' end"
  2>"$work/readback.log") == verified_v124_catalog_absence ]]
stage=scoped-cleanup
ready=1
