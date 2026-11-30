#!/usr/bin/env bash
# Test branch only. All dependencies below are public; no deployment settings.
set +x
set -euo pipefail
umask 077
[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_EVENT_NAME:-} == push &&
   ${GITHUB_REPOSITORY:-} == ankitraj6767/Eduverse ]] || exit 64
case ${GITHUB_REF:-} in
  refs/heads/acceptance/signed-admission-lifecycle) (( $# == 0 )) || exit 64; flags=(--include-report-release --include-report-pdf-v1) ;;
  refs/heads/acceptance/active-class-first-report) (( $# == 0 )) || exit 64; flags=(--include-active-report) ;;
  refs/heads/main)
    if [[ ${GITHUB_WORKFLOW_REF:-} == ankitraj6767/Eduverse/.github/workflows/signed-active-report-replacement.yml@refs/heads/main ]]; then
      (( $# == 0 )) && [[ -z ${EDUVERSE_QA_ACTIVE_REPORT_ATTENDANCE+x}${EDUVERSE_QA_ACTIVE_REPORT_HOMEWORK+x}${EDUVERSE_QA_ACTIVE_REPORT_RETAINED_OWN_PDF+x} ]] || exit 64
      cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
      manifest=scripts/lib/live-admission-report-replacement.sha256
      { printf '%s  %s\n' b6d6be75a907d9a27a28357722e3a7f4b5b3f97f6d882ab97d9931fa7978aed8 "$manifest" | sha256sum --check --status -; } &&
        sha256sum --check --status "$manifest" || exit 64
      source scripts/lib/live-admission-report-replacement.sh
      replacement_checkout_guard >/dev/null 2>&1 || exit 64
      flags=(--include-active-report --include-active-report-replacement)
    else
      (( $# == 0 )) && [[ ${RUNNER_ENVIRONMENT:-} == github-hosted && ${GITHUB_WORKFLOW_REF:-} == ankitraj6767/Eduverse/.github/workflows/active-report-retention.yml@refs/heads/main ]] || exit 64
      flags=(--include-active-report --include-active-report-retention)
      case ${EDUVERSE_QA_ACTIVE_REPORT_ATTENDANCE:-0} in
        0) ;;
        1) flags+=(--include-active-report-attendance) ;;
        *) exit 64 ;;
      esac
      case ${EDUVERSE_QA_ACTIVE_REPORT_HOMEWORK:-0} in
        0) ;;
        1) [[ ${EDUVERSE_QA_ACTIVE_REPORT_ATTENDANCE:-0} == 1 ]] || exit 64
           flags+=(--include-active-report-homework) ;;
        *) exit 64 ;;
      esac
      case ${EDUVERSE_QA_ACTIVE_REPORT_RETAINED_OWN_PDF:-0} in
        0) ;;
        1) [[ ${EDUVERSE_QA_ACTIVE_REPORT_ATTENDANCE:-0} == 1 &&
               ${EDUVERSE_QA_ACTIVE_REPORT_HOMEWORK:-0} == 1 ]] || exit 64
           flags+=(--include-active-report-retained-own-pdf) ;;
        *) exit 64 ;;
      esac
    fi
    ;;
  *) exit 64 ;;
esac
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
# Ubuntu's signed package brings both Poppler tools into this disposable job.
# Install no tools or dependencies on any other branch or application host.
if [[ ! -x /usr/bin/pdftotext || ! -x /usr/bin/pdftoppm ]]; then
  if ! timeout -k 5s 150s sudo -n apt-get update >/dev/null 2>&1 ||
     ! timeout -k 5s 150s sudo -n apt-get install --no-install-recommends -y poppler-utils >/dev/null 2>&1; then
    printf '%s\n' 'Signed PDF host preparation: Ubuntu Poppler package unavailable.' >&2
    exit 1
  fi
fi
for binary in /usr/bin/pdftotext /usr/bin/pdftoppm /usr/bin/dpkg-deb; do
  if [[ ! -f $binary || ! -x $binary ]]; then
    printf '%s\n' 'Signed PDF host preparation: required local tool unavailable.' >&2
    exit 1
  fi
done
font_home=$(mktemp -d /tmp/eduverse-host-fonts.XXXXXXXX)
trap 'rm -r -- "$font_home"' EXIT
mkdir -m 700 "$font_home/faces"
font_package="$font_home/fonts-noto-core.deb"
if ! curl --disable --proto '=https' --proto-redir '=https' --fail --silent --show-error --location \
    --max-redirs 2 --max-time 45 --max-filesize 13000000 \
    'https://deb.debian.org/debian/pool/main/f/fonts-noto/fonts-noto-core_20201225-2_all.deb' \
    --output "$font_package" 2>/dev/null; then
  printf '%s\n' 'Signed PDF host preparation: exact public font package unavailable.' >&2
  exit 1
fi
if ! printf '%s  %s\n' 97978d09b68445fcf85342b106cd2e812d7813e3d5626f9884a5f344c3a55973 "$font_package" | sha256sum --check --status -; then
  printf '%s\n' 'Signed PDF host preparation: exact font package digest did not match.' >&2
  exit 1
fi
/usr/bin/dpkg-deb -x "$font_package" "$font_home/package"
for face in NotoSans-Regular.ttf NotoSans-Bold.ttf NotoSansDevanagari-Regular.ttf NotoSansDevanagari-Bold.ttf; do
  from="$font_home/package/usr/share/fonts/truetype/noto/$face"
  test -f "$from"; test ! -L "$from"
  install -m 0400 -- "$from" "$font_home/faces/$face"
done
/usr/bin/python3 -I scripts/lib/synthetic-report-fonts.py "$font_home/faces"
# Warm only the checked-out API's dependencies; the actual signed runner builds
# the same verified source in a separate directory using Maven offline.
if ! timeout -k 5s 6m mvn -B -f apps/api/pom.xml -DskipTests clean package >"$font_home/maven.log" 2>&1; then
  printf '%s\n' 'Signed PDF host preparation: API Maven cache preparation failed.' >&2
  exit 1
fi
EDUVERSE_QA_PDF_FONT_SOURCE="$font_home/faces" \
  bash scripts/test-live.sh --admission-lifecycle "${flags[@]}"
