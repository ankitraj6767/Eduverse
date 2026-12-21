#!/usr/bin/env bash
# Disposable local acceptance only. Never source a developer or deployment .env file.
set +x
set -euo pipefail
umask 077

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
repo=$PWD
web=$repo/apps/web
die() { printf 'Live acceptance: %s\n' "$*" >&2; exit 1; }
usage() { printf '%s\n' 'Usage: bash scripts/test-live.sh [--preflight-only] [--library | --verified-applicant-status | --family-exam-revision | --custom-transport-campus | --standard-transport-lifecycle | --fresh-admission-custody | --admission-lifecycle [--include-report-release [--include-report-pdf-v1] | --include-active-report [--include-active-report-retention | --include-active-report-replacement]]]' \
  '  No option: run the four default live acceptance scenarios.' \
  '  --preflight-only: check prerequisites without probing test ports or starting services.' \
  '  --library: run the standalone synthetic checkout, history, and return gate.' \
  '  --verified-applicant-status: run only the synthetic Flutter signed-wire applicant status gate.' \
  '  --family-exam-revision: exact private hosted family exam revision gate.' \
  '  --custom-transport-campus: exact private hosted transport/campus gate.' \
  '  --standard-transport-lifecycle: exact private hosted transport lifecycle gate.' \
  '  --fresh-admission-custody: exact private hosted admission attachment delivery gate.' \
  '  --admission-lifecycle: run the ordered synthetic V101–V103 signed lifecycle.' \
  '  --include-report-release: opt in to same-stack V104 after successful V103.' \
  '  --include-active-report-homework: add an exact same-learner homework before original report and retention.' \
  '  --include-active-report-retained-own-pdf: verify the same learner private PDF in its distinct main CI variant.' \
  '  --include-active-report-attendance: include one independently approved attendance correction in the exact main retention job.' \
  '  --include-active-report-replacement: separately hosted terminal signed original through replacement report.' \
  '  --include-active-report-retention: test one later promotion and the same historical report in the exact main CI job.' \
  '  --include-active-report: isolated signed report release before any promotion (exact CI branch only).' \
  '  --include-report-pdf-v1: opt in to read-only first report PDF after audited same-stack V104.' \
  '  For the PDF opt-in, provide the reviewed absolute font source in EDUVERSE_QA_PDF_FONT_SOURCE.'; }
mode=canonical
preflight_only=false
include_report_release=false
include_report_pdf_v1=false
include_active_report=false
include_active_report_retention=false
include_active_report_replacement=false
include_active_report_attendance=false
include_active_report_homework=false
include_active_report_retained_own_pdf=false
if (($# == 1)) && [[ $1 == -h || $1 == --help ]]; then usage; exit 0; fi
for option in "$@"; do
  case $option in
    --preflight-only)
      [[ $preflight_only == false ]] || die 'pass --preflight-only at most once.'
      preflight_only=true
      ;;
    --include-active-report-retained-own-pdf)
      [[ $include_active_report_retained_own_pdf == false ]] || die 'pass --include-active-report-retained-own-pdf at most once.'
      include_active_report_retained_own_pdf=true ;;
    --include-active-report-homework)
      [[ $include_active_report_homework == false ]] || die 'pass --include-active-report-homework at most once.'
      include_active_report_homework=true
      ;;
    --include-active-report-attendance)
      [[ $include_active_report_attendance == false ]] || die 'pass --include-active-report-attendance at most once.'
      include_active_report_attendance=true
      ;;
    --include-active-report-replacement)
      [[ $include_active_report_replacement == false ]] || die 'pass --include-active-report-replacement at most once.'
      include_active_report_replacement=true ;;
    --include-active-report-retention)
      [[ $include_active_report_retention == false ]] || die 'pass --include-active-report-retention at most once.'
      include_active_report_retention=true
      ;;
    --include-active-report)
      [[ $include_active_report == false ]] || die 'pass --include-active-report at most once.'
      include_active_report=true
      ;;
    --include-report-pdf-v1)
      [[ $include_report_pdf_v1 == false ]] || die 'pass --include-report-pdf-v1 at most once.'
      include_report_pdf_v1=true
      ;;
    --include-report-release)
      [[ $include_report_release == false ]] || die 'pass --include-report-release at most once.'
      include_report_release=true
      ;;
    --library|--verified-applicant-status|--admission-lifecycle|--family-exam-revision|--custom-transport-campus|--standard-transport-lifecycle|--fresh-admission-custody)
      [[ $mode == canonical ]] || die 'select at most one acceptance mode.'
      mode=${option#--}
      ;;
    *) usage >&2; die 'unsupported option.' ;;
  esac
done
if [[ $include_report_release == true && $mode != admission-lifecycle ]]; then
  die '--include-report-release requires --admission-lifecycle.'
fi

if [[ $include_active_report_retained_own_pdf == true && ( $include_active_report_homework != true ||
      $include_active_report_attendance != true || $include_active_report_retention != true || $include_active_report != true ) ]]; then
  die 'own report PDF retention requires the exact signed homework report profile.'
fi
if [[ $include_active_report_homework == true && $include_active_report_attendance != true ]]; then
  die 'active report homework requires the signed attendance and retention sequence.'
fi
if [[ $include_active_report_attendance == true && $include_active_report_retention != true ]]; then
  die 'active report attendance requires signed report retention.'
fi
if [[ $include_active_report_retention == true && $include_active_report != true ]]; then
  die 'active report retention requires active report acceptance.'
fi
if [[ $include_active_report_replacement == true ]]; then
  [[ $mode == admission-lifecycle && $include_active_report == true &&
     $include_active_report_retention == false && $include_active_report_attendance == false &&
     $include_active_report_homework == false && $include_active_report_retained_own_pdf == false &&
     $include_report_release == false && $include_report_pdf_v1 == false ]] ||
    die 'report replacement requires only the reports-only active release terminal profile.'
  replacement_manifest=scripts/lib/live-admission-report-replacement.sha256
  replacement_manifest_pin=b6d6be75a907d9a27a28357722e3a7f4b5b3f97f6d882ab97d9931fa7978aed8
  replacement_files=(scripts/lib/live-admission-report-replacement.sh scripts/lib/report-replacement-markers.py
    apps/web/qa-admission-report-replacement-live/exact-replacement.test.mjs
    infra/postgres/live-admission-report-replacement-owner.sql)
  check_replacement_manifest() {
    local file
    for file in "${replacement_files[@]}" "$replacement_manifest"; do
      [[ -f $file && ! -L $file ]] || return 1
    done
    printf '%s  %s\n' "$replacement_manifest_pin" "$replacement_manifest" | sha256sum --check --status - &&
      sha256sum --check --status "$replacement_manifest"
  }
  check_replacement_manifest >/dev/null 2>&1 || die 'exact reviewed report replacement sources changed.'
  source scripts/lib/live-admission-report-replacement.sh
  replacement_checkout_guard >/dev/null 2>&1 || die 'report replacement requires its exact isolated hosted main push.'
fi
if [[ $include_active_report == true ]]; then
  [[ $mode == admission-lifecycle && $include_report_release == false && $include_report_pdf_v1 == false &&
     ${GITHUB_ACTIONS:-} == true && ${GITHUB_EVENT_NAME:-} == push &&
     ${GITHUB_REPOSITORY:-} == ankitraj6767/Eduverse ]] ||
    die 'active report acceptance requires its exclusive exact disposable CI branch and mode.'
  if [[ $include_active_report_retention == true ]]; then
    [[ ${GITHUB_REF:-} == refs/heads/main && ${RUNNER_ENVIRONMENT:-} == github-hosted &&
       ${GITHUB_WORKFLOW_REF:-} == ankitraj6767/Eduverse/.github/workflows/active-report-retention.yml@refs/heads/main ]] ||
      die 'report retention requires its exclusive exact main CI workflow.'
  elif [[ $include_active_report_replacement == true ]]; then
    : # Exact exclusive replacement workflow independently checked above.
  else
    [[ ${GITHUB_REF:-} == refs/heads/acceptance/active-class-first-report ]] ||
      die 'first report acceptance requires its exclusive exact CI branch.'
  fi
fi
with_report_pdf=false
if [[ $include_report_pdf_v1 == true || $include_active_report == true ]]; then with_report_pdf=true; fi
active_report_fixture=
active_report_font_dir=

