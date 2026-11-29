#!/usr/bin/env bash
# Test-only qualification, after the ordinary API job has applied Flyway.
set -Eeuo pipefail
export LC_ALL=C
w=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
die() { printf 'Native finance checkpoint: %s\n' "$1" >&2; exit 1; }
id=${EDUVERSE_QA_PG_SERVICE_ID:-}
[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_JOB:-} == postgres-integration &&
   ${GITHUB_REPOSITORY:-} == ankitraj6767/Eduverse && ${GITHUB_EVENT_NAME:-} == push &&
   ${GITHUB_REF:-} == refs/heads/main && $id =~ ^[a-f0-9]{64}$ ]] || die 'not the ordinary hosted disposable API service.'
docker_bin=(docker --host unix:///var/run/docker.sock)
docker_run=("${docker_bin[@]}" exec -i "$id")
identity=$("${docker_bin[@]}" container inspect --format '{{.Id}}/{{.Config.Image}}/{{.State.Running}}' "$id" 2>/dev/null) ||
  die 'cannot identify the hosted PostgreSQL service.'
[[ $identity == "$id/postgres:17.12/true" ]] || die 'unexpected PostgreSQL service.'
postgres=(--no-password --host=/var/run/postgresql --username=edu_migrate)
psql=("${docker_run[@]}" psql "${postgres[@]}" --no-psqlrc --quiet --tuples-only --no-align --set=ON_ERROR_STOP=1)
origin=eduverse_test
scratch=eduverse
expected_schema=$("${psql[@]}" --dbname="$origin" --command="
select current_database() || '/' || session_user || '/' || current_setting('server_version_num') || '/' ||
       case when exists (select from public.flyway_schema_history where success and version = '123')
            then 'checkpoint-schema-present' else 'missing' end" 2>/dev/null) ||
  die 'cannot attest the Flyway source schema.'
[[ $expected_schema == 'eduverse_test/edu_migrate/170012/checkpoint-schema-present' ]] || die 'unexpected native schema/version.'
alias_scratch=0
cleanup() {
  if ((alias_scratch)); then
    "${psql[@]}" --dbname=postgres --command='drop database eduverse' >/dev/null 2>&1 || return 1
    alias_scratch=0
  fi
}
finish() {
  local result=$?
  trap - EXIT
  cleanup || { printf '%s\n' 'Native finance checkpoint: disposable database cleanup unverified.' >&2; exit 1; }
  exit "$result"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM
# No IF NOT EXISTS, FORCE, environment connection-string or cross-container fallback.
"${psql[@]}" --dbname=postgres --command='create database eduverse template template0' >/dev/null 2>&1 ||
  die 'a fresh dedicated database could not be created.'
alias_scratch=1
"${psql[@]}" --dbname=postgres --command='revoke connect on database eduverse from public' >/dev/null 2>&1 ||
  die 'cannot restrict test database connections.'
# Dump only existing schema. No original data, app credentials, grants, or intermediate files.
if ! "${docker_run[@]}" pg_dump "${postgres[@]}" --dbname="$origin" --schema-only --no-owner --no-acl 2>/dev/null |
     "${psql[@]}" --dbname="$scratch" --single-transaction --file=- >/dev/null 2>&1; then
  die 'schema-only copy failed.'
fi
fixture=$w/infra/postgres/qa/pre-attendance-owner-fixture.sql
checkpoint=$w/infra/postgres/qa/pre-attendance-owner-checkpoint.sql
case_id=6d350000-0000-4000-8000-000000000001
learner=6d350000-0000-4000-8000-000000000002
invoice=6d350000-0000-4000-8000-000000000003
payment=6d350000-0000-4000-8000-000000000004
operation=6d350000-0000-4000-8000-000000000005
recorder=native-fixture-recorder
seed() {
  "${psql[@]}" --dbname="$scratch" --file=- \
    --set="part_lineage=$1" --set="part_receipt=$2" --set="part_attendance=$3" \
    --set=school=ab100000-0000-4000-8000-000000000001 \
    --set=year=ae010000-0000-4000-8001-000000000001 --set=class=ae010000-0000-4000-8002-000000000001 \
    --set=form=ae010000-0000-4000-8007-000000000001 --set=pipeline=6d350000-0000-4000-8000-000000000006 \
    --set=plan=6d350000-0000-4000-8000-000000000007 --set=guardian=native-fixture-applicant \
    --set="case_id=$case_id" --set="learner=$learner" --set="invoice=$invoice" --set="payment=$payment" \
    --set="operation=$operation" --set="recorder=$recorder" < "$fixture" >/dev/null 2>&1 ||
    die 'typed synthetic fixture setup failed.'
}
assert_checkpoint() {
  local category=$1 expected=$2 actual
  actual=$("${psql[@]}" --dbname="$scratch" --file=- \
    --set="case_id=$case_id" --set="learner=$learner" --set="invoice=$invoice" --set="payment=$payment" \
    --set="operation=$operation" --set="recorder=$recorder" --set="statement_learner=$3" \
    --set="statement_invoice=$invoice" --set="statement_operation=$operation" \
    --set=statement_currency=INR --set=statement_received_on=2026-11-28 --set="statement_minor=$4" \
    < "$checkpoint" 2>/dev/null) || die "read-only query could not complete ($category)."
  [[ $actual == "$expected" ]] || die "unexpected coarse result ($category)."
}
seed true false false
assert_checkpoint no-receipt unverified "$learner" 210001
seed false true false
assert_checkpoint exact-match pre_attendance_exact_offline_receipt_ready "$learner" 210001
assert_checkpoint statement-learner unverified 6d350000-0000-4000-8000-000000000009 210001
assert_checkpoint statement-minor unverified "$learner" 210000
seed false false true
assert_checkpoint after-attendance unverified "$learner" 210001
cleanup || die 'disposable database cleanup failed.'
printf '%s\n' 'Native finance checkpoint: exact fixture and four rejection controls passed; temporary database removed.'
