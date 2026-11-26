#!/usr/bin/env bash
# Disposable local acceptance only. Never source a developer or deployment .env file.
set +x
set -euo pipefail
umask 077

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
repo=$PWD
web=$repo/apps/web
die() { printf 'Live acceptance: %s\n' "$*" >&2; exit 1; }
usage() { printf '%s\n' 'Usage: bash scripts/test-live.sh [--library]' \
  '  No option: run the four default live acceptance scenarios.' \
  '  --library: run the standalone synthetic checkout, history, and return gate.'; }
mode=canonical
if (($#)); then
  [[ $# == 1 ]] || { usage >&2; die 'pass at most one option.'; }
  case $1 in
    --library) mode=library ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die 'unsupported option.' ;;
  esac
fi

for tool in docker java mvn npm node python3 openssl timeout curl; do
  command -v "$tool" >/dev/null || die "missing prerequisite: $tool"
done
docker compose version >/dev/null || die 'Docker Compose v2 is required.'
# Refuse remote Docker contexts: the stack and its bind mounts belong on this machine.
if [[ -n ${DOCKER_HOST:-} && -z ${DOCKER_CONTEXT:-} ]]; then
  docker_host=$DOCKER_HOST
else
  docker_host=$(docker context inspect --format '{{.Endpoints.docker.Host}}') || die 'could not inspect Docker context.'
fi
[[ $docker_host = unix://* ]] || die 'a local Docker Unix socket is required.'
[[ -x $web/node_modules/.bin/next && -x $web/node_modules/.bin/playwright ]] || die 'run npm ci in apps/web first.'
for file in .env .env.local .env.development .env.development.local; do
  [[ ! -e $web/$file && ! -L $web/$file ]] || die "move apps/web/$file aside; this test must not load local application settings."
done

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
check_ports 3000 5432 8080 8081

project="eduverse-live-$(openssl rand -hex 12)"
tmp=$(mktemp -d)
started=0
pids=()
compose=(env -u DOCKER_CONTEXT -u DOCKER_HOST docker --host "$docker_host" compose
  --project-name "$project" --project-directory "$repo" --env-file "$tmp/compose.env"
  -f "$repo/compose.yaml" -f "$tmp/compose.override.yaml")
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
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

printf 'Building the API test artifact.\n'
timeout -k 5s 6m mvn -B -f apps/api/pom.xml -DskipTests clean package
artifacts=("$repo"/apps/api/target/school-api-*.jar)
[[ ${#artifacts[@]} = 1 && -f ${artifacts[0]} ]] || die 'expected one runnable school-api JAR.'

# All credentials are random for this exact run. Compose and services get only the
# values they need. Do not print application/Browser logs: they can contain tokens.
unset EDU_MIGRATION_PASSWORD EDU_DB_PASSWORD KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_OIDC_CLIENT_SECRET
for key in EDU_MIGRATION_PASSWORD EDU_DB_PASSWORD KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_OIDC_CLIENT_SECRET; do
  printf -v "$key" '%s' "$(openssl rand -hex 32)"
  printf '%s=%s\n' "$key" "${!key}" >> "$tmp/compose.env"
done
cat >"$tmp/compose.override.yaml" <<'YAML'
services:
  keycloak:
    environment:
      KC_HOSTNAME: http://localhost:8081
YAML
for key in EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD; do
  printf -v "$key" '%s' "$(openssl rand -hex 20)"
done
db_password=$EDU_DB_PASSWORD
migration_password=$EDU_MIGRATION_PASSWORD
oidc_secret=$EDUVERSE_OIDC_CLIENT_SECRET
unset HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy NODE_USE_ENV_PROXY
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
session_key=$(openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n')

printf 'Starting disposable PostgreSQL and Keycloak.\n'
started=1
timeout -k 5s 4m "${compose[@]}" up --detach --wait --wait-timeout 120 >"$tmp/compose.log" 2>&1 ||
  die 'could not start the isolated PostgreSQL/Keycloak Compose project.'
ready() {
  local label=$1 url=$2 pid=${3:-} seconds=${4:-120}
  local deadline=$((SECONDS + seconds))
  while ((SECONDS < deadline)); do
    if [[ -n $pid ]] && ! kill -0 "$pid" 2>/dev/null; then die "$label exited during startup."; fi
    if curl -4 --noproxy '*' --max-time 2 --fail --silent --output /dev/null -- "$url"; then return; fi
    sleep 1
  done
  die "$label did not become ready."
}
ready Keycloak 'http://localhost:8081/realms/eduverse/.well-known/openid-configuration' '' 180

if ! identities=$(export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD \
  EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
  timeout -k 5s 2m python3 scripts/lib/live-keycloak-fixtures.py "$tmp/jwt-fixtures.json" 2>"$tmp/keycloak-setup.log"
); then die 'could not provision disposable Keycloak accounts or the JWT fixture.'; fi
read -r registrar operator willow_registrar <<< "$identities"

printf 'Migrating PostgreSQL and loading synthetic school fixtures.\n'
check_ports 8080
(
  # Shell environment assignments (not argv) keep credentials out of process listings.
  unset "${!SPRING_@}" "${!EDU_@}" "${!EDUVERSE_@}" "${!SERVER_@}" JDK_JAVA_OPTIONS JAVA_TOOL_OPTIONS _JAVA_OPTIONS
  export EDU_DB_URL=jdbc:postgresql://127.0.0.1:5432/eduverse EDU_DB_USER=edu_app
  export EDU_MIGRATION_USER=edu_migrate EDU_DB_PASSWORD=$db_password EDU_MIGRATION_PASSWORD=$migration_password
  export EDU_OIDC_ISSUER=http://localhost:8081/realms/eduverse EDU_PLATFORM_PROVISIONER_SUBJECTS=$operator
  export EDU_HTTP_BIND=127.0.0.1 SERVER_PORT=8080
  export SPRING_CONFIG_LOCATION=classpath:/application.yml
  cd "$tmp"
  exec timeout -k 5s 15m java -Djava.io.tmpdir="$tmp" -jar "${artifacts[0]}"
) >"$tmp/api.log" 2>&1 &
api_pid=$!
pids+=("$api_pid")
ready API 'http://localhost:8080/actuator/health' "$api_pid"
seed() {
  timeout -k 5s 45s "${compose[@]}" exec -T postgres \
    sh -c 'PGPASSWORD="$POSTGRES_PASSWORD" exec psql -X -qAt --host 127.0.0.1 --username edu_migrate --dbname eduverse -v ON_ERROR_STOP=1 "$@"' sh \
    -v "registrar_subject=$registrar" "$@"
}
seed < infra/postgres/demo-school.sql >"$tmp/seed.log" 2>&1 || die 'could not load the synthetic school fixture.'
if [[ $mode == canonical ]]; then
  { seed < infra/postgres/demo-academic-access.sql &&
    seed -v "willow_subject=$willow_registrar" < infra/postgres/live-auth-matrix.sql; } \
    >>"$tmp/seed.log" 2>&1 || die 'could not load the synthetic academic and JWT fixtures.'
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
  uuid='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  [[ $library_registrar == "$registrar" && $reviewer =~ $uuid && $publisher =~ $uuid &&
    $guardian =~ $uuid && $student =~ $uuid && -z $extra ]] || die 'invalid synthetic library identity fixture.'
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
  unset EDUVERSE_SMOKE_LIBRARY_FIXTURE EDUVERSE_SMOKE_JWT_FIXTURE
  export EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD TMPDIR=$tmp
  if [[ $mode == library ]]; then
    export EDUVERSE_SMOKE_LIBRARY_STUDENT_PASSWORD=$library_student_password
    export EDUVERSE_SMOKE_LIBRARY_FIXTURE=$tmp/library-fixtures.json
    exec timeout -k 5s 4m ./node_modules/.bin/playwright test \
      --config=playwright.library.config.ts --workers=1 --reporter=json --trace=off --output="$tmp/playwright"
  fi
  export EDUVERSE_SMOKE_ACADEMICS=1 EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD
  export EDUVERSE_SMOKE_JWT_FIXTURE=$tmp/jwt-fixtures.json
  exec timeout -k 5s 8m npm run --silent test:live -- --reporter=json --trace=off --timeout=90000 --output="$tmp/playwright"
) >"$tmp/playwright.json" 2>"$tmp/playwright.log" &
test_pid=$!
pids+=("$test_pid")
wait "$test_pid" || test_status=$?
# Show safe counts only; errors can embed invitation codes/login form values.
report_status=0
python3 - "$tmp/playwright.json" "$minimum_cases" 2>/dev/null <<'PY' || report_status=$?
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as file:
        stats = json.load(file)["stats"]
    passed, failed, skipped, flaky = (
        int(stats[key]) for key in ("expected", "unexpected", "skipped", "flaky")
    )
except (OSError, TypeError, ValueError, KeyError):
    sys.exit(2)
print(f"Live Playwright: {passed} passed, {failed} failed, {skipped} skipped, {flaky} flaky.")
# Do not report green if an optional fixture unexpectedly skipped its coverage.
sys.exit(0 if passed >= int(sys.argv[2]) and not (failed or skipped or flaky) else 1)
PY
((report_status != 2)) || die 'no complete Playwright report; check Chromium installation and the browser timeout.'
if ! audit_state=$(seed < "$audit_path" 2>"$tmp/auth-audit.log"); then
  die 'could not verify the isolation audit.'
fi
[[ $audit_state = unchanged ]] || die 'denied requests changed a protected fixture or appended an unexpected audit event.'
((report_status == 0 && test_status == 0)) || die 'browser acceptance did not pass completely.'