# The held PDF extension has no equivalent environment-flag opt-in. No ambient
# font configuration may reach the normal runner or the test JVM.
report_pdf_v1_font_dir=
report_pdf_v1_spec=
# Only main's explicitly hosted signed gates use this reviewed descendant.
# The historical branch and V104 PDF proofs retain their original tree.
main_signed_api_tree=1cb2ba60135db6d0b99e729c1c755277ee29be6b
if [[ $with_report_pdf == true ]]; then
  [[ $mode == admission-lifecycle && ( $include_active_report == true || $include_report_release == true ) ]] ||
    die '--include-report-pdf-v1 requires --admission-lifecycle --include-report-release.'
  pdf_v1_api_tree=76ee5861351c03f06e9584cfb25a9315ea557cab
  if [[ $include_active_report_retention == true || $include_active_report_replacement == true ]]; then
    pdf_v1_api_tree=$main_signed_api_tree
  fi
  pdf_v1_font_source=${EDUVERSE_QA_PDF_FONT_SOURCE:-}
  [[ -n $pdf_v1_font_source ]] || die 'provide the reviewed absolute synthetic PDF font source.'
  pdf_v1_clean=(env -i PATH=/usr/bin:/bin LANG=C.UTF-8)
  pdf_v1_git=("${pdf_v1_clean[@]}" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_OPTIONAL_LOCKS=0 /usr/bin/git)
  pdf_v1_manifest=scripts/lib/live-admission-v104-pdf-v1.sha256
  pdf_v1_manifest_pin=5f559876e70b60d314edb0e7c9128ff35741b06a9fe5bd7e0be2efd88fcf8b91
  pdf_v1_helper=scripts/lib/synthetic-report-fonts.py
  pdf_v1_spec=apps/web/qa-admission-exam-report-continuity-live/same-learner-v1-pdf.test.mjs
  pdf_v1_resources=("$pdf_v1_spec" "$pdf_v1_helper" "$pdf_v1_manifest")
  if [[ $include_active_report == true ]]; then
    pdf_v1_manifest=scripts/lib/live-admission-active-report.sha256
    pdf_v1_manifest_pin=6a2747e4933dafbe79ff78849157b9f996fcddf374413f4983096dbcff7fc570
    pdf_v1_spec=apps/web/qa-admission-active-report-live/before-first-promotion.test.mjs
    pdf_v1_resources=(
      scripts/lib/synthetic-report-fonts.py
      scripts/lib/live-admission-active-report.sh
      scripts/lib/active-admission-report-boundary.py
      infra/postgres/live-admission-active-report.sql
      infra/postgres/live-admission-active-report-owner-audit.sql
      apps/web/qa-admission-active-report-live/before-first-promotion.test.mjs
      scripts/lib/active-admission-report-retention.py
      scripts/lib/live-admission-active-report-retention.sh
      infra/postgres/live-admission-active-report-retention-setup.sql
      infra/postgres/live-admission-active-report-retention-owner-audit.sql
      apps/web/qa-admission-active-report-live/after-first-promotion.test.mjs
      infra/postgres/live-admission-active-attendance-setup.sql
      infra/postgres/live-admission-active-attendance-owner-audit.sql
      infra/postgres/live-admission-active-attendance-retention-setup.sql
      infra/postgres/live-admission-active-attendance-retention-owner-audit.sql
      scripts/lib/live-admission-active-report.sha256
    )
    if [[ $include_active_report_homework == true ]]; then
      active_homework_manifest=scripts/lib/live-admission-active-homework.sha256
      active_homework_manifest_pin=2e89efacae7204d39ceff844a1d394e321c75d75d186fa0f9ecb5364fbdaa053
      pdf_v1_resources+=(
        infra/postgres/live-admission-active-homework-setup.sql
        infra/postgres/live-admission-active-homework-owner-audit.sql
        infra/postgres/live-admission-active-homework-retention-setup.sql
        infra/postgres/live-admission-active-homework-retention-owner-audit.sql
        scripts/lib/live-admission-homework-learner.py
        "$active_homework_manifest"
      )
    fi
    if [[ $include_active_report_retained_own_pdf == true ]]; then
      active_own_pdf_manifest=scripts/lib/live-admission-active-report-own.sha256
      active_own_pdf_manifest_pin=cc500d9734144260ff9dc9017cb792d8d786d8c35d578662e2b7e39b387c1f03
      pdf_v1_resources+=(apps/web/qa-admission-active-report-live/after-first-promotion-own.test.mjs "$active_own_pdf_manifest")
    fi
  fi
  if [[ $include_active_report_replacement == true ]]; then
    pdf_v1_resources+=("${replacement_files[@]}" "$replacement_manifest")
  fi
  check_pdf_v1_manifest() {
    printf '%s  %s\n' "$pdf_v1_manifest_pin" "$pdf_v1_manifest" |
      "${pdf_v1_clean[@]}" sha256sum --check --status - ||
      return 1
    "${pdf_v1_clean[@]}" sha256sum --check --status "$pdf_v1_manifest" || return 1
    if [[ $include_active_report_homework == true ]]; then
      printf '%s  %s\n' "$active_homework_manifest_pin" "$active_homework_manifest" |
        "${pdf_v1_clean[@]}" sha256sum --check --status - || return 1
      "${pdf_v1_clean[@]}" sha256sum --check --status "$active_homework_manifest" || return 1
    fi
    if [[ $include_active_report_retained_own_pdf == true ]]; then
      printf '%s  %s\n' "$active_own_pdf_manifest_pin" "$active_own_pdf_manifest" |
        "${pdf_v1_clean[@]}" sha256sum --check --status - || return 1
      "${pdf_v1_clean[@]}" sha256sum --check --status "$active_own_pdf_manifest" || return 1
    fi
  }
  if ! check_pdf_v1_manifest >/dev/null 2>&1; then
    die 'exact reviewed PDF fixtures or font helper changed.'
  fi
  for executable in /usr/bin/python3 /usr/bin/pdftotext /usr/bin/pdftoppm /usr/bin/git /usr/bin/tar; do
    [[ -f $executable && -x $executable ]] || die 'the V104 PDF gate needs the trusted absolute local tools.'
  done
  pdf_v1_head=$("${pdf_v1_git[@]}" rev-parse --verify 'HEAD^{commit}' 2>/dev/null) ||
    die 'could not read the reviewed V104 PDF checkout.'
  if [[ $include_active_report_retained_own_pdf == true &&
        ( $pdf_v1_head != "${GITHUB_SHA:-}" || $pdf_v1_head != "${GITHUB_WORKFLOW_SHA:-}" ) ]]; then
    die 'own report PDF retention requires the exact hosted checkout and workflow commit.'
  fi
  if ! "${pdf_v1_git[@]}" rev-parse --verify "$pdf_v1_head:apps/api" 2>/dev/null | grep -Fxq "$pdf_v1_api_tree"; then
    die 'the held V104 PDF gate needs its exact reviewed API Git tree.'
  fi
  if ! "${pdf_v1_clean[@]}" timeout -k 2s 6s /usr/bin/pdftotext -v >/dev/null 2>&1 ||
     ! "${pdf_v1_clean[@]}" timeout -k 2s 6s /usr/bin/pdftoppm -v >/dev/null 2>&1; then
    die 'could not check the installed local PDF tools.'
  fi
  if ! "${pdf_v1_clean[@]}" timeout -k 2s 8s /usr/bin/python3 -I "$pdf_v1_helper" \
      "$pdf_v1_font_source" >/dev/null 2>&1; then
    die 'could not verify the four pinned synthetic PDF fonts.'
  fi
fi

family_exam_revision_files=(
  compose.yaml infra/keycloak/eduverse-realm.json infra/postgres/01-role.sh infra/postgres/demo-school.sql
  scripts/lib/live-keycloak-fixtures.py scripts/lib/live-report-card-fixtures.py
  scripts/lib/live-admission-lifecycle.sh scripts/lib/live-family-exam-revision.sh
  infra/postgres/live-family-exam-revision.sql
  apps/web/qa-family-exam-revision-live/current-withdrawal.test.mjs
)
# Repin only this constant after independent proof of a disjoint Web-only descendant.
family_exam_revision_expected_parent=f7be70babf4b328f14cfdce87ed77a785de1304f
family_exam_revision_manifest=scripts/lib/live-family-exam-revision.sha256
family_exam_revision_manifest_pin=a4ef8e0400de0c5b452a3ecb522e26c077e3006a694fe56982cadd6c50eb2f07
check_family_exam_revision_files() {
  printf '%s  %s\n' "$family_exam_revision_manifest_pin" "$family_exam_revision_manifest" | sha256sum --check --status &&
    sha256sum --check --status "$family_exam_revision_manifest"
}
if [[ $mode == family-exam-revision ]]; then
  [[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_EVENT_NAME:-} == push &&
     ${GITHUB_REPOSITORY:-} == ankitraj6767/Eduverse && ${RUNNER_ENVIRONMENT:-} == github-hosted &&
     ${GITHUB_REF:-} == refs/heads/acceptance/family-exam-revision &&
     ${GITHUB_WORKFLOW_REF:-} == ankitraj6767/Eduverse/.github/workflows/family-exam-revision-signed.yml@refs/heads/acceptance/family-exam-revision ]] ||
    die 'family exam revision requires its exact disposable hosted branch and workflow.'
  ((EUID != 0)) || die 'family exam revision requires a non-root runner.'
  family_exam_revision_head=$(/usr/bin/git rev-parse --verify HEAD) || die 'expected a reviewed checkout.'
  [[ $family_exam_revision_head == "${GITHUB_SHA:-}" &&
     $(/usr/bin/git cat-file commit "$family_exam_revision_head" | sed -n -e '/^$/q' -e 's/^parent //p') == "$family_exam_revision_expected_parent" &&
     $(/usr/bin/git rev-parse "$family_exam_revision_head:apps/api") == 76ee5861351c03f06e9584cfb25a9315ea557cab ]] ||
    die 'family exam revision checkout, parent or API source tree is not the exact reviewed base.'
  /usr/bin/git diff --quiet "$family_exam_revision_head" -- scripts/test-live.sh ||
    die 'family exam revision launcher changed after checkout.'
  check_family_exam_revision_files >/dev/null 2>&1 || die 'exact family exam revision fixture changed.'
