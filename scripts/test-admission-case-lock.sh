#!/usr/bin/env bash
# Inert native mechanics only: ordinary API CI, separate disposable DB lifecycle.
set -Eeuo pipefail
umask 077
export LC_ALL=C
w=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
die() { printf 'Native admission case lock: %s\n' "$1" >&2; exit 1; }
id=${EDUVERSE_QA_PG_SERVICE_ID:-}
[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_JOB:-} == postgres-integration &&
   ${GITHUB_REPOSITORY:-} == ankitraj6767/Eduverse && ${GITHUB_EVENT_NAME:-} == push &&
   ${GITHUB_REF:-} == refs/heads/main && ${RUNNER_ENVIRONMENT:-} == github-hosted &&
   ${GITHUB_WORKFLOW_REF:-} == ankitraj6767/Eduverse/.github/workflows/api.yml@refs/heads/main &&
   ${GITHUB_SHA:-} =~ ^[a-f0-9]{40}$ && ${GITHUB_WORKFLOW_SHA:-} == "$GITHUB_SHA" &&
   $id =~ ^[a-f0-9]{64}$ ]] || die 'not the ordinary hosted disposable API service.'
[[ $(git -C "$w" rev-parse --verify HEAD) == "$GITHUB_SHA" ]] &&
  git -C "$w" diff --quiet HEAD -- .github/workflows/api.yml scripts/test-admission-case-lock.sh infra/postgres/qa/composed-case-lock ||
  die 'the reviewed workflow checkout changed.'
