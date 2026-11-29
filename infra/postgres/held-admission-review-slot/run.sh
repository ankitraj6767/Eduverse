#!/usr/bin/env bash
# No app/HTTP/DB external listener or credentials. The only host destination is
# Docker's standard official image registry for the tracked version tag.
set -euo pipefail
umask 077
set +x
base=e7f126414bc1c7a17a0a97c4a21719e467180c6a
ref=refs/heads/verify/admission-review-slot-owner
wf=.github/workflows/admission-review-slot-owner.yml
local_path=infra/postgres/held-admission-review-slot
stage=sealed-source
work=
cid=
container=
nonce=
left_pid=
right_pid=
ready=0
finish() {
  local status=$?
  trap - EXIT INT TERM
  set +e
  if [[ -n $left_pid ]]; then kill "$left_pid" 2>/dev/null; wait "$left_pid" 2>/dev/null; fi
  if [[ -n $right_pid ]]; then kill "$right_pid" 2>/dev/null; wait "$right_pid" 2>/dev/null; fi
  if [[ -n $container ]]; then
    local remaining filter
    filter="name=^/${container}$"
    remaining=$(timeout 10s docker ps -aq --no-trunc --filter "$filter" 2>/dev/null) || status=1
    if [[ -n $remaining ]]; then
      if [[ $remaining =~ ^[a-f0-9]{64}$ &&
            $(timeout 10s docker inspect --format '{{index .Config.Labels "org.eduverse.held-slot-nonce"}}' "$remaining" 2>/dev/null) == "$nonce" ]]; then
        timeout 15s docker rm -fv "$remaining" >/dev/null 2>&1 || status=1
      else
        status=1
      fi
    fi
    remaining=$(timeout 10s docker ps -aq --no-trunc --filter "$filter" 2>/dev/null) || status=1
    [[ -z $remaining ]] || status=1
  fi
  if [[ -n $work ]]; then rm -rf -- "$work" && [[ ! -e $work ]] || status=1; fi
  if [[ $status == 0 && $ready == 1 ]]; then
    printf '%s\n' 'Held selection PostgreSQL: two-slot constraints, rollback, waiting stale CAS and scoped cleanup passed.'
  elif [[ $status != 0 ]]; then
    printf 'Held selection PostgreSQL unverified (%s).\n' "$stage" >&2
  fi
  exit "$status"
}
trap finish EXIT
trap 'exit 1' INT TERM
[[ $# == 0 || ( $# == 1 && $1 == --preflight-only ) ]]
[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_REPOSITORY:-} == ankitraj6767/Eduverse &&
   ${GITHUB_EVENT_NAME:-} == push && ${GITHUB_REF:-} == "$ref" &&
   ${GITHUB_WORKFLOW_REF:-} == "ankitraj6767/Eduverse/$wf@$ref" &&
   ${GITHUB_SHA:-} =~ ^[a-f0-9]{40}$ && ${GITHUB_WORKFLOW_SHA:-} == "$GITHUB_SHA" ]]
[[ $(git rev-parse HEAD) == "$GITHUB_SHA" && $(git rev-list --parents -n1 HEAD) == "$GITHUB_SHA $base" &&
   $(git rev-parse "$base:apps/api") == 284f87b3aa3ad40bde33d8d5530dbc9505d34825 &&
   -z $(git status --porcelain=v1) ]]
# Exact diff shape, additions only. Original custody and all app source unchanged.
expected=$(printf '%s\n' "$wf" "$local_path/SEALED.sha256" "$local_path/V123__held_admission_review_slot_heads.sql" \
   "$local_path/controls.sql" "$local_path/fixture.sql" "$local_path/run.sh" | LC_ALL=C sort)
[[ $(git diff --name-only "$base" "$GITHUB_SHA" | LC_ALL=C sort) == "$expected" ]]
while IFS=$'\t' read -r change path; do
  [[ $change == A && -n $path ]]
done < <(git diff --name-status --no-renames "$base" "$GITHUB_SHA")
[[ $(git hash-object compose.yaml) == 312a36ee55e36eca8a906f0f2109faca4f94a126 &&
   $(git hash-object infra/postgres/01-role.sh) == 7057d4cd9ae045bd2fc90935f2c947faa53406ff &&
   $(git hash-object "$local_path/V123__held_admission_review_slot_heads.sql") == 83f9a6b02ef26dedd3f52c7d6a3b825c48329733 ]]
