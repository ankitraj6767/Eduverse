#!/usr/bin/env bash
# Local synthetic logical restore rehearsal. Never accepts a connection string,
# an existing PGDATA, or an input backup. No application processes are started.
set +x
set -euo pipefail
umask 077

die() { echo "Recovery drill: $*" >&2; exit 1; }
apply=0
preflight=0
reviewed_inventory=
case "${1-}:$#" in
  :0) ;;
  --apply-reviewed-synthetic:1) die 'reviewed synthetic SQL inventory SHA-256 required' ;;
  --apply-reviewed-synthetic:2)
    [[ $2 =~ ^[0-9a-f]{64}$ ]] || die 'reviewed synthetic SQL inventory SHA-256 must be 64 lowercase hex digits'
    apply=1
    reviewed_inventory=$2
    ;;
  --preflight-only:1) preflight=1 ;;
  --help:1)
    cat <<'USAGE'
Usage: bash scripts/test-recovery.sh [--preflight-only | --apply-reviewed-synthetic SHA256]

Default: restore a freshly generated synthetic dump and preview one Cedar row.
The explicit flag needs the independently reviewed SHA-256 from a preflight
or preview of the exact frozen checkout. It applies only that reviewed row to
a separate disposable copy. Mismatched inputs are refused before startup.
Preflight only checks seven locally trusted PostgreSQL tools and the synthetic
SQL inventory. It does not create a directory, start PostgreSQL, or run SQL.
Requires one direct PostgreSQL 17 tool bundle with matching patch versions.
Set PG_BINDIR to its bin directory if the direct binaries are not on PATH.
No existing database, user-provided archive, app, or network listener is used.
USAGE
    exit 0
    ;;
  *) die 'unsupported arguments; use --help' ;;
esac
[[ $(id -u) != 0 ]] || die 'run as an unprivileged user'
[[ -z ${PGDATA:-}${PGHOST:-}${PGHOSTADDR:-}${PGPORT:-}${PGSERVICE:-}${PGSERVICEFILE:-}${PGDATABASE:-}${PGUSER:-}${DATABASE_URL:-}${EDU_DB_URL:-} ]] ||
  die 'unset existing database connection/data settings; this uses a private Unix socket'
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
fixtures="$repo/infra/postgres/recovery"
migrations="$repo/apps/api/src/main/resources/db/migration"
utilities=(initdb pg_ctl postgres psql pg_dump pg_restore createdb)
tool_dir=
for utility in "${utilities[@]}"; do
  if [[ -n ${PG_BINDIR:-} ]]; then
    [[ $PG_BINDIR = /* && -x $PG_BINDIR/$utility ]] || die "missing trusted PostgreSQL binary: $utility"
    binary="$PG_BINDIR/$utility"
  else
    binary=$(type -P "$utility") || die "missing PostgreSQL 17 tool: $utility"
  fi
  binary=$(realpath -e -- "$binary" 2>/dev/null) || die "cannot resolve PostgreSQL binary: $utility"
  [[ -f $binary && -x $binary && ${binary##*/} == "$utility" ]] ||
    die "expected direct PostgreSQL binary: $utility (set PG_BINDIR to the tool bundle)"
  dir=${binary%/*}
  # initdb and pg_ctl locate a sibling postgres. Verify the executable they
  # will locate, not another same-version engine resolved independently via PATH.
  [[ -z $tool_dir || $tool_dir == "$dir" ]] || die "PostgreSQL binaries must share one resolved directory: $utility"
  tool_dir=$dir
  declare "$utility=$binary"
done
pg_patch=
for utility in "${utilities[@]}"; do
  if ! version=$(timeout -k 2s 5s env -i PATH="$PATH" LC_ALL=C "${!utility}" --version 2>/dev/null); then
    die "could not verify PostgreSQL version: $utility"
  fi
  [[ $version =~ ^$utility\ \(PostgreSQL\)\ (17\.[0-9]+)([[:space:]]|$) ]] || die "$utility must be PostgreSQL 17"
  patch=${BASH_REMATCH[1]}
  [[ -z $pg_patch || $pg_patch == "$patch" ]] || die "PostgreSQL tool patch mismatch: $utility"
  pg_patch=$patch
done

# Inventory the exact reviewed source paths before even creating a work area.
# Version numbers may legitimately have gaps; duplicate numbers may not.
safe_source() {
  local path=$1 canonical
  [[ -f $path && -r $path && -s $path && ! -L $path ]] ||
    die "missing, empty or non-regular synthetic SQL source: ${path##*/}"
  canonical=$(realpath -e -- "$path" 2>/dev/null) || die 'cannot resolve synthetic SQL source'
  [[ $canonical == "$path" ]] || die 'symlink in synthetic SQL source path'
}
sources=("$repo/infra/postgres/demo-school.sql" "$repo/infra/postgres/live-report-card.sql")
for fixture in before.sql assert.sql current.sql preview.sql apply.sql; do
  sources+=("$fixtures/$fixture")
