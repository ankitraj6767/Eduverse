#!/usr/bin/env bash
# Disposable only; reuse bounded seed/test helpers without modifying accepted report phases.
[[ ${BASH_SOURCE[0]} != "$0" ]] || exit 64
run_family_exam_revision() {
  [[ $mode == family-exam-revision && $pg_port == 15432 && $api_port == 8080 &&
     $kc_port == 8081 && ! -e $tmp/jwt-fixtures.json ]] || die 'incorrect family exam revision fixture mode.'
  local chain_deadline=$((SECONDS + 135)) mint_limit actors admin reviewer publisher guardian student extra
  local uuid='^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
  local signed="$tmp/family-exam-revision-signers.json"
  local -a seeds
  local seed_timeout audit_result
  mkdir -m 700 -- "$tmp/lifecycle-home" || die 'could not prepare the private family exam revision home.'
  mint_limit=$(admission_lifecycle_budget 25) || return 1
  if ! actors=$(
    export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD \
      EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
    timeout -k 3s "$mint_limit" python3 -I "$family_exam_revision_fixture/scripts/lib/live-report-card-fixtures.py" "$signed"
  ) 2>"$tmp/family-exam-revision-identity.log"; then
    die 'could not mint the private family exam revision signers.'
  fi
  read -r admin reviewer publisher guardian student extra <<< "$actors"
  [[ $admin == "$registrar" && $reviewer == "$operator" && $admin =~ $uuid && $reviewer =~ $uuid &&
     $publisher =~ $uuid && $guardian =~ $uuid && $student =~ $uuid && -z $extra ]] ||
    die 'invalid private family exam revision identities.'
  if ! printf '%s\n' "$admin" "$reviewer" "$publisher" "$guardian" "$student" |
    python3 -I -c 'import sys; sys.exit(0 if len(set(sys.stdin.read().splitlines())) == 5 else 1)'; then
    die 'family exam revision requires five distinct fixture signers.'
  fi
  seeds=(-v "reviewer_subject=$reviewer" -v "publisher_subject=$publisher"
    -v "guardian_subject=$guardian" -v "student_subject=$student")
  admission_lifecycle_seed FAMILY_EXAM_REVISION "$family_exam_revision_fixture/infra/postgres/live-family-exam-revision.sql" "${seeds[@]}" || return 1
  admission_lifecycle_test FAMILY_EXAM_REVISION 1 \
    "$family_exam_revision_fixture/apps/web/qa-family-exam-revision-live/current-withdrawal.test.mjs" \
    "EDUVERSE_SMOKE_FAMILY_EXAM_REVISION_FIXTURE=$signed" || return 1
  seed_timeout=$(admission_lifecycle_budget 8) || return 1
  if ! audit_result=$(seed 2>"$tmp/family-exam-revision-owner.log" <<'SQL_FAMILY_EXAM_OWNER'
begin isolation level repeatable read read only;
select public.qa_family_exam_revision_audit();
commit;
SQL_FAMILY_EXAM_OWNER
  ); then
    die 'private family exam revision owner audit failed.'
  fi
  [[ $audit_result == verified ]] || die 'protected family exam revision differs from the exact owner evidence.'
  admission_lifecycle_budget 1 >/dev/null || return 1
}
