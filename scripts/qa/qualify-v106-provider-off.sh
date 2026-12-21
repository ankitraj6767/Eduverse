#!/usr/bin/env bash
# Disposable verification only; no source checkout, main API database, or provider writes.
set -Eeuo pipefail
export LC_ALL=C
umask 077

die() { printf 'Native V106 fixture: %s\n' "$1" >&2; exit 1; }
source_commit=e9c1540c81c999ed6b8407655049fd7afa1b4bde
api=a0cb11b744129e2f7ea037bfc26ab6be863f56f7
pre=92e75ada839a16056e4dc7818eeb18c427eea225
post=a14b699de3b4171bd4feddf78ef13260b2a8df7a
patch_sha=09e0d7bc20a8718eb95a1e33ac59d2e639d9683d42ffed2919c4841c413e5dde
rel=apps/api/src/test/java/com/eduverse/ReportCardAvailabilityTest.java
test_name=onlyAnExplicitSyntheticObserverReceivesTheCommittedGuardianFixture
id=${EDUVERSE_QA_PG_SERVICE_ID:-}
sha=${GITHUB_SHA:-}
[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_JOB:-} == postgres-integration &&
   ${RUNNER_ENVIRONMENT:-} == github-hosted &&
   ${GITHUB_REPOSITORY:-} == ankitraj6767/Eduverse && ${GITHUB_EVENT_NAME:-} == push &&
   ${GITHUB_REF:-} == refs/heads/main && $id =~ ^[a-f0-9]{64}$ && $sha =~ ^[a-f0-9]{40}$ ]] ||
  die 'not the ordinary hosted disposable API job.'
[[ -d ${RUNNER_TEMP:-} && -d ${GITHUB_WORKSPACE:-} && -x ${JAVA_HOME:-}/bin/java &&
   -d ${HOME:-} ]] || die 'hosted scratch or Java is unavailable.'
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
[[ $repo == "$(cd -- "$GITHUB_WORKSPACE" && pwd -P)" ]] || die 'not the checked-out workflow source.'
git_local=(env -i PATH=/usr/bin:/bin LC_ALL=C HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1
  GIT_CONFIG_GLOBAL=/dev/null GIT_NO_LAZY_FETCH=1 GIT_NO_REPLACE_OBJECTS=1
  GIT_TERMINAL_PROMPT=0 git -c protocol.allow=never)
[[ $("${git_local[@]}" -C "$repo" rev-parse --verify HEAD) == "$sha" ]] ||
  die 'the event does not match the checked-out workflow source.'
# The current main branch can change independently of the historical synthetic
# fixture. Only the pinned history checkout supplies API bytes. The overlay is
# read from the event commit and must still match the separately sealed hash.
source_repo=$repo/.eduverse-v106-source
[[ -d $source_repo && ! -L $source_repo &&
   $("${git_local[@]}" -C "$source_repo" rev-parse --show-toplevel) == "$source_repo" &&
   $("${git_local[@]}" -C "$source_repo" rev-parse --verify HEAD) == "$source_commit" &&
   $("${git_local[@]}" -C "$source_repo" rev-parse --verify "$source_commit:apps/api") == "$api" &&
   $("${git_local[@]}" -C "$source_repo" rev-parse --verify "$source_commit:$rel") == "$pre" ]] ||
  die 'the approved guardian witness checkout, API tree or test preimage does not match.'