fi

# These signed transport modes preserve the exact branch-tested Keycloak fixtures
# under separate names so that existing admission and exam checksum pins stay valid.
transport_signed=false
case $mode in
  custom-transport-campus)
    transport_signed=true
    transport_manifest=scripts/lib/live-transport-campus.sha256
    transport_manifest_pin=2bac2dcc79bb45a9f9d8650d18826edf5dcd8823f56624cf7c0922c881a0bb6f
    transport_keycloak=scripts/lib/live-keycloak-transport-campus.py
    transport_helper=scripts/lib/live-transport-campus.sh
    transport_workflow=.github/workflows/transport-campus-signed.yml
    transport_run=run_transport_campus
    transport_result='Signed transport campus: 1 passed; owner audit unchanged; scoped teardown command succeeded.'
    ;;
  standard-transport-lifecycle)
    transport_signed=true
    transport_manifest=scripts/lib/live-transport-lifecycle.sha256
    transport_manifest_pin=84980f2d979e3ab0383fae5da27eb75e011bd23cd6c2d5e414c6dcb27146e05b
    transport_keycloak=scripts/lib/live-keycloak-transport-lifecycle.py
    transport_helper=scripts/lib/live-transport-lifecycle.sh
    transport_workflow=.github/workflows/transport-lifecycle-signed.yml
    transport_run=run_transport_lifecycle
    transport_result='Signed transport lifecycle: 1 passed; owner audit verified; scoped teardown command succeeded.'
    ;;
  fresh-admission-custody)
    transport_signed=true
    transport_manifest=scripts/lib/live-fresh-custody.sha256
    transport_manifest_pin=1ba0b798ce87651c5c0c9cc70355a58b66e57c5072164142803ca5b6d614d67a
    transport_keycloak=scripts/lib/live-keycloak-transport-campus.py
    transport_helper=scripts/lib/live-fresh-custody.sh
    transport_workflow=.github/workflows/fresh-admission-custody-signed.yml
    transport_run=run_fresh_custody
    transport_result='Signed admission custody: three phases passed; exact synthetic response bytes and owner request audit verified; scoped teardown command succeeded.'
    ;;
esac
check_transport_fixture() {
  printf '%s  %s\n' "$transport_manifest_pin" "$transport_manifest" | sha256sum --check --status &&
    sha256sum --check --status "$transport_manifest"
}
if [[ $transport_signed == true ]]; then
  case "$mode:${GITHUB_REF:-}" in
    *:refs/heads/main|fresh-admission-custody:refs/heads/verify/fresh-admission-custody) ;;
    custom-transport-campus:refs/heads/verify/transport-main-integration|standard-transport-lifecycle:refs/heads/verify/transport-main-integration) ;;
    *) die 'transport acceptance requires an approved integration or main ref.' ;;
  esac
  [[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_EVENT_NAME:-} == push &&
     ${GITHUB_REPOSITORY:-} == ankitraj6767/Eduverse && ${RUNNER_ENVIRONMENT:-} == github-hosted &&
     ${GITHUB_WORKFLOW_REF:-} == "ankitraj6767/Eduverse/$transport_workflow@$GITHUB_REF" ]] ||
    die 'transport acceptance requires its own disposable hosted workflow.'
  ((EUID != 0)) || die 'transport acceptance requires a non-root runner.'
  transport_api_tree=76ee5861351c03f06e9584cfb25a9315ea557cab
  if [[ $GITHUB_REF == refs/heads/main ]]; then
    transport_api_tree=$main_signed_api_tree
  fi
  transport_head=$(/usr/bin/git rev-parse --verify HEAD) || die 'expected a reviewed transport checkout.'
  [[ $transport_head == "${GITHUB_SHA:-}" && $transport_head == "${GITHUB_WORKFLOW_SHA:-}" &&
     $(/usr/bin/git rev-parse "$transport_head:apps/api") == "$transport_api_tree" ]] ||
    die 'transport checkout or API tree does not match the reviewed source.'
  /usr/bin/git diff --quiet "$transport_head" -- scripts/test-live.sh ||
    die 'transport launcher changed after checkout.'
  check_transport_fixture >/dev/null 2>&1 || die 'exact transport fixture changed.'
fi

tools=(docker java mvn python3 openssl timeout curl)
signed_local=false
case $mode in
  verified-applicant-status) signed_local=true; tools+=(flutter) ;;
  admission-lifecycle|family-exam-revision|custom-transport-campus|standard-transport-lifecycle|fresh-admission-custody) signed_local=true; tools+=(node sha256sum) ;;
  *) tools+=(npm node) ;;
esac
for tool in "${tools[@]}"; do
  command -v "$tool" >/dev/null || die "missing prerequisite: $tool"
done
docker compose version >/dev/null || die 'Docker Compose v2 is required.'
# Refuse remote Docker contexts: the stack and its bind mounts belong on this machine.
if [[ -n ${DOCKER_HOST:-} && -z ${DOCKER_CONTEXT:-} ]]; then
  docker_host=$DOCKER_HOST
else
  docker_host=$(docker context inspect --format '{{.Endpoints.docker.Host}}') || die 'could not inspect Docker context.'
