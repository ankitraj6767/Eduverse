#!/usr/bin/env bash
# Held stage extracted from the existing runner. Loading this file is inert.
# A separate, reviewed branch launcher must freeze all peer resources and
# provision the approved synthetic fonts/API snapshot before any local services.
[[ ${BASH_SOURCE[0]} != "$0" ]] || exit 64

admission_lifecycle_active_report() {
  [[ ${include_active_report:-false} == true && ${mode:-} == admission-lifecycle &&
     ${include_report_release:-false} == false && ${include_report_pdf_v1:-false} == false &&
     ${active_report_fixture:-} == "$tmp/active-report-fixture" &&
     ${active_report_font_dir:-} == "$tmp/report-fonts" &&
     "$legacy" == "$tmp/lifecycle-signers.json" ]] || {
    die 'incorrect before-promotion active report opt-in or workspace.'
    return 1
  }
  local phase_time school_day prior selectors state seed_timeout active_learner
  local -a selected extra_test_env=()
  local seed_path="$active_report_fixture/infra/postgres/live-admission-active-report.sql"
  local audit_path="$active_report_fixture/infra/postgres/live-admission-active-report-owner-audit.sql"
  local test_spec="$active_report_fixture/apps/web/qa-admission-active-report-live/before-first-promotion.test.mjs"
  local decoder="$active_report_fixture/scripts/lib/active-admission-report-boundary.py"
  local term='ae0b0000-0000-4000-8001-000000000001'
  # 12s setup, 8s baseline, 80s signed step, 8s audit and a fixed cleanup margin.
  local minimum_active_window=122
  if [[ ${include_active_report_attendance:-false} == true ]]; then minimum_active_window=135; fi
  if [[ ${include_active_report_homework:-false} == true ]]; then minimum_active_window=169; fi
  ((chain_deadline - SECONDS >= minimum_active_window)) || {
    die 'original signed time window is insufficient for the active report phase.'
    return 1
  }
  school_day=$(env -i PATH=/usr/bin:/bin LANG=C TZ=Asia/Kolkata /usr/bin/date +%F) || return 1
  [[ $school_day =~ ^20[0-9]{2}-[0-9]{2}-[0-9]{2}$ ]] || return 1
  admission_lifecycle_seed ACTIVE_REPORT "$seed_path" -v "active_report_local_day=$school_day" || return 1
  if [[ ${include_active_report_attendance:-false} == true ]]; then
    admission_lifecycle_seed ACTIVE_REPORT_ATTENDANCE "$active_report_fixture/infra/postgres/live-admission-active-attendance-setup.sql"       -v "active_report_local_day=$school_day" || return 1
    audit_path="$active_report_fixture/infra/postgres/live-admission-active-attendance-owner-audit.sql"
    extra_test_env+=(EDUVERSE_SMOKE_ACTIVE_REPORT_ATTENDANCE_OPT_IN=1)
  fi
  if [[ ${include_active_report_homework:-false} == true ]]; then
    [[ ${include_active_report_attendance:-false} == true && ${include_active_report_retention:-false} == true &&
       $sixth == "$tmp/lifecycle-learner.json" && ! -e $sixth && ! -L $sixth ]] || return 1
    phase_time=$(admission_lifecycle_budget 20) || return 1
    if ! active_learner=$(
      export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD TMPDIR="$tmp"
      timeout -k 3s "$phase_time" /usr/bin/python3 -I -B "$active_report_fixture/scripts/lib/live-admission-homework-learner.py" "$sixth"
    ) 2>"$tmp/active-homework-identity.log"; then
      die 'could not create the isolated verified active homework learner.'
      return 1
    fi
    [[ $active_learner =~ $uuid && $active_learner != "$registrar" && $active_learner != "$reviewer" &&
       $active_learner != "$publisher" && $active_learner != "$guardian" && $active_learner != "$student" ]] || return 1
    admission_lifecycle_seed ACTIVE_REPORT_HOMEWORK "$active_report_fixture/infra/postgres/live-admission-active-homework-setup.sql" \
      -v "active_report_local_day=$school_day" -v "learner_subject=$active_learner" || return 1
    audit_path="$active_report_fixture/infra/postgres/live-admission-active-homework-owner-audit.sql"
    extra_test_env+=(EDUVERSE_SMOKE_ACTIVE_REPORT_HOMEWORK_OPT_IN=1)
  fi
  seed_timeout=$(admission_lifecycle_budget 8) || return 1
  local statement="select case when count(*)=13 then encode(sha256(convert_to(jsonb_agg(to_jsonb(a) order by id)::text,'UTF8')),'hex') else 'unverified' end from public.audit_event a;"
  if ! prior=$(seed 2>"$tmp/active-report-baseline.log" <<< "$statement") ||
     [[ ! $prior =~ ^[a-f0-9]{64}$ ]]; then
    die 'could not retain the exact pre-report owner audit marker.'
    return 1
  fi
  admission_lifecycle_test ACTIVE_REPORT 1 "$test_spec"     EDUVERSE_SMOKE_ACTIVE_REPORT_OPT_IN=1 "EDUVERSE_SMOKE_ACTIVE_REPORT_WORKSPACE=$tmp"     "EDUVERSE_SMOKE_ACTIVE_REPORT_LOCAL_DAY=$school_day" "${extra_test_env[@]}" || return 1
  phase_time=$(admission_lifecycle_budget 4) || return 1
  # Stdout holds canonical synthetic selectors, not a verdict. Never log it.
  if ! selectors=$(timeout -k 1s "$phase_time" /usr/bin/python3 -I -B "$decoder"        "$tmp" "$term" "$school_day" "$guardian" "$publisher" 2>"$tmp/active-report-selector.log"); then
    die 'active report selectors unavailable.'
    return 1
  fi
  mapfile -t selected <<< "$selectors"
  [[ ${#selected[@]} == 14 ]] || return 1
  seed_timeout=$(admission_lifecycle_budget 8) || return 1
  local -a owner_args=(-v "school=${selected[0]}" -v "case_id=${selected[1]}" -v "learner=${selected[2]}"
       -v "source_year=${selected[3]}" -v "source_class=${selected[4]}" -v "source_term=${selected[5]}"
       -v "card=${selected[6]}" -v "report_version=${selected[7]}" -v "exam=${selected[8]}"
       -v "mark_version=${selected[9]}" -v "guardian_subject=${selected[10]}" -v "publisher_subject=${selected[11]}"
       -v "school_today=${selected[12]}" -v "time_zone=${selected[13]}" -v "prior_audit_digest=$prior")
  if ! state=$(seed "${owner_args[@]}" < "$audit_path" 2>"$tmp/active-report-owner.log") || [[ $state != validated ]]; then
    die 'independent active report owner audit failed.'
    return 1
  fi
  admission_lifecycle_budget 1 >/dev/null || return 1
  if [[ ${include_active_report_homework:-false} == true ]]; then
    printf '%s\n' 'Signed active-class attendance, homework and report: 1 passed; owner verified the original class before promotion.'
  elif [[ ${include_active_report_attendance:-false} == true ]]; then
    printf '%s\n' 'Signed active-class attendance and report: 1 passed; owner verified corrected attendance and exact release before promotion.'
  else
    printf '%s\n' 'Signed active-class report: 1 passed; owner verified exact first release before promotion.'
  fi
  if [[ ${include_active_report_retention:-false} == true ]]; then
    admission_lifecycle_active_report_retention "$school_day" "$term" "${owner_args[@]}" || return 1
  fi
}