done
for source in "${sources[@]}"; do safe_source "$source"; done
shopt -s nullglob
# Refuse SQL kinds this native runner cannot replay, rather than sealing an
# inventory that silently drops a repeatable or malformed migration.
migration_inputs=("$migrations"/*.sql)
shopt -u nullglob
((${#migration_inputs[@]} >= 41)) || die 'fixture requires V41 or later migrations'
mapfile -d '' -t ordered < <(printf '%s\0' "${migration_inputs[@]}" | LC_ALL=C sort -zV)
((${#ordered[@]} == ${#migration_inputs[@]})) || die 'cannot order synthetic migrations'
declare -A seen=()
for migration in "${ordered[@]}"; do
  [[ ${migration##*/} =~ ^V([1-9][0-9]*)__[a-z0-9_]+[.]sql$ ]] || die 'invalid synthetic migration filename'
  number=${BASH_REMATCH[1]}
  [[ ! ${seen[$number]+present} ]] || die 'duplicate synthetic migration version'
  seen[$number]=1
  safe_source "$migration"
done
[[ ${seen[1]+present} && ${seen[41]+present} ]] || die 'synthetic inventory lacks V1 or V41'
relative=()
for source in "${sources[@]}" "${ordered[@]}"; do relative+=("${source#"$repo/"}"); done
inventory_digest() (
  cd -- "$1" || exit
  local digest
  digest=$(LC_ALL=C sha256sum -- "${relative[@]}" | sha256sum) || exit
  printf '%s\n' "${digest%% *}"
)
inventory=$(inventory_digest "$repo") || die 'cannot hash exact synthetic SQL inventory'
[[ $inventory =~ ^[0-9a-f]{64}$ ]] || die 'invalid synthetic SQL inventory digest'
if ((apply)) && [[ $reviewed_inventory != "$inventory" ]]; then
  die 'reviewed synthetic SQL inventory differs from the current checkout'
fi
if ((preflight)); then
  printf 'Recovery preflight: PostgreSQL %s (7 tools); %s migrations and %s fixture inputs; SQL inventory SHA-256 %s.\n' \
    "$pg_patch" "${#ordered[@]}" "${#sources[@]}" "$inventory"
  echo 'Preflight only: no PostgreSQL start, SQL, backup, restore or recovery proof.'
  exit 0
fi

printf 'Synthetic SQL inventory SHA-256 %s.\n' "$inventory"
work=$(mktemp -d /tmp/eduverse-recovery.XXXXXXXX)
started=0
stage=freeze
clean() {
  code=$?
  trap - EXIT
  trap '' INT TERM
  if ((started)); then
    if ! timeout -k 3s 20s env -i PATH="$PATH" HOME="$work" LC_ALL=C "$pg_ctl" --pgdata="$work/pg" -m fast -w stop >/dev/null 2>&1; then
      echo 'Recovery drill could not stop its private server; kept its local workspace for cleanup.' >&2
      printf 'Synthetic recovery diagnostic: stage=cleanup status=1.\n' >&2
      exit 1
    fi
  fi
  if ! rm -rf -- "$work" || [[ -e $work || -L $work ]]; then
    echo 'Recovery drill could not remove its private workspace.' >&2
    printf 'Synthetic recovery diagnostic: stage=cleanup status=1.\n' >&2
    exit 1
  fi
  if ((code == 0 && started)); then
    echo 'Recovery rehearsal completed and private workspace removed.'
  elif ((code != 0)); then
    printf 'Synthetic recovery diagnostic: stage=%s status=%d.\n' "$stage" "$code" >&2
  fi
  exit "$code"
}
trap clean EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# A reviewed inventory must describe the bytes the database will actually read.
# Keep a private copy before starting PostgreSQL and reject changes while copying.
snapshot="$work/reviewed-sql"
mkdir -m 700 -- "$snapshot" "$work/socket"
for path in "${relative[@]}"; do
  safe_source "$repo/$path"
  mkdir -p -- "$snapshot/${path%/*}"
  timeout -k 2s 5s cp --no-dereference -T -- "$repo/$path" "$snapshot/$path" ||
    die 'could not freeze synthetic SQL source'
  safe_source "$snapshot/$path"
  chmod 0400 -- "$snapshot/$path"
done
frozen_inventory=$(inventory_digest "$snapshot") || die 'cannot hash frozen synthetic SQL inventory'
[[ $frozen_inventory == "$inventory" ]] || die 'synthetic SQL changed while freezing the reviewed inventory'
fixtures="$snapshot/infra/postgres/recovery"
cd -- "$work"