docker_cmd=(timeout 20s docker --host unix:///var/run/docker.sock)
identity=$("${docker_cmd[@]}" container inspect --format '{{.Id}}/{{.Config.Image}}/{{.State.Running}}' "$id") ||
  die 'cannot identify the hosted PostgreSQL service.'
[[ $identity == "$id/postgres:17.12/true" ]] || die 'unexpected PostgreSQL service.'
ports=$("${docker_cmd[@]}" port "$id" 5432/tcp) || die 'cannot identify the PostgreSQL service port.'
grep -qxE '(127\.0\.0\.1|0\.0\.0\.0):5432' <<<"$ports" || die 'unexpected hosted loopback port mapping.'
psql=("${docker_cmd[@]}" exec -i "$id" psql --no-password --host=/var/run/postgresql
  --username=edu_migrate --no-psqlrc --quiet --tuples-only --no-align --set=ON_ERROR_STOP=1)
if ! identity=$("${psql[@]}" --dbname=eduverse_test --command="
select current_database() || '/' || session_user || '/' || current_setting('server_version_num') || '/' ||
       case when exists (select from public.flyway_schema_history where success and version = '106')
         and exists (select from pg_roles where rolname='edu_app' and rolcanlogin and not rolsuper and not rolbypassrls)
       then 'prepared' else 'missing' end"); then
  die 'cannot attest the existing native QA schema and least-privilege application role.'
fi
[[ $identity == 'eduverse_test/edu_migrate/170012/prepared' ]] || die 'unexpected native QA schema or role.'

scratch=$(mktemp -d "$RUNNER_TEMP/eduverse-v106-qa.XXXXXXXX") || die 'cannot create source scratch.'
created=0
finish() {
  local result=$?
  trap - EXIT
  if ((created)) && ! "${psql[@]}" --dbname=postgres --command='drop database eduverse_v106_fixture' >/dev/null; then
    printf '%s\n' 'Native V106 fixture: disposable database cleanup failed.' >&2
    result=1
  fi
  if ! rm -rf -- "$scratch"; then
    printf '%s\n' 'Native V106 fixture: scratch cleanup failed.' >&2
    result=1
  fi
  exit "$result"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM

# SHA pins refer only to existing local Git objects; archive cannot fetch objects.
# This 3.2 MB API tree consists of ordinary files/dirs, not symlinks/submodules.
mkdir -p "$scratch/apps/api"
(ulimit -f 8192; "${git_local[@]}" -C "$source_repo" archive --format=tar "$api" > "$scratch/api.tar")
tar -xf "$scratch/api.tar" --no-same-owner --no-same-permissions -C "$scratch/apps/api"
(ulimit -f 64; "${git_local[@]}" -C "$repo" show "$sha:scripts/qa/v106-provider-off-fixture.patch" > "$scratch/fixture.patch")
[[ $(sha256sum "$scratch/fixture.patch" | cut -d' ' -f1) == "$patch_sha" &&
   $("${git_local[@]}" hash-object --no-filters "$scratch/$rel") == "$pre" ]] ||
  die 'the sealed overlay or extracted test preimage does not match.'
(
  cd -- "$scratch"
  "${git_local[@]}" apply --check --whitespace=error fixture.patch
  "${git_local[@]}" apply --whitespace=error fixture.patch
)
[[ $("${git_local[@]}" hash-object --no-filters "$scratch/$rel") == "$post" ]] ||
  die 'the synthetic test postimage does not match.'

# Do not reuse the populated ordinary test DB or clone its data/grants.
"${psql[@]}" --dbname=postgres --command='create database eduverse_v106_fixture template template0' >/dev/null ||
  die 'cannot create a fresh V106 fixture database.'
created=1
"${psql[@]}" --dbname=postgres --command='revoke connect on database eduverse_v106_fixture from public; grant connect on database eduverse_v106_fixture to edu_app' >/dev/null ||
  die 'cannot restrict fixture database connections.'
# Attest the fresh database before Flyway, with no data from the native base DB.
if ! fixture_scope=$("${psql[@]}" --dbname=eduverse_v106_fixture --command="
select current_database() || '/' || session_user || '/' ||
       case when to_regclass('public.flyway_schema_history') is null
         and has_schema_privilege(session_user,'public','CREATE')
         and has_schema_privilege(session_user,'public','USAGE')
         and has_database_privilege('edu_app',current_database(),'CONNECT')
         and has_schema_privilege('edu_app','public','USAGE')
         and not has_schema_privilege('edu_app','public','CREATE')
       then 'blank-restricted' else 'unexpected' end"); then
  die 'cannot attest dedicated database and migration/application privileges.'
fi
[[ $fixture_scope == 'eduverse_v106_fixture/edu_migrate/blank-restricted' ]] ||
  die 'the dedicated database is not blank or its roles cannot proceed safely.'
(
  cd -- "$scratch"
  # These literal credentials are the existing workflow's synthetic service settings.
  # A clean child environment avoids inherited application/provider/database settings.
  timeout --kill-after=15s 300s env -i PATH="$PATH" HOME="$HOME" JAVA_HOME="$JAVA_HOME" LC_ALL=C \
    EDU_RUN_PG_TESTS=true EDU_DB_URL='jdbc:postgresql://127.0.0.1:5432/eduverse_v106_fixture' \
    EDU_DB_USER=edu_app EDU_DB_PASSWORD=local-ci-app \
    EDU_MIGRATION_USER=edu_migrate EDU_MIGRATION_PASSWORD=local-ci-only \
    EDU_OIDC_ISSUER='http://127.0.0.1:8081/realms/eduverse' \
    EDU_REPORT_PDF_FONT_DIR=/usr/share/fonts/truetype/noto \
    mvn -o -B -f apps/api/pom.xml -Dtest=ReportCardAvailabilityTest -Dsurefire.failIfNoSpecifiedTests=true test
) || die 'focused offline Maven or synthetic PostgreSQL test failed.'
python3 - "$scratch/apps/api/target/surefire-reports/TEST-com.eduverse.ReportCardAvailabilityTest.xml" "$test_name" <<'PY'
import sys
from pathlib import Path
from xml.etree import ElementTree

path = Path(sys.argv[1])
if not path.is_file() or path.stat().st_size > 2_000_000:
    raise SystemExit("Native V106 fixture: expected bounded Surefire report absent.")
suite = ElementTree.parse(path).getroot()
cases = suite.findall("testcase")
if (
    suite.tag != "testsuite"
    or suite.get("name") != "com.eduverse.ReportCardAvailabilityTest"
    or suite.get("tests") != "7"
    or any(suite.get(key) != "0" for key in ("errors", "failures", "skipped"))
    or len(cases) != 7
    or any(any(child.tag in {"error", "failure", "skipped"} for child in case) for case in cases)
    or sum(case.get("name") == sys.argv[2] for case in cases) != 1
):
    raise SystemExit("Native V106 fixture: exact new and prior tests did not all pass.")
PY
"${psql[@]}" --dbname=postgres --command='drop database eduverse_v106_fixture' >/dev/null ||
  die 'cannot remove the synthetic fixture database.'
created=0
printf '%s\n' 'Native V106 fixture: exact synthetic observer plus six existing tests passed; database removed.'