docker_bin=(docker --host unix:///var/run/docker.sock)
docker_run=("${docker_bin[@]}" exec -i "$id")
identity=$(timeout -k 1s 8s "${docker_bin[@]}" container inspect --format '{{.Id}}/{{.Config.Image}}/{{.State.Running}}' "$id" 2>/dev/null) ||
  die 'cannot identify the hosted PostgreSQL service.'
[[ $identity == "$id/postgres:17.12/true" ]] || die 'unexpected PostgreSQL service.'
postgres=(--no-password --host=/var/run/postgresql --username=edu_migrate)
psql=("${docker_run[@]}" psql "${postgres[@]}" --no-psqlrc --quiet --tuples-only --no-align --set=ON_ERROR_STOP=1)
origin=eduverse_test
scratch=eduverse_admission_case_qa
expected_schema=$(timeout -k 1s 10s "${psql[@]}" --dbname="$origin" --command="
select current_database() || '/' || session_user || '/' || current_setting('server_version_num') || '/' ||
       case when (select count(*) from public.flyway_schema_history where success and version in ('117','122','123'))=3
            then 'case-lock-schema-present' else 'missing' end" 2>/dev/null) || die 'cannot attest the Flyway source schema.'
[[ $expected_schema == 'eduverse_test/edu_migrate/170012/case-lock-schema-present' ]] ||
  die 'unexpected native schema/version.'

dir=$w/infra/postgres/qa/composed-case-lock
temp=$(mktemp -d)
has_db=0
left=
right=
slot_open=0
# Prefer graceful psql exits, which unwind open transactions; stopping the
# host's docker-exec client alone does not prove its backend has closed.
# Each wrapper and native session has its own bounded lifetime.
close_sessions() {
  if ((slot_open)); then
    printf '\\q\n' >&7 || true
    printf '\\q\n' >&8 || true
    exec 7>&- 8>&-
    slot_open=0
  fi
  if [[ -n $left ]]; then wait "$left" 2>/dev/null || true; left=; fi
  if [[ -n $right ]]; then wait "$right" 2>/dev/null || true; right=; fi
}
drop_own_db() {
  local attempt
  if ((has_db)); then
    for attempt in 1 2 3; do
      if timeout -k 1s 4s "${psql[@]}" --dbname=postgres --command='drop database eduverse_admission_case_qa' >/dev/null 2>&1; then
        has_db=0
        return 0
      fi
      [[ $attempt == 3 ]] || sleep 1
    done
    return 1
  fi
}
finish() {
  local result=$?
  trap - EXIT
  close_sessions
  drop_own_db || { printf '%s\n' 'Native admission case lock: disposable database cleanup unverified.' >&2; result=1; }
  rm -rf -- "$temp"
  exit "$result"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM

# Docker exec sessions cannot include host files. Expand only the one fixed
# local include, no imported scripts, placeholders or psql process execution.
render() {
  local line
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line == '\ir guard.sql' ]]; then cat -- "$dir/guard.sql"
    else printf '%s\n' "$line"
    fi
  done < "$dir/$1"
}
run_file() {
  local name=$1
  shift
  render "$name" | timeout -k 2s 30s "${psql[@]}" --dbname="$scratch" --file=- "$@" 2>>"$temp/short.err"
}
assert_file() {
  local name=$1 expected=$2 actual
  shift 2
  actual=$(run_file "$name" "$@") || die "a disposable SQL stage failed ($name)."
  [[ $actual == "$expected" ]] || die "an unexpected coarse stage result ($name)."
}
fresh() {
  local closed_acl
  # A newly created database normally grants PUBLIC CONNECT. Keep it closed
  # while restricting and verifying that privilege; then open for owner-only QA.
  timeout -k 1s 10s "${psql[@]}" --dbname=postgres --command='create database eduverse_admission_case_qa template template0 allow_connections false' >/dev/null 2>&1 ||
    die 'a fresh admission-only database could not be created.'
  has_db=1
  timeout -k 1s 10s "${psql[@]}" --dbname=postgres --command='revoke connect on database eduverse_admission_case_qa from public' >/dev/null 2>&1 ||
    die 'cannot restrict admission-only database connections.'
  closed_acl=$(timeout -k 1s 10s "${psql[@]}" --dbname=postgres --command="
select case when not d.datallowconn and pg_get_userbyid(d.datdba)=session_user
       and not has_database_privilege('edu_app',d.oid,'CONNECT')
       and not exists (select from aclexplode(coalesce(d.datacl,acldefault('d',d.datdba))) a
         where a.grantee=0 and a.privilege_type='CONNECT')
       then 'case-db-closed-and-private' else 'unsafe' end
from pg_database d where d.datname='eduverse_admission_case_qa'" 2>/dev/null) ||
    die 'cannot verify the closed admission-only connection ACL.'
  [[ $closed_acl == case-db-closed-and-private ]] || die 'admission-only connection ACL was not private.'
  timeout -k 1s 10s "${psql[@]}" --dbname=postgres --command="alter database eduverse_admission_case_qa set idle_session_timeout = '12s'" >/dev/null 2>&1 ||
    die 'cannot bound idle admission-only connections.'
  timeout -k 1s 10s "${psql[@]}" --dbname=postgres --command='alter database eduverse_admission_case_qa allow_connections true' >/dev/null 2>&1 ||
    die 'cannot enable the verified private scratch database.'
  if ! timeout -k 2s 30s "${docker_run[@]}" pg_dump "${postgres[@]}" --dbname="$origin" --schema-only --no-owner --no-acl 2>/dev/null |
      timeout -k 2s 35s "${psql[@]}" --dbname="$scratch" --single-transaction --file=- >/dev/null 2>&1; then
    die 'schema-only source copy failed.'
  fi
  assert_file base-fixture.sql held_slot_fixture_ready
  assert_file receipt-fixture.sql held_atomic_fixture_ready --set=case_mode=replay
  assert_file witness-fixture.sql INERT_WITNESS_PREPARED
}
start() {
  mkfifo -- "$temp/officer.in" "$temp/manager.in"
  exec 7<>"$temp/officer.in" 8<>"$temp/manager.in"
  slot_open=1
  timeout -k 2s 55s "${psql[@]}" --dbname="$scratch" --file=- 7>&- 8>&- < "$temp/officer.in" > "$temp/officer.out" 2> "$temp/officer.err" &
  left=$!
  timeout -k 2s 55s "${psql[@]}" --dbname="$scratch" --file=- 7>&- 8>&- < "$temp/manager.in" > "$temp/manager.out" 2> "$temp/manager.err" &
  right=$!
}
await_marker() {
  local path=$1 marker=$2 want=${3:-1} seen i
  for ((i=0;i<100;i++)); do
    seen=$(grep -cFx -- "$marker" "$temp/$path.out" || true)
    [[ $seen == "$want" ]] && return
    sleep 0.05
  done
  die "a participant did not reach the expected stage ($marker)."
}
await_blocker() {
  local direction=$1 actual i deadline=$((SECONDS + 12))
  for ((i=0;i<80 && SECONDS<deadline;i++)); do
    actual=$(run_file observe-wait.sql --set="wait_direction=$direction") ||
      die 'native lock observation failed.'
    [[ $actual == EXACT_WAIT_OBSERVED ]] && return
    [[ $actual == WAIT_NOT_OBSERVED ]] || die 'unexpected native lock observation.'
    sleep 0.1
  done
  die 'the expected native blocker was not observed.'
}
finish_sessions() {
  printf '\\q\n' >&7
  printf '\\q\n' >&8
  exec 7>&- 8>&-
  slot_open=0
  wait "$left" || die 'officer connection did not close cleanly.'
  left=
  wait "$right" || die 'manager connection did not close cleanly.'
  right=
  rm -- "$temp/officer.in" "$temp/manager.in"
}
for scenario in officer-commit officer-rollback manager-first; do
  fresh
  start
  if [[ $scenario == manager-first ]]; then
    render manager-lock.sql >&8
    await_marker manager MANAGER_CASE_LOCKED
    render officer-stage.sql >&7
    await_marker officer OFFICER_ATTEMPT_START
    await_blocker officer
    render manager-read.sql >&8
    await_marker manager NO_COMMITTED_STRUCTURAL_RECEIPT
    await_marker officer OFFICER_RECEIPT_STAGED
    printf 'COMMIT;\nSELECT '\''OFFICER_TX_FINISHED'\'';\n' >&7
    await_marker officer OFFICER_TX_FINISHED
    render manager-lock.sql >&8
    await_marker manager MANAGER_CASE_LOCKED 2
    render manager-read.sql >&8
    await_marker manager COMMITTED_STRUCTURAL_RECEIPT_ONLY
    expected=1
  else
    render officer-stage.sql >&7
    await_marker officer OFFICER_RECEIPT_STAGED
    render manager-lock.sql >&8
    await_marker manager MANAGER_CASE_ATTEMPT_START
    await_blocker manager
    if [[ $scenario == officer-commit ]]; then
      printf 'COMMIT;\n' >&7
      marker=COMMITTED_STRUCTURAL_RECEIPT_ONLY
      expected=1
    else
      printf 'ROLLBACK;\n' >&7
      marker=NO_COMMITTED_STRUCTURAL_RECEIPT
      expected=0
    fi
    await_marker manager MANAGER_CASE_LOCKED
    render manager-read.sql >&8
    await_marker manager "$marker"
  fi
  finish_sessions
  assert_file audit.sql UNCHANGED_CASE_AND_EVIDENCE_COUNTS --set="expected_receipts=$expected"
  drop_own_db || die 'admission-only database cleanup failed.'
done
printf '%s\n' 'Native admission case lock: three isolated structural sequences and database teardown passed.'