safe=(env -i PATH="$PATH" HOME="$work" LC_ALL=C PGCONNECT_TIMEOUT=5 PGTZ=UTC)
conn=(--host="$work/socket" --port=5432 --username=drill_admin --no-password)
sql() { timeout -k 2s 45s "${safe[@]}" "$psql" "${conn[@]}" -X -q -v ON_ERROR_STOP=1 --dbname="$1" "${@:2}"; }
# Keep raw psql diagnostics in the private drill workspace. Only fixed probe
# names, a five-character SQLSTATE (when supplied by psql), and numeric status
# may leave on failure. Successful assertion stdout must still be empty.
assert_sql() {
  local status probe=unknown sqlstate=unknown line
  local output="$work/assert.out" errors="$work/assert.err"
  if sql "$@" >"$output" 2>"$errors"; then
    if [[ ! -s $output ]]; then return 0; fi
    status=1
  else
    status=$?
  fi
  if [[ -f $errors && ! -L $errors && $(wc -c <"$errors") -le 16384 ]]; then
    while IFS= read -r line; do
      case "$line" in
        eduverse-recovery-probe=owner-catalog) probe=owner-catalog ;;
        eduverse-recovery-probe=owner-verdict-acl) probe=owner-verdict-acl ;;
        eduverse-recovery-probe=verdict-private) probe=verdict-private ;;
        eduverse-recovery-probe=no-scope) probe=no-scope ;;
        eduverse-recovery-probe=malformed) probe=malformed ;;
        eduverse-recovery-probe=cedar) probe=cedar ;;
        eduverse-recovery-probe=willow) probe=willow ;;
      esac
      if [[ $line =~ ^psql:[^[:cntrl:]]+:[0-9]+:[[:space:]]+ERROR:[[:space:]]+([A-Z0-9]{5})$ ]]; then
        sqlstate=${BASH_REMATCH[1]}
      fi
    done <"$errors"
  fi
  printf 'Synthetic recovery assertion diagnostic: stage=%s probe=%s sqlstate=%s status=%d.\n' "$stage" "$probe" "$sqlstate" "$status" >&2
  return "$status"
}
db() {
  case "$1" in drill_source|drill_backup|drill_current) ;; *) die 'unexpected target';; esac
  timeout -k 2s 15s "${safe[@]}" "$createdb" "${conn[@]}" "$1"
}
archive_fingerprint() {
  local filename=$1 header digest
  [[ -f $filename && ! -L $filename && -s $filename ]] ||
    die 'expected a regular local synthetic backup archive'
  header=$(LC_ALL=C od -An -N5 -v -tx1 -- "$filename") || die 'could not read synthetic backup header'
  [[ ${header//[[:space:]]/} == 5047444d50 ]] || die 'expected PostgreSQL custom backup header'
  digest=$(LC_ALL=C sha256sum -- "$filename") || die 'could not hash synthetic backup'
  digest=${digest%% *}
  [[ $digest =~ ^[0-9a-f]{64}$ ]] || die 'invalid synthetic backup fingerprint'
  printf '%s\n' "$digest"
}

restore_same_archive() {
  local target=$1 current
  current=$(archive_fingerprint "$archive") || return 1
  [[ $current == "$archive_sha" ]] || die 'synthetic backup changed before restore'
  timeout -k 3s 45s "${safe[@]}" "$pg_restore" "${conn[@]}" --exit-on-error --single-transaction \
    --dbname="$target" "$archive" >/dev/null 2>&1 || die 'synthetic restore failed'
  current=$(archive_fingerprint "$archive") || return 1
  [[ $current == "$archive_sha" ]] || die 'synthetic backup changed during restore'
}

elapsed=$SECONDS
stage=init
timeout -k 2s 30s "${safe[@]}" "$initdb" -D "$work/pg" --username=drill_admin --auth-local=trust --auth-host=reject   --no-locale --encoding=UTF8 --no-instructions >"$work/init.log" 2>&1 || die 'private cluster initialization failed'
started=1
stage=start
timeout -k 2s 30s "${safe[@]}" "$pg_ctl" --pgdata="$work/pg" -l "$work/postgres.log" -w -t 20 start   -o "-c listen_addresses='' -c unix_socket_directories='$work/socket' -c unix_socket_permissions=0700 -c port=5432"   >"$work/start.log" 2>&1 || die 'private cluster did not start'
stage=isolation
listener=$(sql postgres -At -c "select current_setting('listen_addresses')") || die 'could not verify listener'
data_dir=$(sql postgres -At -c "select current_setting('data_directory')") || die 'could not verify data directory'
socket_dir=$(sql postgres -At -c "select current_setting('unix_socket_directories')") || die 'could not verify socket directory'
[[ -z $listener && $data_dir == "$work/pg" && $socket_dir == "$work/socket" ]] || die 'unexpected listener or cluster paths'
socket_mode=$(sql postgres -At -c "select current_setting('unix_socket_permissions')" 2>/dev/null) ||
  die 'could not verify private socket permissions'
[[ $socket_mode == 0700 ]] || die 'unexpected private socket permissions'
stage=create-dbs
sql postgres -c 'create role edu_app login nosuperuser nobypassrls'
db drill_source
db drill_backup
db drill_current

# Migrate only the new source DB; the restored copies get their schema/ACLs
# exclusively from this run's dump. Flyway history itself is not exercised.
stage=migrate
for migration in "${ordered[@]}"; do
  sql drill_source --single-transaction -f "$snapshot/${migration#"$repo/"}" >/dev/null || die "migration failed: ${migration##*/}"
done
stage=seed
sql drill_source -v registrar_subject=qa-restore-registrar -f "$snapshot/infra/postgres/demo-school.sql"
sql drill_source -v registrar_subject=qa-restore-registrar -v reviewer_subject=qa-restore-reviewer   -v publisher_subject=qa-restore-publisher -v guardian_subject=qa-restore-guardian   -v student_subject=qa-restore-student -f "$snapshot/infra/postgres/live-report-card.sql"
sql drill_source -f "$fixtures/before.sql"
stage=source-assert
assert_sql drill_source -v expected_guardian=t -v expected_clean=t -v expected_willow=f -v expected_history=t -f "$fixtures/assert.sql"
stage=clock
backup_clock=$(sql drill_source -At -c "select to_char(clock_timestamp() at time zone 'UTC','YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"')" 2>/dev/null) ||
  die 'could not obtain synthetic pre-dump clock'
[[ $backup_clock =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{6}Z$ ]] ||
  die 'invalid synthetic pre-dump clock'
printf 'Synthetic pre-dump clock: %s\n' "$backup_clock"
stage=dump
archive="$work/rehearsal.dump"
timeout -k 3s 45s "${safe[@]}" "$pg_dump" "${conn[@]}" --format=custom --file="$archive" drill_source >/dev/null 2>&1 ||
  die 'synthetic backup creation failed'
archive_sha=$(archive_fingerprint "$archive") || exit 1
chmod 0400 -- "$archive"
stage=restore-backup
restore_same_archive drill_backup
stage=restore-current
restore_same_archive drill_current
printf 'Synthetic archive SHA-256 matched before and after both restores: %s.\n' "$archive_sha"
stage=backup-assert
assert_sql drill_backup -v expected_guardian=t -v expected_clean=t -v expected_willow=f -v expected_history=t -f "$fixtures/assert.sql"
# Prove that the second restored copy is sound before the simulation can
# overwrite controls (for example the guardian revocation timestamp).
stage=current-pristine-assert
assert_sql drill_current -v expected_guardian=t -v expected_clean=t -v expected_willow=f -v expected_history=t \
  -f "$fixtures/assert.sql" || die 'restored current-state copy failed baseline checks'
stage=simulate
sql drill_current -f "$fixtures/current.sql"
stage=current-simulated-assert
assert_sql drill_current -v expected_guardian=f -v expected_clean=f -v expected_willow=t -v expected_history=f -f "$fixtures/assert.sql"
# Export only the one reviewed missing revision, never identity/ACL/verdict
# state, current publication pointers, binary objects or another tenant's rows.
stage=preview
sql drill_backup -f "$fixtures/preview.sql" >"$work/cedar-preview.csv"
preview_size=$(wc -c < "$work/cedar-preview.csv")
((preview_size > 1 && preview_size <= 4096)) || die 'expected exactly one bounded complete reviewed preview row'
preview_last_byte=$(LC_ALL=C od -An -j "$((preview_size - 1))" -N1 -tx1 -- "$work/cedar-preview.csv")
[[ ${preview_last_byte//[[:space:]]/} == 0a && $(wc -l < "$work/cedar-preview.csv") -eq 1 ]] ||
  die 'expected exactly one bounded complete reviewed preview row'
echo 'Verified synthetic preview: Cedar report-card history, revision 1 only.'
if ((apply)); then
  stage=apply
  sql drill_current -f "$fixtures/apply.sql"
  stage=repaired-assert
  assert_sql drill_current -v expected_guardian=f -v expected_clean=f -v expected_willow=t -v expected_history=t -f "$fixtures/assert.sql"
  echo 'Reviewed repair verified: Cedar history recovered; Willow activity and newer Cedar access denials retained.'
else
  echo 'Preview only. After independently reviewing this frozen inventory, use --apply-reviewed-synthetic SHA256 for the isolated single-row repair.'
fi
echo "Elapsed local drill: $((SECONDS-elapsed))s. This does not validate production RPO or RTO."