fi
[[ $docker_host = unix:///?* && $docker_host != *[[:cntrl:]]* ]] ||
  die 'a local Docker Unix socket is required.'

# Every mode publishes synthetic Postgres/Keycloak ports on loopback. Engines
# before v28 can expose those bindings to hosts on the same L2 network. Probe
# the Docker server selected above, not the client or an ambient context.
if ! docker_server_version=$(timeout -k 2s 10s env -u DOCKER_CONTEXT -u DOCKER_HOST \
  docker --host "$docker_host" version --format '{{.Server.Version}}' 2>/dev/null); then
  die 'could not verify the selected Docker Engine server version.'
fi
if ! python3 - "$docker_server_version" <<'PY_STATUS_ENGINE'
import re, sys
version = re.fullmatch(r"v?([0-9]+)\.([0-9]+)\.([0-9]+)(?:\+[0-9A-Za-z]+(?:[.\-][0-9A-Za-z]+)*)?", sys.argv[1])
sys.exit(0 if version and tuple(map(int, version.groups())) >= (28, 0, 0) else 1)
PY_STATUS_ENGINE
then
  die "$mode needs Docker Engine server v28.0.0 or newer (stable)."
fi

if [[ $signed_local == false ]]; then
  [[ -x $web/node_modules/.bin/next && -x $web/node_modules/.bin/playwright ]] || die 'run npm ci in apps/web first.'
  for file in .env .env.local .env.development .env.development.local; do
    [[ ! -e $web/$file && ! -L $web/$file ]] || die "move apps/web/$file aside; this test must not load local application settings."
  done
else
  # Compose's opt-in !override tag must replace, not merge, host bindings.
  compose_version=$(docker compose version --short) || die 'could not read the Docker Compose version.'
  python3 - "$compose_version" <<'PY_STATUS_COMPOSE' || die "$mode needs Docker Compose v2.24.4 or newer (stable)."
import re, sys
version = re.fullmatch(r"v?(\d+)\.(\d+)\.(\d+)(?:[-+]desktop(?:[.\d]+)?)?", sys.argv[1])
sys.exit(0 if version and tuple(map(int, version.groups())) >= (2, 24, 4) else 1)
PY_STATUS_COMPOSE
  for path in /tmp "$repo"; do
    available=$(df -Pk -- "$path" | awk 'END {print $4}')
    [[ $available =~ ^[0-9]+$ && $available -ge 2097152 ]] ||
      die "$mode needs at least 2 GiB free on the checkout and temporary filesystems."
  done
fi

if [[ $mode == admission-lifecycle ]]; then
  ((EUID != 0)) || die 'admission lifecycle requires a non-root local user.'
  node_bin=$(type -P node) || die 'install Node.js 24.22.3.'
  [[ $node_bin = /* ]] || die 'use an absolute trusted Node.js 24.22.3 binary in PATH.'
  if ! lifecycle_node_version=$(timeout -k 2s 10s env -i PATH=/usr/bin:/bin "$node_bin" --version); then
    die 'could not verify the admission lifecycle Node runtime.'
  fi
  [[ $lifecycle_node_version == v24.22.3 ]] || die 'admission lifecycle requires Node.js 24.22.3.'
  if ! python3 -I - <<'PY_ADMISSION_DAY'
from datetime import date, datetime
from zoneinfo import ZoneInfo
import sys
today = datetime.now(ZoneInfo("Asia/Kolkata")).date()
sys.exit(0 if date(2026, 11, 20) <= today <= date(2027, 9, 25) else 1)
PY_ADMISSION_DAY
  then
    die 'admission lifecycle exact fixtures require school-local 2026-11-20 through 2027-09-25.'
  fi
  if ! sha256sum -c --status scripts/lib/live-admission-lifecycle.sha256; then
    die 'exact V101–V103 signed fixture or helper changed.'
  fi
  if [[ $include_report_release == true ]] && ! sha256sum -c --status scripts/lib/live-admission-v104.sha256; then
    die 'exact V104 signed fixture changed.'
  fi
fi

if [[ $mode == family-exam-revision || $transport_signed == true ]]; then
  node_bin=$(type -P node) || die 'install Node.js 24.22.3.'
  [[ $node_bin = /* ]] || die 'use an absolute trusted Node.js 24.22.3 binary in PATH.'
  node_version=$(timeout -k 2s 10s env -i PATH=/usr/bin:/bin "$node_bin" --version) ||
    die "could not verify the $mode Node runtime."
  [[ $node_version == v24.22.3 ]] || die "$mode requires Node.js 24.22.3."
fi

# A `java` command alone can be a JRE, and Maven can choose a different JVM.
# These version checks never run a Maven goal or load a project or user RC.
java_bin=$(type -P java)
mvn_bin=$(type -P mvn)
[[ $java_bin = /* && $mvn_bin = /* ]] || die 'use absolute Java and Maven executables in PATH.'
tool_env=(env -i PATH="$PATH" LC_ALL=C)
runtime_version=$(timeout -k 2s 10s "${tool_env[@]}" "$java_bin" -version 2>&1) ||
  die 'could not verify the API Java runtime.'
grep -Eq '^(openjdk|java) version "21([.][0-9]+)*([+][0-9]+)?"' <<< "$runtime_version" ||
  die 'live acceptance requires Java 21 on PATH for the API runtime.'

maven_env=("${tool_env[@]}" MAVEN_SKIP_RC=1)
if [[ -n ${JAVA_HOME:-} ]]; then
  [[ $JAVA_HOME = /* && $JAVA_HOME != *[[:cntrl:]]* ]] || die 'use an absolute JAVA_HOME for the selected Maven JDK.'
  maven_env+=(JAVA_HOME="$JAVA_HOME")
fi
maven_version=$(cd -- / && timeout -k 2s 10s "${maven_env[@]}" "$mvn_bin" --version 2>&1) ||
  die 'could not verify Maven and its selected Java runtime.'
compiler=$(python3 -I - "$maven_version" <<'PY_LIVE_MAVEN'
import re, sys
output = re.sub(r"\x1b\[[0-9;]*m", "", sys.argv[1])
mavens = re.findall(r"^Apache Maven ([0-9]+)\.([0-9]+)\.([0-9]+)(?:[ \t].*)?$", output, re.M)
jdks = re.findall(r"^Java version: 21(?:\.[0-9]+)*(?:\+[0-9]+)?, vendor: [^\r\n]*, runtime: (/[^\x00-\x1f\x7f]+)$", output, re.M)
if len(mavens) != 1 or tuple(map(int, mavens[0])) < (3, 9, 0) or len(jdks) != 1:
    sys.exit(1)
print(jdks[0].rstrip("/") + "/bin/javac")
PY_LIVE_MAVEN
) || die 'live acceptance requires Maven 3.9+ running on Java 21.'
[[ -f $compiler && -x $compiler ]] || die 'Maven selected a Java 21 runtime without a JDK compiler.'
javac_version=$(timeout -k 2s 10s "${tool_env[@]}" "$compiler" -version 2>&1) ||
  die 'could not verify the compiler from the Maven Java runtime.'
grep -Eq '^javac 21([.][0-9]+)*([+][0-9]+)?$' <<< "$javac_version" ||
  die 'Maven selected a JDK without a Java 21 compiler.'

if [[ $preflight_only == true ]]; then
  printf 'Live prerequisites checked for %s.\n' "$mode"
  printf '%s\n' 'Preflight only: no test-port probes, fixture workspace, services or acceptance run.'
  exit 0
fi

check_ports() {
  python3 - "$@" <<'PY'
import errno
import socket
import sys

for port in map(int, sys.argv[1:]):
    for family, address in ((socket.AF_INET, "127.0.0.1"), (socket.AF_INET6, "::1")):
        try:
            with socket.socket(family, socket.SOCK_STREAM) as probe:
                probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                probe.bind((address, port))
        except OSError as error:
            if family == socket.AF_INET6 and error.errno in (errno.EAFNOSUPPORT, errno.EADDRNOTAVAIL, errno.EPROTONOSUPPORT):
                continue
            sys.exit(f"Live acceptance: cannot reserve loopback port {port}; stop the conflicting service first.")
PY
}
pg_port=5432
api_port=8080
kc_port=8081
if [[ $mode == verified-applicant-status ]]; then
  pg_port=15432
  api_port=18080
  kc_port=18081
  check_ports "$pg_port" "$api_port" "$kc_port"
elif [[ $mode == admission-lifecycle || $mode == family-exam-revision || $transport_signed == true ]]; then
  # Frozen Node specs/helpers require the original 8080/8081 pair.
  pg_port=15432
  check_ports "$pg_port" "$api_port" "$kc_port"
else
  check_ports 3000 5432 8080 8081
fi
issuer="http://localhost:$kc_port/realms/eduverse"
probe_host=localhost
probe_curl=(curl)
if [[ $signed_local == true ]]; then
  probe_host=127.0.0.1
  # First argument suppresses curlrc settings (proxy, credentials, redirects).
  probe_curl+=(--disable)
fi

project="eduverse-live-$(openssl rand -hex 12)"
if [[ $signed_local == true ]]; then
  tmp=$(mktemp -d /tmp/edu-auth-check.XXXXXX)
else
  tmp=$(mktemp -d)
fi
started=0
pids=()
family_exam_revision_success=false
report_replacement_success=false
transport_success=false
compose_root=$repo
keycloak_fixture=scripts/lib/live-keycloak-fixtures.py
if [[ $mode == family-exam-revision ]]; then
  family_exam_revision_fixture="$tmp/family-exam-revision-fixture"
  compose_root=$family_exam_revision_fixture
elif [[ $transport_signed == true ]]; then
  compose_root="$tmp/$mode-fixture"
  keycloak_fixture=$transport_keycloak
fi
compose=(env -u DOCKER_CONTEXT -u DOCKER_HOST docker --host "$docker_host" compose
  --project-name "$project" --project-directory "$compose_root" --env-file "$tmp/compose.env"
  -f "$compose_root/compose.yaml" -f "$tmp/compose.override.yaml")
cleanup() {
  local status=$?
  trap - EXIT
  trap '' INT TERM
  local pid
  for pid in "${pids[@]}"; do kill -TERM "$pid" 2>/dev/null || true; done
  for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null || true; done
  if ((started)) && ! timeout -k 5s 60s "${compose[@]}" down --volumes --remove-orphans >"$tmp/down.log" 2>&1; then
    printf 'Live acceptance: teardown failed for isolated Compose project %s. Check the local Docker daemon.\n' "$project" >&2
    status=1
  fi
  rm -rf -- "$tmp"
  if [[ $status == 0 && $family_exam_revision_success == true ]]; then
    printf '%s\n' 'Signed family exam revision: 1 passed; owner audit verified; scoped teardown command succeeded.'
  fi
  if [[ $status == 0 && $report_replacement_success == true ]]; then
    if [[ ! -e $tmp && ! -L $tmp ]]; then
      printf '%s\n' 'Signed same-learner report replacement: 1 passed; owner verified immutable first release; scoped teardown completed.'
    else
      status=1
    fi
  fi
  if [[ $status == 0 && $transport_success == true ]]; then
    printf '%s\n' "$transport_result"
  fi
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [[ $mode == family-exam-revision ]]; then
  mkdir -m 700 -- "$family_exam_revision_fixture"
  for file in "${family_exam_revision_files[@]}" "$family_exam_revision_manifest"; do
    [[ -f $file && ! -L $file ]] || die 'expected regular family exam revision sources.'
    mkdir -p -m 700 -- "$(dirname -- "$family_exam_revision_fixture/$file")"
    # These two non-secret repository inputs are read via the daemon's read-only binds.
    file_mode=400
    case $file in infra/keycloak/eduverse-realm.json|infra/postgres/01-role.sh) file_mode=444 ;; esac
    cp -- "$file" "$family_exam_revision_fixture/$file" && chmod "$file_mode" -- "$family_exam_revision_fixture/$file" ||
      die 'could not privately freeze the family exam revision fixture.'
  done
  (cd "$family_exam_revision_fixture" && check_family_exam_revision_files) >/dev/null 2>&1 ||
    die 'exact family exam revision files changed after preflight.'
fi

if [[ $transport_signed == true ]]; then
  mkdir -m 700 -- "$compose_root"
  # Read only the reviewed manifest and copy each exact fixture to private storage.
  while read -r digest file; do
    [[ $digest =~ ^[0-9a-f]{64}$ && $file != /* && $file != *..* &&
       -f $file && ! -L $file ]] || die 'expected regular pinned transport fixtures.'
    mkdir -p -m 700 -- "$(dirname -- "$compose_root/$file")"
    file_mode=400
    case $file in infra/keycloak/eduverse-realm.json|infra/postgres/01-role.sh) file_mode=444 ;; esac
    cp -- "$file" "$compose_root/$file" && chmod "$file_mode" -- "$compose_root/$file" ||
      die 'could not privately freeze the transport fixture.'
  done < "$transport_manifest"
  cp -- "$transport_manifest" "$compose_root/$transport_manifest"
  chmod 400 -- "$compose_root/$transport_manifest"
  (cd "$compose_root" && check_transport_fixture) >/dev/null 2>&1 ||
    die 'exact transport files changed after preflight.'
fi

if [[ $mode == verified-applicant-status ]]; then
  # Prepare only locked offline mobile dependencies and an empty tool home
  # before creating the realm, database or any credentials.
  flutter_bin=$(type -P flutter) || die 'Flutter is not installed.'
  case "$flutter_bin" in /*) ;; *) die 'use an absolute Flutter SDK entry in PATH.' ;; esac
  pub_cache=${PUB_CACHE:-$HOME/.pub-cache}
  [[ $pub_cache = /* && -d $pub_cache ]] || die 'preload the locked Flutter dependencies into an absolute PUB_CACHE.'
  mkdir -m 700 "$tmp/mobile" "$tmp/mobile/qa" "$tmp/flutter-home" "$tmp/flutter-config" "$tmp/flutter-cache"
  cp -R -- apps/mobile/lib "$tmp/mobile/"
  cp -- apps/mobile/{pubspec.yaml,pubspec.lock,.fvmrc} "$tmp/mobile/"
  cp -- apps/mobile/qa/signed_applicant_status_test.dart "$tmp/mobile/qa/"
  flutter_env=(env -i "PATH=$PATH" LANG=C.UTF-8 "HOME=$tmp/flutter-home" "TMPDIR=$tmp"
    "XDG_CONFIG_HOME=$tmp/flutter-config" "XDG_CACHE_HOME=$tmp/flutter-cache"
    "PUB_CACHE=$pub_cache" CI=true FLUTTER_SUPPRESS_ANALYTICS=true DART_SUPPRESS_ANALYTICS=true)
  (
    cd "$tmp/mobile" || exit 1
    ulimit -f 524288 || exit 1
    timeout -k 5s 45s "${flutter_env[@]}" "$flutter_bin" --no-version-check --version --machine >"$tmp/flutter-version.json" || exit 1
    python3 - "$tmp/flutter-version.json" .fvmrc <<'PY_STATUS_VERSION' || exit 1
import json, sys
from pathlib import Path
running, pin = [json.loads(Path(name).read_text()) for name in sys.argv[1:]]
sys.exit(0 if running["frameworkVersion"] == pin["flutter"] else 1)
PY_STATUS_VERSION
    timeout -k 5s 90s "${flutter_env[@]}" "$flutter_bin" --no-version-check pub get --offline --enforce-lockfile
  ) >"$tmp/flutter-setup.log" 2>&1 || die 'preload the pinned Flutter SDK/Linux tester and locked dependencies before running this gate.'
fi

printf 'Building the API test artifact.\n'
if [[ $with_report_pdf == true ]]; then
  # The inherited cleanup trap is installed. Revalidate source bytes before
  # any credentials, Compose or API listeners, and give the JVM only frozen copies.
  pdf_v1_fixture="$tmp/pdf-v1-fixture"
  if [[ $include_active_report == true ]]; then pdf_v1_fixture="$tmp/active-report-fixture"; fi
  mkdir -m 700 -- "$pdf_v1_fixture" >/dev/null 2>&1 || die 'could not prepare the private PDF fixture.'
  for file in "${pdf_v1_resources[@]}"; do
    mkdir -p -m 700 -- "$pdf_v1_fixture/${file%/*}" >/dev/null 2>&1 || die 'could not prepare the private PDF source path.'
    [[ -f $file && ! -L $file ]] || die 'expected regular PDF scenario sources.'
    cp -- "$file" "$pdf_v1_fixture/$file" >/dev/null 2>&1 &&
      chmod 400 -- "$pdf_v1_fixture/$file" >/dev/null 2>&1 ||
      die 'could not protect the private V104 PDF fixture.'
  done
  if ! (cd "$pdf_v1_fixture" && check_pdf_v1_manifest) >/dev/null 2>&1; then
    die 'exact private V104 PDF fixture changed after preflight.'
  fi
  if [[ $include_active_report_replacement == true ]] &&
     ! (cd "$pdf_v1_fixture" && check_replacement_manifest) >/dev/null 2>&1; then
    die 'exact private report replacement source changed after preflight.'
  fi
  if ! "${pdf_v1_clean[@]}" timeout -k 2s 8s /usr/bin/python3 -I "$pdf_v1_fixture/$pdf_v1_helper" \
      "$pdf_v1_font_source" --copy-into-synthetic-workspace "$tmp" >"$tmp/pdf-v1-fonts.log" 2>&1; then
    die 'could not privately freeze the four pinned synthetic PDF fonts.'
  fi
  report_pdf_v1_font_dir="$tmp/report-fonts"
  report_pdf_v1_spec="$pdf_v1_fixture/$pdf_v1_spec"
  if [[ $include_active_report == true ]]; then
    active_report_fixture=$pdf_v1_fixture
    active_report_font_dir=$report_pdf_v1_font_dir
  fi
  mkdir -m 700 "$tmp/api-build" >/dev/null 2>&1 || die 'could not prepare the private V104 PDF API copy.'
  if ! ( "${pdf_v1_git[@]}" archive --format=tar "$pdf_v1_head" apps/api |
      "${pdf_v1_clean[@]}" /usr/bin/tar --extract --directory="$tmp/api-build" --no-same-owner --no-same-permissions ) >/dev/null 2>&1; then
    die 'could not stage the exact private API source for this disposable run.'
  fi
  api_build="$tmp/api-build/apps/api"
  (
    cd "$api_build"
    "${pdf_v1_clean[@]}" timeout -k 5s 6m "${maven_env[@]}" "$mvn_bin" -o -B -f pom.xml -DskipTests clean package
  ) >"$tmp/pdf-v1-api-build.log" 2>&1 || die 'preload the exact API Maven dependencies for the private offline build.'
  artifacts=("$api_build"/target/school-api-*.jar)
elif [[ $mode == family-exam-revision || $transport_signed == true ]]; then
  mkdir -m 700 -- "$tmp/api-build"
  reviewed_head=${family_exam_revision_head:-${transport_head:-}}
  if ! (/usr/bin/git archive --format=tar "$reviewed_head" apps/api |
    /usr/bin/tar --extract --directory="$tmp/api-build" --no-same-owner --no-same-permissions) >/dev/null 2>&1; then
    die "could not privately freeze the exact $mode API source."
  fi
  (
    cd "$tmp/api-build/apps/api"
    timeout -k 5s 6m "${maven_env[@]}" "$mvn_bin" -B -f pom.xml -DskipTests clean package
  ) >"$tmp/$mode-api-build.log" 2>&1 || die "could not build the exact $mode API."
  artifacts=("$tmp/api-build/apps/api"/target/school-api-*.jar)
else
  timeout -k 5s 6m mvn -B -f apps/api/pom.xml -DskipTests clean package
  artifacts=("$repo"/apps/api/target/school-api-*.jar)
fi
[[ ${#artifacts[@]} = 1 && -f ${artifacts[0]} ]] || die 'expected one runnable school-api JAR.'

# All credentials are random for this exact run. Compose and services get only the
# values they need. Do not print application/Browser logs: they can contain tokens.
unset EDU_MIGRATION_PASSWORD EDU_DB_PASSWORD KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_OIDC_CLIENT_SECRET
unset admission_guardian_password EDUVERSE_SMOKE_ADMISSION_GUARDIAN_PASSWORD
for key in EDU_MIGRATION_PASSWORD EDU_DB_PASSWORD KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_OIDC_CLIENT_SECRET; do
  printf -v "$key" '%s' "$(openssl rand -hex 32)"
  printf '%s=%s\n' "$key" "${!key}" >> "$tmp/compose.env"
done
if [[ $signed_local == true ]]; then
  signed_log_driver=local
  # Hosted lifecycle and verified-applicant startup reported logging configuration
  # failures with local. Keep identical bounds with the built-in JSON-file driver.
  [[ $mode != admission-lifecycle && $mode != family-exam-revision && $mode != verified-applicant-status && $transport_signed == false ]] || signed_log_driver=json-file
  cat >"$tmp/compose.override.yaml" <<YAML
services:
  postgres:
    ports: !override ["127.0.0.1:$pg_port:5432"]
    logging:
      driver: $signed_log_driver
      options: {max-size: "10m", max-file: "1"}
  keycloak:
    ports: !override ["127.0.0.1:$kc_port:8080"]
    environment:
      KC_HOSTNAME: http://localhost:$kc_port
    logging:
      driver: $signed_log_driver
      options: {max-size: "10m", max-file: "1"}
YAML
else
  cat >"$tmp/compose.override.yaml" <<'YAML'
services:
  keycloak:
    environment:
      KC_HOSTNAME: http://localhost:8081
YAML
fi
for key in EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD; do
  printf -v "$key" '%s' "$(openssl rand -hex 20)"
done
db_password=$EDU_DB_PASSWORD
migration_password=$EDU_MIGRATION_PASSWORD
oidc_secret=$EDUVERSE_OIDC_CLIENT_SECRET
unset HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy NODE_USE_ENV_PROXY
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
session_key=$(openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n')

if [[ $signed_local == true ]]; then
  # Inspect the actual Compose merge without emitting the resolved environment
  # configuration (it contains this run's temporary credentials).
  if ! timeout -k 5s 20s "${compose[@]}" config --format json \
    >"$tmp/status-compose-resolved.json" 2>"$tmp/status-compose-config.log"; then
    die 'could not resolve the isolated signed Compose configuration.'
  fi
  if ! python3 - "$tmp/status-compose-resolved.json" "$mode" "$compose_root" 2>/dev/null <<'PY_STATUS_PORTS'
import json, sys
from pathlib import Path
try:
    config = json.loads(Path(sys.argv[1]).read_text())
    services = config["services"]
    if set(services) != {"postgres", "keycloak"}:
        sys.exit(1)
    keycloak_port = {"verified-applicant-status": 18081, "admission-lifecycle": 8081, "family-exam-revision": 8081, "custom-transport-campus": 8081, "standard-transport-lifecycle": 8081, "fresh-admission-custody": 8081}[sys.argv[2]]
    for name, published, target in (("postgres", 15432, 5432), ("keycloak", keycloak_port, 8080)):
        item = services[name]
        ports = item["ports"]
        if ("network_mode" in item or len(ports) != 1 or ports[0].get("host_ip") != "127.0.0.1"
                or int(ports[0]["published"]) != published or int(ports[0]["target"]) != target
                or ports[0].get("protocol", "tcp") != "tcp"):
            sys.exit(1)
    if sys.argv[2] in {"family-exam-revision", "custom-transport-campus", "standard-transport-lifecycle", "fresh-admission-custody"}:
        for svc, source, target in (
            ("postgres", "infra/postgres/01-role.sh", "/docker-entrypoint-initdb.d/01-role.sh"),
            ("keycloak", "infra/keycloak/eduverse-realm.json", "/opt/keycloak/data/import/eduverse-realm.json"),
        ):
            binds = [v for v in services[svc]["volumes"] if v["type"] == "bind"]
            if (len(binds) != 1 or binds[0]["source"] != str(Path(sys.argv[3]) / source)
                    or binds[0]["target"] != target or binds[0].get("read_only") is not True):
                sys.exit(1)
except (OSError, KeyError, IndexError, TypeError, ValueError):
    sys.exit(1)
PY_STATUS_PORTS
  then
    die 'resolved Compose bindings must be exactly the two alternate IPv4 loopback ports.'
  fi
  rm -- "$tmp/status-compose-resolved.json"
fi

printf 'Starting disposable PostgreSQL and Keycloak.\n'
started=1
timeout -k 5s 4m "${compose[@]}" up --detach --wait --wait-timeout 120 >"$tmp/compose.log" 2>&1 || {
  compose_status=$?
  if [[ $mode == admission-lifecycle ]]; then
    # The command's private CLI output is not a service log. Print only fixed
    # diagnostic categories; keep exactly the same original failure and trap.
    python3 -I - "$tmp/compose.log" "$compose_status" 2>/dev/null <<'PY_ADMISSION_COMPOSE_DIAGNOSTIC' || true
# Embedded in the held script. Receives private Compose CLI output only.
import os
import re
import stat
import sys

_LIMIT = 65536
_ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
_PREFIXES = (
    "error response from daemon:", "dependency failed to start:", "error: ",
    "failed to pull ", "failed to resolve ", "failed to register layer:",
    "failed to create ", "container ", "bind for ", "failed to start ",
    "no space left on device", "disk quota exceeded",
)
_PATTERNS = {
    "host-port-binding": r"\b(?:port is already allocated|address already in use|failed to bind host port|ports are not available)\b",
    "logging-driver": r"\b(?:invalid log option|unknown log opt(?:ion)?|failed to initialize (?:[a-z0-9-]+ )?logging driver)\b",
    "image-fetch": r"\b(?:pull access denied|manifest unknown|error pulling image configuration|failed to (?:pull image|resolve reference))\b",
    "storage-capacity": r"\b(?:no space left on device|disk quota exceeded)\b",
    "service-unhealthy": r"\bcontainer [a-z0-9_.-]+ is unhealthy\b",
    "service-exited": r"\b(?:container|service) [a-z0-9_.-]+ (?:has )?exited(?: |$)",
}
_EXIT_CODES = {124:"startup-command-timed-out", 137:"startup-command-killed", 143:"startup-command-interrupted"}


def classify(path, status):
    if status in _EXIT_CODES:
        return _EXIT_CODES[status]
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(fd, "rb") as file:
            meta = os.fstat(file.fileno())
            if (not stat.S_ISREG(meta.st_mode) or meta.st_uid != os.geteuid()
                    or meta.st_mode & 0o077 or meta.st_size > _LIMIT):
                return "unknown"
            raw = file.read(_LIMIT+1)
        if not 0 < len(raw) <= _LIMIT:
            return "unknown"
        lines = _ANSI.sub("", raw.decode("utf-8",errors="strict")).lower().splitlines()
    except (OSError, UnicodeError):
        return "unknown"
    found = set()
    for record in lines:
        line = record.strip()
        if line.startswith(_PREFIXES):
            found.update(category for category, pattern in _PATTERNS.items() if re.search(pattern, line))
    if len(found) > 1:
        return "ambiguous"
    return next(iter(found), "unknown")


if __name__ == "__main__":
    print("Live acceptance: Compose startup diagnostic: " + classify(sys.argv[1],int(sys.argv[2])) + ".")
PY_ADMISSION_COMPOSE_DIAGNOSTIC
  fi
  die 'could not start the isolated PostgreSQL/Keycloak Compose project.'
}
ready() {
  local label=$1 url=$2 pid=${3:-} seconds=${4:-120}
  local deadline=$((SECONDS + seconds))
  while ((SECONDS < deadline)); do
    if [[ -n $pid ]] && ! kill -0 "$pid" 2>/dev/null; then die "$label exited during startup."; fi
    if "${probe_curl[@]}" -4 --noproxy '*' --max-time 2 --fail --silent --output /dev/null -- "$url"; then return; fi
    sleep 1
  done
  die "$label did not become ready."
}
ready Keycloak "http://$probe_host:$kc_port/realms/eduverse/.well-known/openid-configuration" '' 180

fixture_args=()
if [[ $signed_local == true ]]; then
  if [[ $mode == fresh-admission-custody ]]; then
    # This existing pinned provisioner creates the four actors without platform-admin access.
    fixture_args+=(--custom-transport-campus)
  else
    fixture_args+=("--$mode")
  fi
fi
if ! identities=$(export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD \
  EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
  timeout -k 5s 2m python3 "$compose_root/$keycloak_fixture" "$tmp/jwt-fixtures.json" "${fixture_args[@]}" 2>"$tmp/keycloak-setup.log"
); then die 'could not provision disposable Keycloak accounts or the JWT fixture.'; fi
read -r registrar operator willow_registrar <<< "$identities"
if [[ $mode == canonical ]]; then
  admission_guardian_password=$(openssl rand -hex 20) || die 'could not create the disposable guardian secret.'
  export -n admission_guardian_password
  if ! (
    export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD
    export EDUVERSE_SMOKE_ADMISSION_GUARDIAN_PASSWORD="$admission_guardian_password"
    timeout -k 3s 35s python3 -I "$repo/scripts/lib/live-admission-guardian-keycloak.py"
  ) >/dev/null 2>&1; then die 'could not provision the disposable admissions guardian.'; fi
fi
if [[ $mode == fresh-admission-custody ]]; then
  custody_started=$SECONDS
  if ! custody_identities=$(
    export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD \
      EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
    timeout -k 3s 35s python3 -I "$compose_root/scripts/lib/live-custody-signers.py" "$tmp/lifecycle-signers.json"
  ) 2>"$tmp/custody-identity.log"; then die 'could not mint the disposable custody actors.'; fi
  read -r custody_registrar custody_reviewer custody_scanner custody_applicant custody_officer custody_extra <<< "$custody_identities"
  custody_uuid='^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
  [[ $custody_registrar == "$registrar" && $custody_reviewer == "$operator" && $custody_scanner =~ $custody_uuid &&
     $custody_applicant =~ $custody_uuid && $custody_officer =~ $custody_uuid && -z $custody_extra ]] ||
    die 'invalid disposable custody actor roles.'
  custody_key=$(openssl rand -base64 32) || die 'could not create an ephemeral custody key.'
  mkdir -m 700 -- "$tmp/lifecycle-home"
  chain_deadline=$((custody_started + 150))
fi

printf 'Migrating PostgreSQL and loading synthetic school fixtures.\n'
check_ports "$api_port"
(
  # Shell environment assignments (not argv) keep credentials out of process listings.
  unset "${!SPRING_@}" "${!EDU_@}" "${!EDUVERSE_@}" "${!SERVER_@}" JDK_JAVA_OPTIONS JAVA_TOOL_OPTIONS _JAVA_OPTIONS
  export EDU_DB_URL="jdbc:postgresql://127.0.0.1:$pg_port/eduverse" EDU_DB_USER=edu_app
  export EDU_MIGRATION_USER=edu_migrate EDU_DB_PASSWORD=$db_password EDU_MIGRATION_PASSWORD=$migration_password
  export EDU_OIDC_ISSUER=$issuer
  if [[ $mode == family-exam-revision || $transport_signed == true ]]; then
    export EDU_PLATFORM_PROVISIONER_SUBJECTS=
  else
    export EDU_PLATFORM_PROVISIONER_SUBJECTS=$operator
  fi
  if [[ $mode == fresh-admission-custody ]]; then
    export EDU_ADMISSIONS_TEST_BLOB_STORE=true EDU_ADMISSIONS_TEST_BLOB_KEY=$custody_key
    export EDU_DOCUMENT_SCANNER_SUBJECTS=$custody_scanner EDU_DOCUMENT_INGEST_SUBJECTS=
  fi
  export EDU_HTTP_BIND=127.0.0.1 SERVER_PORT=$api_port
  export SPRING_CONFIG_LOCATION=classpath:/application.yml
  if [[ $with_report_pdf == true ]]; then
    [[ $report_pdf_v1_font_dir == "$tmp/report-fonts" ]] || die 'missing private verified report fonts.'
    export EDU_REPORT_PDF_FONT_DIR=$report_pdf_v1_font_dir
  fi
  cd "$tmp"
  exec timeout -k 5s 15m java -Djava.io.tmpdir="$tmp" -jar "${artifacts[0]}"
) >"$tmp/api.log" 2>&1 &
api_pid=$!
pids+=("$api_pid")
ready API "http://$probe_host:$api_port/actuator/health" "$api_pid"
seed_timeout=45s
seed() {
  timeout -k 5s "$seed_timeout" "${compose[@]}" exec -T postgres \
    sh -c 'PGPASSWORD="$POSTGRES_PASSWORD" exec psql -X -qAt --host 127.0.0.1 --username edu_migrate --dbname eduverse -v ON_ERROR_STOP=1 "$@"' sh \
    -v "registrar_subject=$registrar" "$@"
}
seed < "$compose_root/infra/postgres/demo-school.sql" >"$tmp/seed.log" 2>&1 || die 'could not load the synthetic school fixture.'
if [[ $mode == canonical ]]; then
  { seed < infra/postgres/demo-academic-access.sql &&
    seed -v "willow_subject=$willow_registrar" < infra/postgres/live-auth-matrix.sql; } \
    >>"$tmp/seed.log" 2>&1 || die 'could not load the synthetic academic and JWT fixtures.'
  seed < infra/postgres/live-admission-guardian-grant.sql >>"$tmp/seed.log" 2>&1 ||
    die 'could not load the synthetic registrar guardian-invitation grant.'
  seed < infra/postgres/live-browser-class-activities.sql >>"$tmp/seed.log" 2>&1 ||
    die 'could not load the synthetic browser class activities fixture.'
fi
if [[ $mode == admission-lifecycle ]]; then
  ready 'Public school fixture' "http://$probe_host:$api_port/api/v1/public/schools/cedar-school" "$api_pid"
  # This helper only orchestrates exact checked-in phases; startup, seed,
  # non-owner API privileges, and cleanup stay in this common launcher.
  source scripts/lib/live-admission-lifecycle.sh
  if [[ $include_active_report == true ]]; then
    source "$active_report_fixture/scripts/lib/live-admission-active-report.sh"
    if [[ $include_active_report_retention == true ]]; then
      source "$active_report_fixture/scripts/lib/live-admission-active-report-retention.sh"
    fi
  fi
  if [[ $include_active_report_replacement == true ]]; then
    # Established before the original 245s window, never extends it or remints.
    replacement_deadline=$((SECONDS + 245))
  fi
  run_admission_lifecycle
  if [[ $include_active_report_replacement == true ]]; then
    source "$active_report_fixture/scripts/lib/live-admission-report-replacement.sh"
    admission_lifecycle_report_replacement "$replacement_deadline" || die 'exact terminal report replacement did not qualify.'
    report_replacement_success=true
  fi
  exit 0
fi
if [[ $mode == family-exam-revision ]]; then
  ready 'Public school fixture' "http://$probe_host:$api_port/api/v1/public/schools/cedar-school" "$api_pid"
  source "$family_exam_revision_fixture/scripts/lib/live-admission-lifecycle.sh"
  source "$family_exam_revision_fixture/scripts/lib/live-family-exam-revision.sh"
  run_family_exam_revision || exit 1
  family_exam_revision_success=true
  exit 0
fi
if [[ $transport_signed == true ]]; then
  ready 'Public school fixture' "http://$probe_host:$api_port/api/v1/public/schools/cedar-school" "$api_pid"
  case $mode in
    custom-transport-campus) transport_campus_fixture=$compose_root ;;
    standard-transport-lifecycle) transport_lifecycle_fixture=$compose_root ;;
  esac
  source "$compose_root/scripts/lib/live-admission-lifecycle.sh"
  source "$compose_root/$transport_helper"
  "$transport_run" || exit 1
  transport_success=true
  exit 0
fi
distinct_fixture_subjects() {
  (($# == 5)) || return 1
  local subject previous
  local -a seen=()
  for subject in "$@"; do
    [[ $subject =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || return 1
    for previous in "${seen[@]}"; do [[ $subject != "$previous" ]] || return 1; done
    seen+=("$subject")
  done
}

if [[ $mode == verified-applicant-status ]]; then
  printf 'Preparing the private verified-status fixture.\n'
  ready 'Public school fixture' "http://$probe_host:$api_port/api/v1/public/schools/cedar-school" "$api_pid"
  if ! status_identities=$(
    export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD \
      EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
    timeout -k 5s 90s python3 scripts/lib/live-report-card-fixtures.py \
      "$tmp/report-fixtures.json" --verified-applicant-status
  ) 2>"$tmp/status-identity.log"; then die 'could not mint the disposable signed status fixture.'; fi
  read -r status_registrar reviewer publisher guardian student extra <<< "$status_identities"
  [[ $status_registrar == "$registrar" && -z $extra ]] &&
    distinct_fixture_subjects "$status_registrar" "$reviewer" "$publisher" "$guardian" "$student" ||
    die 'invalid disposable status actor fixture.'
  seed -v "reviewer_subject=$reviewer" -v "publisher_subject=$publisher" \
    -v "guardian_subject=$guardian" -v "student_subject=$student" \
    < infra/postgres/live-verified-applicant-status.sql >>"$tmp/seed.log" 2>&1 ||
    die 'could not install the synthetic verified-status fixture.'

  printf 'Running the signed Flutter applicant status check.\n'
  (
    cd "$tmp/mobile"
    ulimit -f 524288
    exec timeout -k 5s 130s "${flutter_env[@]}" EDUVERSE_SIGNED_DART_STATUS=1 \
      "EDUVERSE_SIGNED_DART_STATUS_FIXTURE=$tmp/report-fixtures.json" \
      "$flutter_bin" --no-version-check test --no-pub --concurrency=1 --reporter json qa/signed_applicant_status_test.dart
  ) >"$tmp/flutter.json" 2>"$tmp/flutter-test.log" &
  test_pid=$!
  pids+=("$test_pid")
  wait "$test_pid" || die 'signed Flutter applicant status did not pass.'
  python3 - "$tmp/flutter.json" 2>/dev/null <<'PY_STATUS_RESULT' || die 'incomplete Flutter signed-status report.'
import json, sys
from pathlib import Path
events = [json.loads(line) for line in Path(sys.argv[1]).read_text().splitlines() if line.startswith('{')]
title = 'authenticated exact applicant status uses real Dart HTTP and Keycloak'
ids = [e['test']['id'] for e in events if e.get('type') == 'testStart' and e['test']['name'] == title]
if len(ids) != 1:
    sys.exit(1)
completed = [e for e in events if e.get('type') == 'testDone' and e['testID'] == ids[0]]
if (len(completed) != 1 or completed[0]['result'] != 'success' or completed[0]['skipped']
        or not any(e.get('type') == 'done' and e.get('success') is True for e in events)):
    sys.exit(1)
PY_STATUS_RESULT
  if ! audit_state=$(seed 2>"$tmp/auth-audit.log" <<< 'select public.qa_v96_verified_applicant_status_audit();'); then
    die 'could not verify the protected applicant-status isolation audit.'
  fi
  [[ $audit_state == unchanged ]] || die 'the protected applicant-status fixture changed.'
  printf 'Signed Flutter applicant status: 1 passed, no skips; protected data unchanged.\n'
  exit 0
fi
ready 'Public school fixture' 'http://localhost:8080/api/v1/public/schools/cedar-school' "$api_pid"

printf 'Starting the loopback-only Next.js app.\n'
check_ports 3000
(
  cd "$web"
  unset "${!EDUVERSE_@}" "${!NEXT_PUBLIC_@}" NODE_OPTIONS
  export NODE_ENV=development NEXT_TELEMETRY_DISABLED=1 TMPDIR=$tmp
  export EDUVERSE_WEB_ORIGIN=http://localhost:3000 EDUVERSE_API_ORIGIN=http://localhost:8080 EDUVERSE_ALLOW_LOCAL_HTTP=1
  export EDUVERSE_OIDC_ISSUER=http://localhost:8081/realms/eduverse EDUVERSE_OIDC_CLIENT_ID=eduverse-web
  export EDUVERSE_OIDC_CLIENT_SECRET=$oidc_secret EDUVERSE_SESSION_KEY=$session_key
  exec timeout -k 5s 15m ./node_modules/.bin/next dev --hostname 127.0.0.1 --port 3000
) >"$tmp/web.log" 2>&1 &
web_pid=$!
pids+=("$web_pid")
ready 'Next.js' 'http://localhost:3000' "$web_pid"

audit_path=infra/postgres/live-auth-matrix-audit.sql
minimum_cases=4
if [[ $mode == library ]]; then
  printf 'Preparing fresh signed identities and the disposable library catalog.\n'
  # Mint these five short-lived API tokens only after both applications are ready.
  unset EDUVERSE_SMOKE_LIBRARY_STUDENT_PASSWORD
  library_student_password=$(openssl rand -hex 32)
  if ! library_identities=$(
    export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD \
      EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
    export EDUVERSE_SMOKE_LIBRARY_STUDENT_PASSWORD=$library_student_password
    timeout -k 5s 90s python3 scripts/lib/live-report-card-fixtures.py "$tmp/library-fixtures.json" &&
    timeout -k 5s 45s python3 scripts/lib/live-library-browser-student.py
  ) 2>"$tmp/library-identity.log"; then die 'could not provision the synthetic library actors.'; fi
  read -r library_registrar reviewer publisher guardian student extra <<< "$library_identities"
  [[ $library_registrar == "$registrar" && -z $extra ]] &&
    distinct_fixture_subjects "$library_registrar" "$reviewer" "$publisher" "$guardian" "$student" ||
    die 'invalid synthetic library identity fixture.'
  seed -v "reviewer_subject=$reviewer" -v "publisher_subject=$publisher" \
    -v "guardian_subject=$guardian" -v "student_subject=$student" \
    < infra/postgres/live-library.sql >>"$tmp/seed.log" 2>&1 || die 'could not load the synthetic library fixture.'
  audit_path=infra/postgres/live-library-audit.sql
  minimum_cases=1
fi

printf 'Running live browser acceptance (no screenshots, traces or logs are published).\n'
test_status=0
(
  cd "$web"
  unset "${!PLAYWRIGHT_@}" NODE_OPTIONS NODE_DEBUG PWDEBUG DEBUG
  unset EDUVERSE_SMOKE_LIBRARY_FIXTURE EDUVERSE_SMOKE_JWT_FIXTURE EDUVERSE_SESSION_KEY
  export EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD TMPDIR=$tmp
  if [[ $mode == library ]]; then
    export EDUVERSE_SMOKE_LIBRARY_STUDENT_PASSWORD=$library_student_password
    export EDUVERSE_SMOKE_LIBRARY_FIXTURE=$tmp/library-fixtures.json
    exec timeout -k 5s 4m ./node_modules/.bin/playwright test \
      --config=playwright.library.config.ts --workers=1 --reporter=json --trace=off --output="$tmp/playwright"
  fi
  export EDUVERSE_SMOKE_ACADEMICS=1 EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD
  export EDUVERSE_SMOKE_ADMISSION_GUARDIAN_PASSWORD="$admission_guardian_password"
  export EDUVERSE_SMOKE_JWT_FIXTURE=$tmp/jwt-fixtures.json
  # The canonical platform fixture verifies its synthetic signed-in cookie.
  # Pass only this run's disposable seal to that worker subprocess.
  export EDUVERSE_SESSION_KEY="$session_key"
  exec timeout -k 5s 8m npm run --silent test:live -- --reporter=json --trace=off --timeout=90000 --output="$tmp/playwright"
) >"$tmp/playwright.json" 2>"$tmp/playwright.log" &
test_pid=$!
pids+=("$test_pid")
wait "$test_pid" || test_status=$?
# Publish only safe counts and exact allowlisted canonical result categories.
# Never show report diagnostics, locations, invitation codes, or login values.
report_status=0
python3 -I scripts/lib/live-playwright-report.py "$tmp/playwright.json" "$minimum_cases" "$mode" \
  2>/dev/null || report_status=$?
missing_report='no complete Playwright report; check Chromium installation and the browser timeout.'
# The canonical audit reads independent denial fixtures even when browser
# output is missing. Library auditing requires a completed positive journey.
if [[ $mode != canonical ]] && ((report_status == 2)); then
  die "$missing_report"
fi
if ! audit_state=$(seed < "$audit_path" 2>"$tmp/auth-audit.log"); then
  die 'could not verify the isolation audit.'
fi
[[ $audit_state = unchanged ]] || die 'denied requests changed a protected fixture or appended an unexpected audit event.'
((report_status != 2)) || die "$missing_report"
((report_status == 0 && test_status == 0)) || die 'browser acceptance did not pass completely.'
