#!/usr/bin/env bash
# Disposable only; reuse bounded seed/test helpers without modifying accepted report phases.
[[ ${BASH_SOURCE[0]} != "$0" ]] || exit 64
run_transport_lifecycle() {
  [[ $mode == standard-transport-lifecycle && $pg_port == 15432 && $api_port == 8080 &&
     $kc_port == 8081 && ! -e $tmp/jwt-fixtures.json ]] || die 'incorrect transport lifecycle fixture mode.'
  local chain_deadline=$((SECONDS + 135)) mint_limit actors admin reviewer publisher guardian student extra
  local uuid='^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
  local signed="$tmp/transport-lifecycle-signers.json"
  local -a seeds
  local seed_timeout audit_result
  mkdir -m 700 -- "$tmp/lifecycle-home" || die 'could not prepare the private transport lifecycle home.'
  mint_limit=$(admission_lifecycle_budget 25) || return 1
  if ! actors=$(
    export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD \
      EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
    timeout -k 3s "$mint_limit" python3 -I "$transport_lifecycle_fixture/scripts/lib/live-report-card-fixtures.py" "$signed"
  ) 2>"$tmp/transport-lifecycle-identity.log"; then
    die 'could not mint the private transport lifecycle signers.'
  fi
  read -r admin reviewer publisher guardian student extra <<< "$actors"
  [[ $admin == "$registrar" && $reviewer == "$operator" && $admin =~ $uuid && $reviewer =~ $uuid &&
     $publisher =~ $uuid && $guardian =~ $uuid && $student =~ $uuid && -z $extra ]] ||
    die 'invalid private transport lifecycle identities.'
  if ! printf '%s\n' "$admin" "$reviewer" "$publisher" "$guardian" "$student" |
    python3 -I -c 'import sys; sys.exit(0 if len(set(sys.stdin.read().splitlines())) == 5 else 1)'; then
    die 'transport lifecycle requires five distinct fixture signers.'
  fi
  seeds=(-v "reviewer_subject=$reviewer" -v "publisher_subject=$publisher"
    -v "guardian_subject=$guardian" -v "student_subject=$student")
  admission_lifecycle_seed TRANSPORT_LIFECYCLE "$transport_lifecycle_fixture/infra/postgres/live-transport.sql" "${seeds[@]}" || return 1
  admission_lifecycle_test TRANSPORT_LIFECYCLE 1 \
    "$transport_lifecycle_fixture/apps/web/qa-transport-live/transport-lifecycle.test.mjs" \
    "EDUVERSE_SMOKE_TRANSPORT_FIXTURE=$signed" || return 1
  seed_timeout=$(admission_lifecycle_budget 8) || return 1
  if ! audit_result=$(seed "${seeds[@]}" \
    < "$transport_lifecycle_fixture/infra/postgres/live-transport-owner-audit.sql" \
    2>"$tmp/transport-lifecycle-owner.log"); then
    die 'private transport lifecycle owner audit failed.'
  fi
  [[ $audit_result == verified ]] || die 'protected transport lifecycle differs from the exact owner evidence.'
  admission_lifecycle_budget 1 >/dev/null || return 1
}