sha256sum --strict --status -c "$local_path/SEALED.sha256"
if [[ $# == 1 ]]; then
  printf '%s\n' 'Exact held selection PostgreSQL overlay accepted; no services started.'
  exit 0
fi
[[ ${RUNNER_TEMP:-} =~ ^/home/runner/work/_temp$ && -d $RUNNER_TEMP ]]
stage=private-db-start
work=$(mktemp -d "$RUNNER_TEMP/eduverse-slot.XXXXXXXX")
export POSTGRES_PASSWORD EDU_DB_PASSWORD
POSTGRES_PASSWORD=$(openssl rand -hex 24)
EDU_DB_PASSWORD=$(openssl rand -hex 24)
tag=postgres:17.12
timeout 120s docker pull "$tag" >"$work/pull.log" 2>&1
# Retain the exact returned image ID for launch (local tag cannot race).
image_id=$(docker image inspect --format '{{.Id}}' "$tag" 2>"$work/image.log")
[[ $image_id =~ ^sha256:[a-f0-9]{64}$ ]]
nonce=${work##*.}
container="eduverse-slot-$nonce"
cid=$(timeout 30s docker run -d --network none --name "$container" \
  --label "org.eduverse.held-slot-nonce=$nonce" \
  --tmpfs /var/lib/postgresql/data:rw,size=384m \
  --env POSTGRES_DB=eduverse --env POSTGRES_USER=edu_migrate \
  --env POSTGRES_PASSWORD --env EDU_DB_PASSWORD \
  --mount "type=bind,source=$PWD/infra/postgres/01-role.sh,target=/docker-entrypoint-initdb.d/01-role.sh,readonly" \
  "$image_id" -c listen_addresses= 2>"$work/start.log")
unset POSTGRES_PASSWORD EDU_DB_PASSWORD
[[ $cid =~ ^[a-f0-9]{64}$ ]]
[[ $(docker inspect --format '{{.HostConfig.NetworkMode}}' "$cid" 2>"$work/network.log") == none &&
   -z $(docker port "$cid" 2>"$work/ports.log") ]]
for ((i=0;i<40;i++)); do
  if [[ $(docker exec "$cid" cat /proc/1/comm 2>/dev/null) == postgres ]] &&
      docker exec "$cid" pg_isready -q -U edu_migrate -d eduverse >"$work/ready.log" 2>&1; then break; fi
  sleep 1
done
((i<40))
pg() { timeout 30s docker exec -i "$cid" psql -X -qAt -v ON_ERROR_STOP=1 -U edu_migrate -d eduverse "$@"; }
app_pg() { timeout 10s docker exec -i "$cid" psql -X -qAt -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -U edu_app -d eduverse "$@"; }
stage=pinned-native-schema
[[ $(pg -c "select current_setting('server_version_num')" 2>"$work/version.log") == 170012 ]]
migration_dir=apps/api/src/main/resources/db/migration
mapfile -t migrations < <(git ls-tree -r --name-only "$base" -- "$migration_dir" | LC_ALL=C sort -V)
[[ ${#migrations[@]} == 100 &&
   ${migrations[0]} == "$migration_dir/V1__tenant_directory.sql" &&
   ${migrations[-1]} == "$migration_dir/V122__inactive_admission_human_review_receipts.sql" ]]
# Native whole-migration PostgreSQL execution, not a claim of Flyway metadata.
for source in "${migrations[@]}"; do
  [[ $source =~ ^apps/api/src/main/resources/db/migration/V[0-9]+__[-a-z0-9_]+\.sql$ && ! -L $source ]]
  pg --single-transaction --file=- <"$source" >"$work/base.log" 2>&1
done
pg --single-transaction --file=- <"$local_path/V123__held_admission_review_slot_heads.sql" >"$work/held.log" 2>&1
stage=two-slots-and-rollback
[[ $(pg --file=- <"$local_path/fixture.sql" 2>"$work/fixture.log") == held_slot_fixture_ready ]]
[[ $(pg --file=- <"$local_path/controls.sql" 2>"$work/controls.log") == held_slots_and_rollback_ok ]]
stage=application-role-denial
[[ $(app_pg -c 'select current_user' 2>"$work/app-auth.log") == edu_app ]]
if app_pg -c 'select count(*) from public.admission_review_slot_head' >"$work/app.log" 2>"$work/app-denial.log"; then exit 1; fi
grep -qE '^ERROR:[[:space:]]+42501$' "$work/app-denial.log"
stage=two-session-cas
# Constants below are wholly synthetic fixture identities; no user inputs.
r1="'ec000000-0000-4000-8000-000000000005'::uuid"
s="'ec000000-0000-4000-8000-000000000001'::uuid"
c="'ec000000-0000-4000-8000-000000000003'::uuid"
d1="'ec000000-0000-4000-8000-000000000007'::uuid"
where="(school_id,case_id,requirement_id)=($s,$c,$r1)"
pg -c "insert into public.admission_review_slot_head
  select doc.school_id,doc.case_id,'ec000000-0000-4000-8000-000000000002',1,$r1,1,doc.id,
  sha256(convert_to(jsonb_build_array('eduverse-admission-review-slot/v1',
    doc.school_id,doc.case_id,doc.id,doc.object_version,doc.sha256)::text,'UTF8'))
  from public.admission_document doc where (doc.school_id,doc.case_id,doc.id)=($s,$c,$d1)" >"$work/race-seed.log" 2>&1
mkfifo "$work/sql-a"
exec {gate}<>"$work/sql-a"
pg <"$work/sql-a" >"$work/out-a" 2>"$work/err-a" &
left_pid=$!
printf "set application_name='held-slot-owner-a';\nbegin;\nset local statement_timeout='18s';\nupdate public.admission_review_slot_head set generation=2 where %s and generation=1 returning 'held_a_updated';\n" "$where" >&"$gate"
seen=0
for ((i=0;i<45;i++)); do
  if [[ $(pg -c "select count(*) from pg_stat_activity
    where application_name='held-slot-owner-a' and datname=current_database()
      and state='idle in transaction'
      and query like 'update public.admission_review_slot_head set generation=2 where %'"
    2>"$work/poll-a.log") == 1 ]]; then seen=1; break; fi
  kill -0 "$left_pid" 2>/dev/null
  sleep .10
done
((seen==1))
pg >"$work/out-b" 2>"$work/err-b" <<SQL &
set application_name='held-slot-owner-b';
begin;
set local statement_timeout='18s';
with changed as (update public.admission_review_slot_head
  set generation=2 where $where and generation=1 returning 1)
select case when count(*)=0 then 'held_b_stale_zero' else 'invalid' end from changed;
commit;
SQL
right_pid=$!
# Server-observed blocker relation, never declare success based on a sleep.
observed=0
for ((i=0;i<45;i++)); do
  if [[ $(pg -c "select count(*) from pg_stat_activity a cross join pg_stat_activity b
     where a.application_name='held-slot-owner-a' and b.application_name='held-slot-owner-b'
       and a.datname=current_database() and b.datname=current_database()
       and a.state='idle in transaction' and b.wait_event_type='Lock'
       and a.pid=any(pg_blocking_pids(b.pid))" 2>"$work/poll.log") == 1 ]]; then
    observed=1
    break
  fi
  kill -0 "$left_pid" 2>/dev/null
  kill -0 "$right_pid" 2>/dev/null
  sleep .10
done
((observed==1))
printf 'commit;\n\\q\n' >&"$gate"
exec {gate}>&-
wait "$left_pid"
left_pid=
wait "$right_pid"
right_pid=
[[ $(cat "$work/out-a") == held_a_updated && $(cat "$work/out-b") == held_b_stale_zero ]]
[[ $(pg -c "select case when
  (select count(*) from public.admission_review_slot_head where $where and generation=2 and document_id=$d1)=1
  and (select count(*) from public.admission_review_slot_head)=1
  and not exists(select from public.admission_review_human_receipt)
  and not exists(select from public.admission_review_delivery_witness)
  and not exists(select from public.admission_review_officer_authority)
  and not exists(select from public.audit_event) and not exists(select from public.admission_enrollment)
  then 'held_winner_exact' else 'invalid' end" 2>"$work/race-owner.log") == held_winner_exact ]]
stage=scoped-cleanup
ready=1
