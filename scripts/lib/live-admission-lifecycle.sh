#!/usr/bin/env bash
# Sourced by test-live.sh only; reuses its checked local stack, seed and cleanup.
[[ ${BASH_SOURCE[0]} != "$0" ]] || exit 64

admission_lifecycle_budget() {
  local cap=$1 remaining=$((chain_deadline - SECONDS))
  ((remaining > 7)) || die 'admission lifecycle signer window ended; discard the full fixture.'
  ((cap < remaining - 6)) || cap=$((remaining - 6))
  printf '%ss\n' "$cap"
}

admission_lifecycle_audit() {
  local phase=$1 function=$2 state seed_timeout
  seed_timeout=$(admission_lifecycle_budget 8) || exit 1
  if ! state=$(seed 2>"$tmp/audit-$phase.log" <<< "select public.$function();"); then
    die "admission lifecycle $phase owner audit failed."
  fi
  [[ $state == unchanged ]] || die "admission lifecycle $phase protected snapshot changed."
}

admission_lifecycle_test() {
  local phase=$1 cases=$2 spec=$3 time_limit pid phase_slot phase_status=0
  local -a active_slots
  shift 3
  time_limit=$(admission_lifecycle_budget 80) || exit 1
  (
    ulimit -f 32768
    exec timeout -k 3s "$time_limit" env -i PATH=/usr/bin:/bin LANG=C.UTF-8 \
      HOME="$tmp/lifecycle-home" TMPDIR="$tmp" "$@" \
      "$node_bin" --test --test-concurrency=1 --test-reporter=tap "$spec"
  ) >"$tmp/test-$phase.tap" 2>"$tmp/test-$phase.log" &
  pid=$!
  pids+=("$pid")
  active_slots=("${!pids[@]}")
  phase_slot=${active_slots[-1]}
  wait "$pid" || phase_status=$?
  # The exit trap only needs to signal children that are still in flight.
  # Never leave this already-reaped phase PID in its termination list.
  unset 'pids[phase_slot]'
  ((phase_status == 0)) || die "admission lifecycle $phase signed test failed."
  if ! python3 -I - "$tmp/test-$phase.tap" "$cases" 2>/dev/null <<'PY_TAP'
import re, sys
from pathlib import Path
text = Path(sys.argv[1]).read_text()
expected = {"tests": int(sys.argv[2]), "pass": int(sys.argv[2]), "fail": 0,
            "cancelled": 0, "skipped": 0, "todo": 0}
for key, value in expected.items():
    if re.findall(rf"(?m)^# {key} ([0-9]+)$", text) != [str(value)]:
        sys.exit(1)
PY_TAP
  then
    die "admission lifecycle $phase TAP counts incomplete."
  fi
}

admission_lifecycle_seed() {
  local phase=$1 file=$2 seed_timeout
  shift 2
  seed_timeout=$(admission_lifecycle_budget 12) || exit 1
  seed "$@" < "$file" >"$tmp/seed-$phase.log" 2>&1 || die "admission lifecycle $phase protected fixture failed."
}

