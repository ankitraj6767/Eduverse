#!/usr/bin/env bash
# Mock-only checks of reviewed SQL byte custody. No PostgreSQL binary or daemon.
set -euo pipefail
umask 077

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
tmp=$(mktemp -d /tmp/eduverse-recovery-snapshot-mock.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
repo="$tmp/synthetic repo"
fixture="$repo/infra/postgres/recovery"
migrations="$repo/apps/api/src/main/resources/db/migration"
mkdir -p -- "$repo/scripts" "$fixture" "$migrations" "$tmp/tools" "$tmp/bin"
cp -- "$source_dir/test-recovery.sh" "$repo/scripts/"
for path in "$repo/infra/postgres/"{demo-school,live-report-card}.sql \
  "$fixture/"{before,assert,current,preview,apply}.sql; do
  printf '%s\n' '-- reviewed mock fixture bytes' >"$path"
done
for i in $(seq 1 41); do
  printf '%s\n' "-- reviewed mock migration $i" >"$migrations/V${i}__inert.sql"
done

cat >"$tmp/tools/mock" <<'MOCK'
#!/bin/bash
set -euo pipefail
name=${0##*/}
top=$(dirname -- "${0%/*}")
if [[ $# == 1 && $1 == --version ]]; then
  printf '%s (PostgreSQL) 17.12\n' "$name"
  exit 0
fi
printf '%s\n' "$name" >>"$top/trace"
case "$name" in
  initdb)
    printf '%s\n' "$PWD" >"$top/work"
    # A later normal checkout edit must not change what the rehearsal consumes.
    printf '%s\n' '-- later checkout edit' >"$top/synthetic repo/infra/postgres/recovery/apply.sql"
    ;;
  psql)
    while (($#)); do
      case "$1" in
        -c)
          case "$2" in
            *listen_addresses*) echo ;;
            *data_directory*) printf '%s\n' "$PWD/pg" ;;
            *unix_socket_directories*) printf '%s\n' "$PWD/socket" ;;
            *unix_socket_permissions*) printf '%s\n' '0700' ;;
            *clock_timestamp*) printf '%s\n' '2000-01-01T00:00:00.000000Z' ;;
            'create role edu_app login nosuperuser nobypassrls') ;;
            *) exit 91 ;;
          esac
          shift
          ;;
        -f)
          [[ $2 == "$PWD/reviewed-sql/"* && -f $2 && ! -L $2 && $(stat -c %a -- "$2") == 400 ]]
          grep -q '^-- reviewed mock ' "$2"
          printf 'read %s\n' "${2#"$PWD/reviewed-sql/"}" >>"$top/trace"
          if [[ $2 == */preview.sql ]]; then printf '%s\n' 'mock-preview-row'; fi
          shift
          ;;
      esac
      shift
    done
    ;;
  pg_dump)
    if [[ -f $top/refuse-dump ]]; then
      echo inert-archive-stdout-canary
      echo inert-archive-stderr-canary >&2
      exit 93
    fi
    for flag in "$@"; do
      if [[ $flag == "--file=$PWD/rehearsal.dump" ]]; then
        if [[ -f $top/bad-archive-header ]]; then
          printf '%s\n' 'missing mock header' >"$PWD/rehearsal.dump"
        else
          printf '%s\n' 'PGDMP inert mock bytes, not a restorable archive' >"$PWD/rehearsal.dump"
        fi
      fi
    done
    [[ -s $PWD/rehearsal.dump ]]
    ;;
  pg_restore)
    if [[ -f $top/refuse-restore ]]; then
      echo inert-archive-stdout-canary
      echo inert-archive-stderr-canary >&2
      exit 94
    fi
    [[ ${!#} == "$PWD/rehearsal.dump" && -s ${!#} && $(stat -c %a -- "${!#}") == 400 ]]
    if [[ -f $top/change-archive ]]; then
      chmod 0600 -- "${!#}"
      printf '%s\n' 'changed only in the mock' >>"${!#}"
      chmod 0400 -- "${!#}"
    fi
    ;;
  pg_ctl|createdb) ;;
  *) exit 92 ;;
esac
MOCK
for utility in initdb pg_ctl postgres psql pg_dump pg_restore createdb; do
  cp -- "$tmp/tools/mock" "$tmp/tools/$utility"
  chmod 0700 "$tmp/tools/$utility"
done

cat >"$tmp/bin/cp" <<'MOCK'
#!/bin/bash
set -euo pipefail
top=$(dirname -- "${0%/*}")
if [[ -f $top/edit-during-copy && ${!#} == */reviewed-sql/infra/postgres/recovery/apply.sql ]]; then
  printf '%s\n' "${!#}" >"$top/copied"
  printf '%s\n' '-- copy-time checkout edit' >"${@: -2:1}"
fi
exec /bin/cp "$@"
MOCK
chmod 0700 "$tmp/bin/cp"

run() {
  env -i PATH="$tmp/bin:/usr/bin:/bin" HOME="$tmp" PG_BINDIR="$tmp/tools" \
    bash "$repo/scripts/test-recovery.sh" "$@"
}

reviewed=$(run --preflight-only | sed -n 's/.*SQL inventory SHA-256 \([a-f0-9]\{64\}\)\.$/\1/p')
[[ $reviewed =~ ^[a-f0-9]{64}$ && ! -e $tmp/trace ]]
run --apply-reviewed-synthetic "$reviewed" >"$tmp/result" 2>&1 || { cat "$tmp/result" >&2; exit 1; }
grep -Eq '^Synthetic archive SHA-256 matched before and after both restores: [a-f0-9]{64}\.$' "$tmp/result"
[[ $(grep -c '^pg_restore$' "$tmp/trace") == 2 ]]
grep -Fxq 'Reviewed repair verified: Cedar history recovered; Willow activity and newer Cedar access denials retained.' "$tmp/result"
[[ $(grep -c '^read apps/api/' "$tmp/trace") == 41 ]]
[[ $(grep -c '^read infra/' "$tmp/trace") == 11 ]]
[[ $(grep -c '^read infra/postgres/recovery/assert.sql$' "$tmp/trace") == 5 ]]
grep -Fxq 'read infra/postgres/recovery/apply.sql' "$tmp/trace"
grep -Fxq -- '-- later checkout edit' "$fixture/apply.sql"
[[ ! -e $(cat "$tmp/work") ]]

printf '%s\n' '-- reviewed mock fixture bytes' >"$fixture/apply.sql"
rm -- "$tmp/trace"
touch "$tmp/edit-during-copy"
status=0
run --apply-reviewed-synthetic "$reviewed" >"$tmp/result" 2>&1 || status=$?
[[ $status == 1 && ! -e $tmp/trace && ! -e $(cat "$tmp/copied") ]]
grep -Fxq 'Recovery drill: synthetic SQL changed while freezing the reviewed inventory' "$tmp/result"

rm -- "$tmp/edit-during-copy"
for condition in bad-archive-header change-archive refuse-dump refuse-restore; do
  printf '%s\n' '-- reviewed mock fixture bytes' >"$fixture/apply.sql"
  rm -f -- "$tmp/trace"
  touch "$tmp/$condition"
  status=0
  run --apply-reviewed-synthetic "$reviewed" >"$tmp/result" 2>&1 || status=$?
  if grep -q 'Synthetic archive SHA-256 matched\|Reviewed repair verified\|Recovery rehearsal completed\|inert-archive-.*-canary' "$tmp/result"; then
    echo 'Unexpected success or raw archive output in failed mock' >&2
    exit 1
  fi
  [[ $status == 1 && ! -e $(cat "$tmp/work") ]]
  case $condition in
    bad-archive-header)
      [[ $(grep -c '^pg_restore$' "$tmp/trace" || true) == 0 ]]
      grep -Fxq 'Recovery drill: expected PostgreSQL custom backup header' "$tmp/result" ;;
    change-archive)
      [[ $(grep -c '^pg_restore$' "$tmp/trace") == 1 ]]
      grep -Fxq 'Recovery drill: synthetic backup changed during restore' "$tmp/result" ;;
    refuse-dump)
      [[ $(grep -c '^pg_dump$' "$tmp/trace") == 1 ]]
      [[ $(grep -c '^pg_restore$' "$tmp/trace" || true) == 0 ]]
      grep -Fxq 'Recovery drill: synthetic backup creation failed' "$tmp/result" ;;
    refuse-restore)
      [[ $(grep -c '^pg_restore$' "$tmp/trace") == 1 ]]
      grep -Fxq 'Recovery drill: synthetic restore failed' "$tmp/result" ;;
  esac
  rm -- "$tmp/$condition"
done
echo '6 mock-only recovery snapshot cases passed: reviewed SQL; copy drift; archive header and bytes; dump/restore diagnostic redaction.'
