#!/usr/bin/env bash
[[ $BASH_SOURCE != "$0" ]] || exit 64

run_fresh_custody() {
  [[ $mode == fresh-admission-custody && $api_port == 8080 && $kc_port == 8081 &&
     ! -e $tmp/jwt-fixtures.json && -s $tmp/lifecycle-signers.json ]] || die 'incorrect fresh custody boundary.'
  local phase output anchor salt
  local case_id document version digest byte_length verdict applicant opener custodian scanner officer extra
  local marker="$compose_root/scripts/lib/live-fresh-custody-markers.py"
  local sql="$compose_root/infra/postgres/live-admission-fresh-custody"
  local spec="$compose_root/apps/web/qa-admission-fresh-custody-live/exact-delivery.test.mjs"
  local -a args
  admission_lifecycle_seed CUSTODY_PREP "$sql-seed.sql" \
    -v "reviewer_subject=$custody_reviewer" -v "publisher_subject=$custody_scanner" \
    -v "guardian_subject=$custody_applicant" -v "student_subject=$custody_officer"
  for phase in open bind download; do
    admission_lifecycle_test "CUSTODY_$phase" 1 "$spec" \
      "EDUVERSE_SMOKE_FRESH_ADMISSION_CUSTODY_PHASE=$phase" "EDUVERSE_SMOKE_FRESH_ADMISSION_CUSTODY_WORKSPACE=$tmp"
    seed_timeout=$(admission_lifecycle_budget 12) || return 1
    case $phase in
      open)
        output=$(python3 -I "$marker" case-read "$tmp" 2>"$tmp/marker-case.log") || die 'fresh custody case marker rejected.'
        read -r case_id applicant opener extra <<<"$output"
        [[ $applicant == "$custody_applicant" && $opener == "$registrar" && -z $extra ]] || die 'fresh custody actor mismatch.'
        output=$(seed -v "case_id=$case_id" -v "applicant=$applicant" -v "opener=$opener" \
          < "$sql-case-pin.sql" 2>"$tmp/case-pin.log") || die 'fresh custody owner case pin failed.'
        [[ $output == case_submission_bound ]] || die 'fresh custody case pin incomplete.'
        python3 -I "$marker" case-arm "$tmp" 2>"$tmp/marker-case-arm.log" || die 'fresh custody case handoff failed.'
        ;;
      bind)
        output=$(python3 -I "$marker" bound-read "$tmp" 2>"$tmp/marker-bound.log") || die 'fresh custody binding marker rejected.'
        read -r case_id document version digest byte_length verdict applicant opener custodian scanner officer extra <<<"$output"
        [[ $applicant == "$custody_applicant" && $opener == "$registrar" &&
           $custodian == "$custody_reviewer" && $scanner == "$custody_scanner" &&
           $officer == "$custody_officer" && -z $extra ]] || die 'fresh custody actor binding mismatch.'
        salt=$(openssl rand -hex 32) || return 1
        args=(-v "case_id=$case_id" -v "document_id=$document" -v "object_version=$version" -v "digest=$digest"
          -v "byte_length=$byte_length" -v "verdict_event=$verdict" -v "applicant=$applicant" -v "opener=$opener"
          -v "custodian=$custodian" -v "scanner=$scanner" -v "officer=$officer" -v "salt=$salt")
        output=$(seed "${args[@]}" -v checkpoint=before_download -v expected_anchor=none \
          < "$sql-owner-audit.sql" 2>"$tmp/audit-before.log") || die 'fresh custody owner pre-read failed.'
        [[ $output =~ ^clean_binding_ready:([0-9a-f]{64})$ ]] || die 'fresh custody owner binding incomplete.'
        anchor=${BASH_REMATCH[1]}
        python3 -I "$marker" clean-arm "$tmp" "$anchor" 2>"$tmp/marker-clean-arm.log" || die 'fresh custody clean handoff failed.'
        ;;
      download)
        python3 -I "$marker" download-verify "$tmp" "$anchor" 2>"$tmp/marker-download.log" || die 'fresh custody delivery proof rejected.'
        output=$(seed "${args[@]}" -v checkpoint=after_download_request -v "expected_anchor=$anchor" \
          < "$sql-owner-audit.sql" 2>"$tmp/audit-after.log") || die 'fresh custody owner post-read failed.'
        [[ $output == authorized_request_only ]] || die 'fresh custody owner post-read incomplete.'
        ;;
    esac
  done
}