run_admission_lifecycle() {
  [[ $mode == admission-lifecycle && $api_port == 8080 && $kc_port == 8081 ]] ||
    die 'incorrect admission lifecycle runner mode or ports.'
  [[ ! -e $tmp/jwt-fixtures.json ]] || die 'unexpected browser JWT matrix in admission lifecycle mode.'

  local chain_deadline=$((SECONDS + 245)) mint_limit actors signed_registrar reviewer publisher guardian student extra
  local learner
  local uuid='^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$'
  local legacy="$tmp/lifecycle-signers.json" sixth="$tmp/lifecycle-learner.json"
  mkdir -m 700 "$tmp/lifecycle-home"
  # No credentials are passed to Node; helpers receive only the specific
  # process environment required to mint these short-lived local actors.
  mint_limit=$(admission_lifecycle_budget 25) || exit 1
  if ! actors=$(
    export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD \
      EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
    timeout -k 3s "$mint_limit" python3 -I "$repo/scripts/lib/live-report-card-fixtures.py" "$legacy"
  ) 2>"$tmp/lifecycle-identity.log"; then
    die 'could not mint the five disposable lifecycle signers.'
  fi
  read -r signed_registrar reviewer publisher guardian student extra <<< "$actors"
  [[ $signed_registrar == "$registrar" && $reviewer =~ $uuid && $publisher =~ $uuid &&
    $guardian =~ $uuid && $student =~ $uuid && -z $extra ]] || die 'invalid admission lifecycle actor fixture.'
  [[ $reviewer == "$operator" ]] || die 'admission lifecycle reviewer does not match bootstrap.'
  if ! printf '%s\n' "$registrar" "$reviewer" "$publisher" "$guardian" "$student" |
    python3 -I -c 'import sys; sys.exit(0 if len(set(sys.stdin.read().splitlines())) == 5 else 1)'; then
    die 'admission lifecycle requires five independent starting actors.'
  fi

  admission_lifecycle_seed V101 "$repo/infra/postgres/live-admission-invoice-bridge.sql" \
    -v "reviewer_subject=$reviewer" -v "publisher_subject=$publisher" \
    -v "guardian_subject=$guardian" -v "student_subject=$student"
  admission_lifecycle_test V101 2 "$web/qa-admission-invoice-bridge-live/lineage.test.mjs" \
    "EDUVERSE_SMOKE_ADMISSION_INVOICE_BRIDGE_FIXTURE=$legacy"
  admission_lifecycle_audit V101 qa_v101_admission_invoice_bridge_audit
  printf 'Admission lifecycle V101: 2 passed; owner audit unchanged.\n'

  if [[ ${include_active_report:-false} == true ]]; then
    admission_lifecycle_active_report
    return $?
  fi

  admission_lifecycle_seed V102 "$repo/infra/postgres/live-admission-invoice-continuity.sql"
  admission_lifecycle_test V102 1 "$web/qa-admission-invoice-continuity-live/historical.test.mjs" \
    "EDUVERSE_SMOKE_ADMISSION_INVOICE_CONTINUITY_FIXTURE=$legacy"
  admission_lifecycle_audit V102 qa_v102_admission_invoice_continuity_audit
  printf 'Admission lifecycle V102: 1 passed; owner audit unchanged.\n'

  mint_limit=$(admission_lifecycle_budget 20) || exit 1
  if ! learner=$(
    export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD TMPDIR="$tmp"
    timeout -k 3s "$mint_limit" python3 -I "$repo/scripts/lib/live-admission-homework-learner.py" "$sixth"
  ) 2>"$tmp/lifecycle-learner.log"; then
    die 'could not mint the net-new verified learner.'
  fi
  [[ $learner =~ $uuid && $learner != "$registrar" && $learner != "$reviewer" &&
    $learner != "$publisher" && $learner != "$guardian" && $learner != "$student" ]] ||
    die 'admission lifecycle learner is not a distinct sixth actor.'
  admission_lifecycle_seed V103 "$repo/infra/postgres/live-admission-homework-continuity.sql" \
    -v "learner_subject=$learner"
  admission_lifecycle_test V103 1 "$web/qa-admission-homework-continuity-live/retained-source.test.mjs" \
    "EDUVERSE_SMOKE_ADMISSION_HOMEWORK_PRIOR_FIXTURE=$legacy" \
    "EDUVERSE_SMOKE_ADMISSION_HOMEWORK_LEARNER_FIXTURE=$sixth"
  admission_lifecycle_audit V103 qa_v103_admission_homework_continuity_audit
  admission_lifecycle_budget 1 >/dev/null || exit 1
  printf 'Admission lifecycle V103: 1 passed; owner audit unchanged.\n'
  if [[ ${include_report_release:-false} == true ]]; then
    admission_lifecycle_report_release || return 1
    if [[ ${include_report_pdf_v1:-false} == true ]]; then
      admission_lifecycle_report_pdf_v1 || return 1
    fi
  fi
}

admission_lifecycle_report_release() {
  admission_lifecycle_seed V104 "$repo/infra/postgres/live-admission-exam-report-continuity.sql" || return 1
  admission_lifecycle_test V104 1 "$web/qa-admission-exam-report-continuity-live/retained-source.test.mjs" \
    "EDUVERSE_SMOKE_ADMISSION_EXAM_REPORT_PRIOR_FIXTURE=$legacy" \
    "EDUVERSE_SMOKE_ADMISSION_EXAM_REPORT_LEARNER_FIXTURE=$sixth" || return 1
  admission_lifecycle_audit V104 qa_v104_admission_exam_report_continuity_audit || return 1
  admission_lifecycle_budget 1 >/dev/null || return 1
  printf 'Admission lifecycle V104: 1 passed; owner audit unchanged.\n'
}

admission_lifecycle_report_pdf_v1() {
  [[ ${include_report_pdf_v1:-false} == true && ${include_report_release:-false} == true &&
     ${mode:-} == admission-lifecycle && ${report_pdf_v1_font_dir:-} == "$tmp/report-fonts" &&
     ${report_pdf_v1_spec:-} == "$tmp/pdf-v1-fixture/apps/web/qa-admission-exam-report-continuity-live/same-learner-v1-pdf.test.mjs" ]] ||
    die 'incorrect same-stack first report PDF opt-in or private font path.'
  # Original signer chain, adapter 65s, two owner audits (8s each), safety margin.
  ((chain_deadline - SECONDS >= 88)) || die 'not enough original signer time remains for the V104 PDF proof.'
  admission_lifecycle_audit V104_PDF_PRE qa_v104_admission_exam_report_continuity_audit || return 1
  admission_lifecycle_test V104_PDF 1 "$report_pdf_v1_spec" \
    EDUVERSE_SMOKE_V104_PDF_OPT_IN=1 "EDUVERSE_SMOKE_V104_PDF_WORKSPACE=$tmp" || return 1
  admission_lifecycle_audit V104_PDF_POST qa_v104_admission_exam_report_continuity_audit || return 1
  admission_lifecycle_budget 1 >/dev/null || return 1
  printf 'Admission lifecycle V104 PDF v1: 1 passed; both owner audits unchanged.\n'
}
