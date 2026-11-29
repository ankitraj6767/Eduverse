#!/usr/bin/env bash
# Inert on source. Only the exact synthetic opt-in can enter this phase.
[[ ${BASH_SOURCE[0]} != "$0" ]] || exit 64

admission_lifecycle_active_report_retention() {
  local day=$1 term=$2 state result_limit result seed_timeout
  shift 2
  local -a receipt extra_test_env=()
  [[ ${include_active_report_retention:-false} == true && ${include_active_report:-false} == true &&
     ${mode:-} == admission-lifecycle && ${active_report_fixture:-} == "$tmp/active-report-fixture" &&
     ${active_report_font_dir:-} == "$tmp/report-fonts" && "$#" == 30 ]] || {
    die 'incorrect signed active report retention opt-in.'
    return 1
  }
  ((chain_deadline - SECONDS >= 110)) || {
    die 'the original signer window cannot fit the isolated promotion phase.'
    return 1
  }
  local script="$active_report_fixture/scripts/lib/active-admission-report-retention.py"
  local spec="$active_report_fixture/apps/web/qa-admission-active-report-live/after-first-promotion.test.mjs"
  local seed_path="$active_report_fixture/infra/postgres/live-admission-active-report-retention-setup.sql"
  local audit_path="$active_report_fixture/infra/postgres/live-admission-active-report-retention-owner-audit.sql"
  if [[ ${include_active_report_attendance:-false} == true ]]; then
    seed_path="$active_report_fixture/infra/postgres/live-admission-active-attendance-retention-setup.sql"
    audit_path="$active_report_fixture/infra/postgres/live-admission-active-attendance-retention-owner-audit.sql"
    extra_test_env+=(EDUVERSE_SMOKE_ACTIVE_REPORT_RETENTION_EXPECT_ATTENDANCE=1)
  fi
  if [[ ${include_active_report_homework:-false} == true ]]; then
    [[ ${include_active_report_attendance:-false} == true ]] || return 1
    seed_path="$active_report_fixture/infra/postgres/live-admission-active-homework-retention-setup.sql"
    audit_path="$active_report_fixture/infra/postgres/live-admission-active-homework-retention-owner-audit.sql"
    extra_test_env+=(EDUVERSE_SMOKE_ACTIVE_REPORT_RETENTION_EXPECT_HOMEWORK=1)
  fi
  if [[ ${include_active_report_retained_own_pdf:-false} == true ]]; then
    [[ ${include_active_report_homework:-false} == true ]] || return 1
    spec="$active_report_fixture/apps/web/qa-admission-active-report-live/after-first-promotion-own.test.mjs"
  fi
  admission_lifecycle_seed ACTIVE_REPORT_RETENTION "$seed_path" "$@" || return 1
  result_limit=$(admission_lifecycle_budget 4) || return 1
  if ! timeout -k 1s "$result_limit" /usr/bin/python3 -I -B "$script" prepare        "$tmp" "$term" "$day" "$guardian" "$publisher" "$registrar"        >"$tmp/active-retention-prepare.log" 2>&1; then
    die 'could not bind the before-promotion owner proof.'
    return 1
  fi
  admission_lifecycle_test ACTIVE_REPORT_RETENTION 1 "$spec"     EDUVERSE_SMOKE_ACTIVE_REPORT_PROMOTION_OPT_IN=1 "EDUVERSE_SMOKE_ACTIVE_REPORT_WORKSPACE=$tmp"     "${extra_test_env[@]}" || return 1
  result_limit=$(admission_lifecycle_budget 4) || return 1
  if ! result=$(timeout -k 1s "$result_limit" /usr/bin/python3 -I -B "$script" inspect       "$tmp" "$term" "$day" "$guardian" "$publisher" "$registrar" 2>"$tmp/active-retention-selector.log"); then
    die 'could not validate the exact single promotion response selectors.'
    return 1
  fi
  mapfile -t receipt <<< "$result"
  [[ ${#receipt[@]} == 2 && ${receipt[1]} == "$registrar" ]] || return 1
  seed_timeout=$(admission_lifecycle_budget 8) || return 1
  if ! state=$(seed -v "result_promoted_at=${receipt[0]}" -v "result_registrar_subject=${receipt[1]}"        < "$audit_path"        2>"$tmp/active-retention-owner.log") || [[ $state != validated ]]; then
    die 'independent same-stack report retention audit failed.'
    return 1
  fi
  admission_lifecycle_budget 1 >/dev/null || return 1
  if [[ ${include_active_report_retained_own_pdf:-false} == true ]]; then
    printf '%s\n' 'Signed original learner report retention: 1 passed; learner PDF matched the guardian witness; owner verified unchanged sources after promotion.'
  elif [[ ${include_active_report_homework:-false} == true ]]; then
    printf '%s\n' 'Signed active-class attendance, homework and report retention: 1 passed; owner verified unchanged sources after promotion.'
  elif [[ ${include_active_report_attendance:-false} == true ]]; then
    printf '%s\n' 'Signed active-class attendance and report retention: 1 passed; owner verified their unchanged source after promotion.'
  else
    printf '%s\n' 'Signed active-class report retention: 1 passed; owner verified the same release after promotion.'
  fi
}
