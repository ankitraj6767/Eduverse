#!/usr/bin/env bash
# Exact disposable actor mint + one signed transport/campus case and owner audit.
[[ ${BASH_SOURCE[0]} != "$0" ]] || exit 64
run_transport_campus() {
  [[ $mode == custom-transport-campus && $pg_port == 15432 && $api_port == 8080 &&
     $kc_port == 8081 && ! -e $tmp/jwt-fixtures.json ]] || die 'incorrect transport campus fixture mode.'
  local chain_deadline=$((SECONDS + 135)) mint_limit actors admin reviewer publisher guardian student extra
  local uuid='^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
  local signed="$tmp/transport-campus-signers.json"
  mkdir -m 700 -- "$tmp/lifecycle-home"
  mint_limit=$(admission_lifecycle_budget 25) || return 1
  if ! actors=$(
    export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD \
      EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
    timeout -k 3s "$mint_limit" python3 -I "$transport_campus_fixture/scripts/lib/live-report-card-fixtures.py" "$signed"
  ) 2>"$tmp/transport-campus-identity.log"; then
    die 'could not mint the private verified transport campus signers.'
  fi
  read -r admin reviewer publisher guardian student extra <<< "$actors"
  [[ $admin == "$registrar" && $reviewer == "$operator" && $admin =~ $uuid && $reviewer =~ $uuid &&
     $publisher =~ $uuid && $guardian =~ $uuid && $student =~ $uuid && -z $extra ]] ||
    die 'invalid private transport campus identities.'
  if ! printf '%s\n' "$admin" "$reviewer" "$publisher" "$guardian" "$student" |
    python3 -I -c 'import sys; sys.exit(0 if len(set(sys.stdin.read().splitlines())) == 5 else 1)'; then
    die 'transport campus requires five distinct fixture signers.'
  fi
  admission_lifecycle_seed TRANSPORT_CAMPUS "$transport_campus_fixture/infra/postgres/live-custom-transport-supervisor.sql" \
    -v "reviewer_subject=$reviewer" -v "publisher_subject=$publisher" || return 1
  admission_lifecycle_test TRANSPORT_CAMPUS 1 \
    "$transport_campus_fixture/apps/web/qa-custom-transport-supervisor-live/role-and-route.test.mjs" \
    "EDUVERSE_SMOKE_CUSTOM_TRANSPORT_SUPERVISOR_FIXTURE=$signed" || return 1
  admission_lifecycle_audit TRANSPORT_CAMPUS qa_custom_transport_supervisor_audit || return 1
  admission_lifecycle_budget 1 >/dev/null || return 1
}
