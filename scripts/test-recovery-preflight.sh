#!/usr/bin/env bash
# Offline mock-only checks. No real PostgreSQL tool or rehearsal runtime.
set -euo pipefail
umask 077

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
tmp=$(mktemp -d /tmp/eduverse-recovery-preflight-mock.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
repo="$tmp/synthetic repo"
pg="$tmp/tools"
fixture="$repo/infra/postgres/recovery"
migrations="$repo/apps/api/src/main/resources/db/migration"
mkdir -p -- "$repo/scripts" "$pg" "$fixture" "$migrations" "$tmp/bin"
cp -- "$source_dir/test-recovery.sh" "$repo/scripts/"
candidate="$repo/scripts/test-recovery.sh"

for fixture_file in "$repo/infra/postgres/demo-school.sql" "$repo/infra/postgres/live-report-card.sql" \
  "$fixture"/{before,assert,current,preview,apply}.sql; do
  printf '%s\n' '-- inert synthetic fixture' >"$fixture_file"
done
for i in $(seq 1 41); do printf '%s\n' '-- inert migration' >"$migrations/V${i}__inert.sql"; done

cat >"$pg/mock-template" <<'MOCK'
#!/bin/bash
set -euo pipefail
p=${0%/*}
name=${0##*/}
if [[ $# != 1 || $1 != --version || ${PGAPPNAME+x} ]]; then
  printf '%s\n' 'UNEXPECTED_RUNTIME_OR_ENV' >>"$p/trace"
  exit 90
fi
printf '%s\n' "$name" >>"$p/trace"
printf '%s (PostgreSQL) %s (Synthetic Distribution)\n' "$name" "$(cat "$p/$name.patch")"
MOCK
for tool in initdb pg_ctl postgres psql pg_dump pg_restore createdb; do
  cp -- "$pg/mock-template" "$pg/$tool"
  chmod 0700 "$pg/$tool"
  printf '%s\n' 17.12 >"$pg/$tool.patch"
done

cat >"$tmp/bin/mktemp" <<'MOCK'
#!/bin/bash
printf '%s\n' 'UNEXPECTED_WORKSPACE_CREATION' >>"${0%/*}/../tools/trace"
exit 90
MOCK
chmod 0700 "$tmp/bin/mktemp"

run_case() {
  local result="$tmp/result" status required=$1 expected=$2
  shift 2
  : >"$pg/trace"
  status=0
  env -i PATH="$tmp/bin:/usr/bin:/bin" HOME="$tmp" PG_BINDIR="$pg" PGAPPNAME='scrubbed-synthetic-marker' \
    "$@" >"$result" 2>&1 || status=$?
  if [[ $status != "$required" ]] || ! grep -Fq -- "$expected" "$result"; then
    printf 'Incorrect preflight status/message (actual %s):\n' "$status" >&2
    cat -- "$result" >&2
    return 1
  fi
  if grep -q 'UNEXPECTED_' "$pg/trace"; then
    echo 'Mock preflight unexpectedly attempted workspace creation, SQL/runtime or leaked environment' >&2
    return 1
  fi
}
expect_reviewed_handoff() {
  local status=0
  : >"$pg/trace"
  env -i PATH="$tmp/bin:/usr/bin:/bin" HOME="$tmp" PG_BINDIR="$pg" bash "$candidate" "$@" >"$tmp/result" 2>&1 || status=$?
  [[ $status == 90 ]] || { echo "Expected mock mktemp handoff" >&2; return 1; }
  grep -Fxq -- "Synthetic SQL inventory SHA-256 $reviewed." "$tmp/result"
  [[ $(wc -l <"$pg/trace") == 8 && $(tail -n 1 "$pg/trace") == UNEXPECTED_WORKSPACE_CREATION ]]
  if grep -q UNEXPECTED_RUNTIME_OR_ENV "$pg/trace"; then return 1; fi
}
exact='Recovery preflight: PostgreSQL 17.12 (7 tools); 41 migrations and 7 fixture inputs; SQL inventory SHA-256'
run_case 0 "$exact" bash "$candidate" --preflight-only
grep -Eq 'SQL inventory SHA-256 [0-9a-f]{64}\.$' "$tmp/result"
grep -Fxq 'Preflight only: no PostgreSQL start, SQL, backup, restore or recovery proof.' "$tmp/result"
[[ $(wc -l <"$pg/trace") == 7 ]]
cp "$tmp/result" "$tmp/first"
reviewed=$(sed -n 's/.*SQL inventory SHA-256 \([a-f0-9]\{64\}\)\.$/\1/p' "$tmp/first")
[[ $reviewed =~ ^[a-f0-9]{64}$ ]]

# PATH discovery is valid only for a complete direct bundle. No tool may run
# even with --version when resolutions disagree on its engine directory.
run_case 0 "$exact" PG_BINDIR= PATH="$tmp/bin:$pg:/usr/bin:/bin" bash "$candidate" --preflight-only
[[ $(wc -l <"$pg/trace") == 7 ]]
mkdir "$tmp/other-tools"
cp "$pg/postgres" "$tmp/other-tools/postgres"
cp "$pg/postgres.patch" "$tmp/other-tools/postgres.patch"
mv "$pg/postgres" "$pg/postgres.saved"
ln -s "$tmp/other-tools/postgres" "$pg/postgres"
run_case 1 'PostgreSQL binaries must share one resolved directory: postgres' bash "$candidate" --preflight-only
[[ ! -s $pg/trace && ! -e $tmp/other-tools/trace ]]
rm "$pg/postgres"
run_case 1 'PostgreSQL binaries must share one resolved directory: postgres' \
  PG_BINDIR= PATH="$tmp/bin:$pg:$tmp/other-tools:/usr/bin:/bin" bash "$candidate" --preflight-only
[[ ! -s $pg/trace && ! -e $tmp/other-tools/trace ]]
mv "$pg/postgres.saved" "$pg/postgres"
mv "$pg/psql" "$pg/not-a-tool-wrapper"
ln -s "$pg/not-a-tool-wrapper" "$pg/psql"
run_case 1 'expected direct PostgreSQL binary: psql' bash "$candidate" --preflight-only
[[ ! -s $pg/trace ]]
rm "$pg/psql"
mv "$pg/not-a-tool-wrapper" "$pg/psql"

# The sentinel mock never creates a directory or executes any database tool.
expect_reviewed_handoff
expect_reviewed_handoff --apply-reviewed-synthetic "$reviewed"
run_case 1 'reviewed synthetic SQL inventory SHA-256 required' bash "$candidate" --apply-reviewed-synthetic
[[ ! -s "$pg/trace" ]]
run_case 1 'reviewed synthetic SQL inventory SHA-256 must be 64 lowercase hex digits' bash "$candidate" --apply-reviewed-synthetic X
[[ ! -s "$pg/trace" ]]
cp -a "$repo" "$tmp/another path"
run_case 0 "$exact" bash "$tmp/another path/scripts/test-recovery.sh" --preflight-only
cmp "$tmp/first" "$tmp/result"

mv "$pg/psql" "$pg/psql.saved"
run_case 1 'missing trusted PostgreSQL binary: psql' bash "$candidate" --preflight-only
mv "$pg/psql.saved" "$pg/psql"
printf '%s\n' 17.11 >"$pg/pg_dump.patch"
run_case 1 'PostgreSQL tool patch mismatch: pg_dump' bash "$candidate" --preflight-only
printf '%s\n' 16.12 >"$pg/pg_dump.patch"
run_case 1 'pg_dump must be PostgreSQL 17' bash "$candidate" --preflight-only
printf '%s\n' 17.12 >"$pg/pg_dump.patch"

run_case 1 'unset existing database connection/data settings' PGHOST=127.0.0.1 bash "$candidate" --preflight-only
[[ ! -s "$pg/trace" ]]
run_case 1 'unsupported arguments' bash "$candidate" --preflight-only --apply-reviewed-synthetic
[[ ! -s "$pg/trace" ]]

cp "$fixture/apply.sql" "$tmp/held"
rm "$fixture/apply.sql"
run_case 1 'missing, empty or non-regular synthetic SQL source: apply.sql' bash "$candidate" --preflight-only
run_case 1 'missing, empty or non-regular synthetic SQL source: apply.sql' bash "$candidate"
run_case 1 'missing, empty or non-regular synthetic SQL source: apply.sql' bash "$candidate" --apply-reviewed-synthetic "$reviewed"
: >"$fixture/apply.sql"
run_case 1 'missing, empty or non-regular synthetic SQL source: apply.sql' bash "$candidate" --preflight-only
rm "$fixture/apply.sql"
cp "$tmp/held" "$fixture/apply.sql"

mv "$fixture" "$tmp/recovery elsewhere"
ln -s "$tmp/recovery elsewhere" "$fixture"
run_case 1 'symlink in synthetic SQL source path' bash "$candidate" --preflight-only
rm "$fixture"
mv "$tmp/recovery elsewhere" "$fixture"

for unsupported in R__inert_control.sql V122_inert.sql; do
  printf '%s\n' '-- inert unsupported migration kind' >"$migrations/$unsupported"
  run_case 1 'invalid synthetic migration filename' bash "$candidate" --preflight-only
  rm -- "$migrations/$unsupported"
done

cp "$migrations/V17__inert.sql" "$migrations/V17__duplicate.sql"
run_case 1 'duplicate synthetic migration version' bash "$candidate" --preflight-only
rm "$migrations/V17__duplicate.sql"
mv "$migrations/V41__inert.sql" "$migrations/V42__inert.sql"
run_case 1 'synthetic inventory lacks V1 or V41' bash "$candidate" --preflight-only
mv "$migrations/V42__inert.sql" "$migrations/V41__inert.sql"

printf '%s\n' '-- sanctioned synthetic-only content change' >>"$fixture/current.sql"
run_case 0 "$exact" bash "$candidate" --preflight-only
if cmp -s "$tmp/first" "$tmp/result"; then
  echo 'SQL content drift did not change inventory hash' >&2
  exit 1
fi
run_case 1 'reviewed synthetic SQL inventory differs from the current checkout' bash "$candidate" --apply-reviewed-synthetic "$reviewed"
echo '26 mock-only recovery preflight cases passed; no PostgreSQL process or rehearsal was started.'
