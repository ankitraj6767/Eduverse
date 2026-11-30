#!/usr/bin/env bash
# Disposable terminal continuation. Sources no credentials or external files.
[[ ${BASH_SOURCE[0]} != "$0" ]] || exit 64
replacement_checkout_guard() {
  local head paths parent=dc1b3aa8f72f9ae92a3db95bf0d6577d4e9949ef
  [[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted &&
     ${GITHUB_REPOSITORY:-} == ankitraj6767/Eduverse && ${GITHUB_EVENT_NAME:-} == push &&
     ${GITHUB_REF:-} == refs/heads/main && ${GITHUB_RUN_ATTEMPT:-} == 1 &&
     ${GITHUB_WORKFLOW_REF:-} == ankitraj6767/Eduverse/.github/workflows/signed-active-report-replacement.yml@refs/heads/main &&
     ${GITHUB_SHA:-} =~ ^[0-9a-f]{40}$ && ${GITHUB_WORKFLOW_SHA:-} == "$GITHUB_SHA" ]] || return 1
  head=$(/usr/bin/git rev-parse --verify 'HEAD^{commit}') || return 1
  [[ $head == "$GITHUB_SHA" && $(/usr/bin/git rev-list --parents -n 1 "$head") == "$head $parent" &&
     $(/usr/bin/git rev-parse --verify "$head:apps/api") == 1cb2ba60135db6d0b99e729c1c755277ee29be6b &&
     -z $(/usr/bin/git status --porcelain=v1 --untracked-files=all) ]] || return 1
  paths=$(LC_ALL=C /usr/bin/git diff-tree --no-renames --no-commit-id --name-status -r "$head") || return 1
  [[ $paths == $'A\t.github/workflows/signed-active-report-replacement.yml\nA\tapps/web/qa-admission-report-replacement-live/exact-replacement.test.mjs\nA\tinfra/postgres/live-admission-report-replacement-owner.sql\nA\tscripts/lib/live-admission-report-replacement.sh\nA\tscripts/lib/live-admission-report-replacement.sha256\nA\tscripts/lib/report-replacement-markers.py\nM\tscripts/lib/run-hosted-admission-pdf.sh\nM\tscripts/test-live.sh' ]] || return 1
  /usr/bin/python3 -I - "$parent" "$head" "${GITHUB_EVENT_PATH:-}" <<'PY'
import json, sys
from pathlib import Path
try:
    before, after, name = sys.argv[1:]
    event = json.loads(Path(name).read_bytes())
    assert (event['before'], event['after'], event['ref']) == (before, after, 'refs/heads/main')
    assert all(event[key] is False for key in ('created','deleted','forced'))
except (OSError, ValueError, KeyError, TypeError, AssertionError, RecursionError):
    sys.exit(1)
PY
}
admission_lifecycle_report_replacement() {
  [[ ${include_active_report_replacement:-false} == true && $mode == admission-lifecycle &&
     $include_active_report == true && $include_active_report_retention == false &&
     $include_active_report_attendance == false && $include_active_report_homework == false &&
     $include_active_report_retained_own_pdf == false && $active_report_fixture == "$tmp/active-report-fixture" &&
     $active_report_font_dir == "$tmp/report-fonts" && $api_port == 8080 && $kc_port == 8081 ]] || return 1
  local chain_deadline=$1 phase_time seed_timeout selectors witness template anchor h log="$tmp/replacement-owner.log"
  local -a selected args
  local marker="$active_report_fixture/scripts/lib/report-replacement-markers.py"
  local owner_sql="$active_report_fixture/infra/postgres/live-admission-report-replacement-owner.sql"
  local test_spec="$active_report_fixture/apps/web/qa-admission-report-replacement-live/exact-replacement.test.mjs"
  # Original shared deadline is not renewed. Require room for owner fences, one
  # bounded Node test, and margin; existing budget helper still enforces each cap.
  (( chain_deadline - SECONDS >= 116 )) || die 'original signed replacement continuation window insufficient; discard the full fixture.'
  phase_time=$(admission_lifecycle_budget 4) || return 1
  selectors=$(timeout -k 1s "$phase_time" /usr/bin/python3 -I -B "$marker" before "$tmp" 2>"$tmp/replacement-marker.log") || return 1
  mapfile -t selected <<< "$selectors"
  [[ ${#selected[@]} == 12 && ${selected[11]} =~ ^[a-f0-9]{64}$ ]] || return 1
  args=(-v "school=${selected[0]}" -v "case_id=${selected[1]}" -v "learner=${selected[2]}"
        -v "source_year=${selected[3]}" -v "source_class=${selected[4]}" -v "source_term=${selected[5]}"
        -v "card=${selected[6]}" -v "exam=${selected[7]}" -v "guardian_subject=${selected[8]}"
        -v "publisher_subject=${selected[9]}" -v "school_today=${selected[10]}")
  h=${selected[11]}
  seed_timeout=$(admission_lifecycle_budget 8) || return 1
  witness=$(seed "${args[@]}" -v phase=before -v expected_anchor=none \
    -v replacement_template=00000000-0000-0000-0000-000000000000 < "$owner_sql" 2>"$log") || return 1
  [[ $witness =~ ^anchored:([a-f0-9]{64})$ ]] || die 'exact prior report owner fence unavailable.'
  anchor=${BASH_REMATCH[1]}
  phase_time=$(admission_lifecycle_budget 4) || return 1
  printf '%s\n%s\n' "$h" "$anchor" |
    timeout -k 1s "$phase_time" /usr/bin/python3 -I -B "$marker" arm "$tmp" 2>>"$tmp/replacement-marker.log" || return 1
  admission_lifecycle_test REPORT_REPLACEMENT 1 "$test_spec" \
    EDUVERSE_SMOKE_REPORT_REPLACEMENT_OPT_IN=1 "EDUVERSE_SMOKE_ACTIVE_REPORT_WORKSPACE=$tmp" || return 1
  phase_time=$(admission_lifecycle_budget 4) || return 1
  template=$(printf '%s\n%s\n' "$h" "$anchor" |
    timeout -k 1s "$phase_time" /usr/bin/python3 -I -B "$marker" after "$tmp" 2>>"$tmp/replacement-marker.log") || return 1
  [[ $template =~ ^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$ ]] || return 1
  seed_timeout=$(admission_lifecycle_budget 8) || return 1
  witness=$(seed "${args[@]}" -v phase=after -v "expected_anchor=$anchor" \
    -v "replacement_template=$template" < "$owner_sql" 2>>"$log") || return 1
  [[ $witness == verified ]] || die 'independent synthetic report replacement owner audit failed.'
  admission_lifecycle_budget 1 >/dev/null || return 1
}
