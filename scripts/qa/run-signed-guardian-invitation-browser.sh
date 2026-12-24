#!/usr/bin/env bash
# Independent, opt-in synthetic signed browser rehearsal. Never source .env.
# No existing canonical runner, report identity, historical pin or fixture is changed.
set +x
set -euo pipefail
umask 077
die(){ printf 'Signed guardian-invitation browser: %s\n' "$*" >&2; exit 1; }
[[ $# == 0 && "${EDUVERSE_GUARDIAN_INVITATION_SIGNED_BROWSER:-}" == 1 ]] || die 'explicit disposable-run approval required.'
[[ $(id -u) != 0 && $(uname -s) == Linux ]] || die 'use an isolated non-root Linux runner.'
for tool in git tar docker java mvn node npm python3 openssl timeout curl; do command -v "$tool" >/dev/null || die 'missing reviewed prerequisite.'; done
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
repo=$PWD
# Bind the approved object to this checkout; never honor replacement refs or
# inherited repository/object overrides.
for variable in ${!GIT_@}; do unset "$variable"; done
export GIT_NO_REPLACE_OBJECTS=1 GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
[[ "$(git rev-parse --show-toplevel)" == "$repo" ]] || die 'unexpected repository root.'
origin=$(git config --local --get remote.origin.url)
[[ "$origin" == 'https://github.com/ankitraj6767/Eduverse' || "$origin" == 'https://github.com/ankitraj6767/Eduverse.git' ]] ||
  die 'exact source repository required.'
head=$(git rev-parse --verify HEAD)
[[ $head =~ ^[a-f0-9]{40}$ && "$head" == "${EDUVERSE_GUARDIAN_INVITATION_APPROVED_SHA:-}" ]] || die 'exact approved commit is required.'
[[ -z $(git status --porcelain --untracked-files=all) ]] || die 'source checkout is not clean.'
[[ "$(git rev-parse --verify "HEAD:compose.yaml")" == '312a36ee55e36eca8a906f0f2109faca4f94a126' ]] || die 'retained fixture or build pin changed.'
[[ "$(git rev-parse --verify "HEAD:infra/postgres/01-role.sh")" == '7057d4cd9ae045bd2fc90935f2c947faa53406ff' ]] || die 'retained fixture or build pin changed.'
[[ "$(git rev-parse --verify "HEAD:infra/keycloak/eduverse-realm.json")" == 'ae9a6e8392c6ffbcb7497e1cd5724ebf74f3de6c' ]] || die 'retained fixture or build pin changed.'
[[ "$(git rev-parse --verify "HEAD:infra/postgres/demo-school.sql")" == 'eae2ef8583510cb0273d23a4aec7910f54b8df32' ]] || die 'retained fixture or build pin changed.'
[[ "$(git rev-parse --verify "HEAD:scripts/lib/live-keycloak-fixtures.py")" == '2686aec0beef4a56a87bfb94913ee068fcb75086' ]] || die 'retained fixture or build pin changed.'
[[ "$(git rev-parse --verify "HEAD:scripts/qa/live-dual-guardian-keycloak.py")" == '279bdb1fd5fe2ce44ef64da37d204e028b59f833' ]] || die 'retained fixture or build pin changed.'
[[ "$(git rev-parse --verify "HEAD:apps/web/package-lock.json")" == '51535a3376f4187ed718784512eb5eb2185b8383' ]] || die 'retained fixture or build pin changed.'
[[ "$(git rev-parse --verify "HEAD:apps/web/lib/signed-browser-launch.ts")" == '0538c3c5e97d4a7d5547a825f833e6acd0bef29a' ]] || die 'retained fixture or build pin changed.'
[[ $(node -p 'process.versions.node.split(".")[0]') == 24 ]] || die 'Node 24 is required.'
java -version 2>&1 | grep -q 'version "21\.' || die 'Java 21 is required.'

# Select only the local Unix Docker endpoint; no SSH/TCP or inherited proxy.
if [[ -n "${DOCKER_HOST:-}" ]]; then docker_host=$DOCKER_HOST
else docker_host=$(docker context inspect --format '{{.Endpoints.docker.Host}}') || die 'Docker context unavailable.'
fi
[[ "$docker_host" = unix:///?* && "$docker_host" != *[[:cntrl:]]* && -S "${docker_host#unix://}" ]] ||
  die 'local Unix Docker socket required.'
tmp=$(mktemp -d /tmp/eduverse-guardian-invitation-browser.XXXXXX)
[[ -d "$tmp" && ! -L "$tmp" ]] || die 'private scratch unavailable.'
pids=()
started=0
project=''
compose=()
cleanup(){
  local result=$? teardown=0
  trap - EXIT INT TERM
  set +e
  for pid in "${pids[@]}"; do kill -TERM "$pid" 2>/dev/null || true; done
  for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null || true; done
  if ((started)); then
    timeout -k 5s 90s "${compose[@]}" down --volumes --remove-orphans >"$tmp/teardown.log" 2>&1 || teardown=1
    local remaining_containers remaining_volumes remaining_networks
    remaining_containers=$(timeout -k 3s 20s "${tool_env[@]}" docker --host "$docker_host" ps -a --filter "label=com.docker.compose.project=$project" --format '{{.Names}}' 2>>"$tmp/teardown.log") || teardown=1
    remaining_volumes=$(timeout -k 3s 20s "${tool_env[@]}" docker --host "$docker_host" volume ls --filter "label=com.docker.compose.project=$project" --format '{{.Name}}' 2>>"$tmp/teardown.log") || teardown=1
    remaining_networks=$(timeout -k 3s 20s "${tool_env[@]}" docker --host "$docker_host" network ls --filter "label=com.docker.compose.project=$project" --format '{{.Name}}' 2>>"$tmp/teardown.log") || teardown=1
    [[ -z "$remaining_containers" && -z "$remaining_volumes" && -z "$remaining_networks" ]] || teardown=1
  fi
  rm -rf -- "$tmp" || teardown=1
  [[ ! -e "$tmp" && ! -L "$tmp" ]] || teardown=1
  if ((teardown)); then printf 'Signed guardian-invitation browser: isolate runner; disposable Compose teardown failed.\n' >&2; exit 1; fi
  if ((result==0)); then printf '%s\n' 'Signed guardian-invitation browser: disposable cleanup passed.'; fi
  exit "$result"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -m 700 "$tmp/home" "$tmp/source" "$tmp/browser-cache"
project="eduverse-guardian-invitation-$(openssl rand -hex 12)"
tool_env=(env -i PATH="$PATH" HOME="$tmp/home" TMPDIR="$tmp" LC_ALL=C
  NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1)
compose=("${tool_env[@]}" docker --host "$docker_host" compose --project-directory "$tmp/source"
  --env-file "$tmp/compose.env" -f "$tmp/source/compose.yaml" -f "$tmp/compose.override.yaml" -p "$project")
engine=$(timeout -k 2s 10s "${tool_env[@]}" docker --host "$docker_host" version --format '{{.Server.Version}}' 2>/dev/null) ||
  die 'local Docker engine unavailable.'
python3 -I - "$engine" <<'PY'
import re, sys
m=re.fullmatch(r'(\d+)\.\d+\.\d+(?:[-+][A-Za-z0-9_.-]+)?',sys.argv[1])
raise SystemExit(0 if m and int(m.group(1))>=28 else 1)
PY
timeout -k 2s 10s "${tool_env[@]}" docker --host "$docker_host" compose version >/dev/null 2>&1 ||
  die 'Docker Compose v2 required.'
# Archive committed source only: no local .env, credentials, worktree edits or cached app artifacts.
git archive --format=tar "$head" | tar --no-same-owner -xf - -C "$tmp/source"
src="$tmp/source"
# Match the pinned canonical local fixture: these two non-secret committed
# sources are read by different container users through exact read-only
# file binds. Under umask 077, non-root tar otherwise extracts them as 0600.
for bind_source in infra/keycloak/eduverse-realm.json infra/postgres/01-role.sh; do
  [[ -f "$src/$bind_source" && ! -L "$src/$bind_source" ]] || die 'expected regular archived bind source.'
  chmod 0444 -- "$src/$bind_source" || die 'could not prepare exact non-secret bind source.'
done
[[ -z $(find "$src" -type f \( -name '.env' -o -name '.env.local' -o -name '.env.production' -o -name '.env.production.local' \) -print -quit) ]] ||
  die 'tracked runtime environment file is not allowed.'
check_port(){
  python3 -I - "$1" <<'PY'
import errno,socket,sys
port=int(sys.argv[1])
with socket.socket(socket.AF_INET,socket.SOCK_STREAM) as s:
    s.bind(('127.0.0.1',port))
try:
    with socket.socket(socket.AF_INET6,socket.SOCK_STREAM) as s:
        s.setsockopt(socket.IPPROTO_IPV6,socket.IPV6_V6ONLY,1)
        s.bind(('::1',port))
except OSError as e:
    if e.errno not in (errno.EAFNOSUPPORT,errno.EADDRNOTAVAIL): raise
PY
}
for port in 5432 8080 8081 3000; do check_port "$port" || die 'isolated loopback port already occupied.'; done
printf '%s\n' 'Signed guardian-invitation browser: building exact archived source.'
cat >"$tmp/settings.xml" <<'XML'
<settings xmlns="http://maven.apache.org/SETTINGS/1.0.0"></settings>
XML
(
 cd "$src"
 timeout -k 5s 8m "${tool_env[@]}" MAVEN_SKIP_RC=1 mvn -B -s "$tmp/settings.xml" -gs "$tmp/settings.xml" \
  -Dmaven.repo.local="$tmp/m2" -Duser.home="$tmp/home" -f apps/api/pom.xml -DskipTests clean package
) >"$tmp/maven.log" 2>&1 || die 'archived API build failed.'
jars=("$src"/apps/api/target/school-api-*.jar)
[[ ${#jars[@]} == 1 && -f "${jars[0]}" ]] || die 'expected one archived API JAR.'
# npm rejects loading the same path as both user and global configuration.
# Use distinct newly created private empty files, never a developer .npmrc.
: >"$tmp/npm-user.conf"
: >"$tmp/npm-global.conf"
(
 cd "$src/apps/web"
 timeout -k 5s 8m "${tool_env[@]}" npm ci --userconfig "$tmp/npm-user.conf" --globalconfig "$tmp/npm-global.conf"
) >"$tmp/web-dependencies.log" 2>&1 || die 'pinned web dependency installation failed.'
(
 cd "$src/apps/web"
 timeout -k 5s 6m "${tool_env[@]}" PLAYWRIGHT_BROWSERS_PATH="$tmp/browser-cache" ./node_modules/.bin/playwright install chromium
) >"$tmp/browser-install.log" 2>&1 || die 'pinned Chromium installation failed.'

# Fresh credentials scoped only to this launch. Never log resolved Compose or browser output.
for name in EDU_MIGRATION_PASSWORD EDU_DB_PASSWORD KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_OIDC_CLIENT_SECRET; do
  printf -v "$name" '%s' "$(openssl rand -hex 32)"
  printf '%s=%s\n' "$name" "${!name}" >>"$tmp/compose.env"
done
for name in EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD EDUVERSE_SMOKE_OPERATOR_PASSWORD \
 EDUVERSE_SMOKE_OWNER_PASSWORD EDUVERSE_SMOKE_CEDAR_GUARDIAN_PASSWORD EDUVERSE_SMOKE_WILLOW_GUARDIAN_PASSWORD; do
  printf -v "$name" '%s' "$(openssl rand -hex 20)"
done
session_key=$(openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n')
# Pass secret values only in child environment, never transient env-command
# argv. These freshly written 0600 files are not developer .env files and
# are parsed as data, not sourced or evaluated.
cat >"$tmp/exec-private.py" <<'PY_ENV'
import os,re,stat,sys
from pathlib import Path
file=Path(sys.argv[1])
safe={"KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD","EDUVERSE_SMOKE_PASSWORD","EDUVERSE_SMOKE_INVITE_PASSWORD",
 "EDUVERSE_SMOKE_OPERATOR_PASSWORD","EDUVERSE_SMOKE_OWNER_PASSWORD","EDUVERSE_SMOKE_CEDAR_GUARDIAN_PASSWORD","EDUVERSE_SMOKE_WILLOW_GUARDIAN_PASSWORD",
 "EDU_DB_URL","EDU_DB_USER","EDU_MIGRATION_USER","EDU_DB_PASSWORD","EDU_MIGRATION_PASSWORD","EDU_OIDC_ISSUER",
 "EDU_PLATFORM_PROVISIONER_SUBJECTS","EDU_HTTP_BIND","SERVER_PORT","SPRING_CONFIG_LOCATION","NEXT_TELEMETRY_DISABLED",
 "EDUVERSE_WEB_ORIGIN","EDUVERSE_API_ORIGIN","EDUVERSE_ALLOW_LOCAL_HTTP","EDUVERSE_OIDC_ISSUER","EDUVERSE_OIDC_CLIENT_ID",
 "EDUVERSE_OIDC_CLIENT_SECRET","EDUVERSE_SESSION_KEY","PLAYWRIGHT_BROWSERS_PATH","EDUVERSE_GUARDIAN_INVITATION_SIGNED_BROWSER"}
st=file.lstat()
if not stat.S_ISREG(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o077 or st.st_size>16384:
    raise SystemExit("Invalid private environment file")
env=dict(os.environ)
seen=set()
for line in file.read_text(encoding="ascii").splitlines():
    key,sep,value=line.partition("=")
    if not sep or key not in safe or key in seen or not re.fullmatch(r"[\x20-\x7e]*",value):
        raise SystemExit("Invalid private environment field")
    seen.add(key);env[key]=value
os.execvpe(sys.argv[2],sys.argv[2:],env)
PY_ENV
for name in KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD \
 EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD; do
  printf '%s=%s\n' "$name" "${!name}" >>"$tmp/identity.env"
done
printf '%s=%s\n' KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD "$KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD" \
 EDUVERSE_SMOKE_CEDAR_GUARDIAN_PASSWORD "$EDUVERSE_SMOKE_CEDAR_GUARDIAN_PASSWORD" \
 EDUVERSE_SMOKE_WILLOW_GUARDIAN_PASSWORD "$EDUVERSE_SMOKE_WILLOW_GUARDIAN_PASSWORD" >"$tmp/guardian.env"
cat >"$tmp/api.env" <<ENV
EDU_DB_URL=jdbc:postgresql://127.0.0.1:5432/eduverse
EDU_DB_USER=edu_app
EDU_MIGRATION_USER=edu_migrate
EDU_DB_PASSWORD=$EDU_DB_PASSWORD
EDU_MIGRATION_PASSWORD=$EDU_MIGRATION_PASSWORD
EDU_OIDC_ISSUER=http://localhost:8081/realms/eduverse
EDU_PLATFORM_PROVISIONER_SUBJECTS=
EDU_HTTP_BIND=127.0.0.1
SERVER_PORT=8080
SPRING_CONFIG_LOCATION=classpath:/application.yml
ENV
cat >"$tmp/web.env" <<ENV
NEXT_TELEMETRY_DISABLED=1
EDUVERSE_WEB_ORIGIN=http://localhost:3000
EDUVERSE_API_ORIGIN=http://localhost:8080
EDUVERSE_ALLOW_LOCAL_HTTP=1
EDUVERSE_OIDC_ISSUER=http://localhost:8081/realms/eduverse
EDUVERSE_OIDC_CLIENT_ID=eduverse-web
EDUVERSE_OIDC_CLIENT_SECRET=$EDUVERSE_OIDC_CLIENT_SECRET
EDUVERSE_SESSION_KEY=$session_key
ENV
cat >"$tmp/browser.env" <<ENV
PLAYWRIGHT_BROWSERS_PATH=$tmp/browser-cache
EDUVERSE_GUARDIAN_INVITATION_SIGNED_BROWSER=1
EDUVERSE_SMOKE_PASSWORD=$EDUVERSE_SMOKE_PASSWORD
EDUVERSE_SMOKE_OPERATOR_PASSWORD=$EDUVERSE_SMOKE_OPERATOR_PASSWORD
EDUVERSE_SMOKE_CEDAR_GUARDIAN_PASSWORD=$EDUVERSE_SMOKE_CEDAR_GUARDIAN_PASSWORD
EDUVERSE_SMOKE_WILLOW_GUARDIAN_PASSWORD=$EDUVERSE_SMOKE_WILLOW_GUARDIAN_PASSWORD
ENV
private_exec=("${tool_env[@]}" python3 -I "$tmp/exec-private.py")

cat >"$tmp/compose.override.yaml" <<'YAML'
services:
  keycloak:
    environment:
      KC_HOSTNAME: http://localhost:8081
YAML
timeout -k 5s 30s "${compose[@]}" config --format json >"$tmp/resolved.json" 2>"$tmp/compose-config.log" ||
  die 'could not resolve private Compose configuration.'
python3 -I - "$tmp/resolved.json" "$src" "$project" <<'PY'
import json,sys
from pathlib import Path
cfg=json.loads(Path(sys.argv[1]).read_text())
expected={'postgres':('postgres:17.12',5432,5432,'database','/var/lib/postgresql/data',
            'infra/postgres/01-role.sh','/docker-entrypoint-initdb.d/01-role.sh'),
          'keycloak':('quay.io/keycloak/keycloak:26.8.2',8081,8080,'keycloak','/opt/keycloak/data',
            'infra/keycloak/eduverse-realm.json','/opt/keycloak/data/import/eduverse-realm.json')}
if cfg.get('name')!=sys.argv[3] or set(cfg['services'])!=set(expected):raise SystemExit(1)
for name,(image,port,target,volume,vol_target,source,bind_target) in expected.items():
    service=cfg['services'][name]
    ports=service.get('ports',[])
    if service.get('image')!=image or len(ports)!=1:raise SystemExit(1)
    p=ports[0]
    if p.get('host_ip')!='127.0.0.1' or int(p['published'])!=port or int(p['target'])!=target or p.get('protocol','tcp')!='tcp':raise SystemExit(1)
    if any(service.get(k) for k in ('privileged','network_mode','devices','cap_add','container_name','build')):raise SystemExit(1)
    mounts=service.get('volumes',[])
    if len(mounts)!=2:raise SystemExit(1)
    if not any(x.get('type')=='volume' and x.get('source')==volume and x.get('target')==vol_target for x in mounts):raise SystemExit(1)
    if not any(x.get('type')=='bind' and Path(x['source']).resolve()==Path(sys.argv[2],source).resolve()
       and x.get('target')==bind_target and x.get('read_only') is True for x in mounts):raise SystemExit(1)
    definition=cfg['volumes'][volume]
    if definition.get('name')!=sys.argv[3]+'_'+volume or definition.get('external'):raise SystemExit(1)
PY
for port in 5432 8081; do check_port "$port" || die 'synthetic service port occupied.'; done
started=1
timeout -k 5s 4m "${compose[@]}" up -d >"$tmp/compose.log" 2>&1 || die 'disposable services failed to start.'
ready(){
  local phase=$1 url=$2 pid=$3 seconds=$4
  local deadline=$((SECONDS+seconds)) code rc status=not-ready
  # The callers use fixed loopback paths and these closed diagnostic labels.
  case "$phase" in Keycloak|API|Public-fixture|Web) ;; *) die 'unexpected readiness phase.' ;; esac
  printf 'Signed guardian-invitation browser: checking %s readiness.\n' "$phase"
  while ((SECONDS < deadline)); do
    if [[ -n $pid ]] && ! kill -0 "$pid" 2>/dev/null; then die "$phase exited during startup."; fi
    # Match canonical signed local probe: no curlrc/proxy and IPv4 only.
    # Accept exact 200, never redirect; keep only a safe fixed status category.
    if code=$(curl --disable -4 --noproxy '*' --max-time 2 --silent --output /dev/null --write-out '%{http_code}' -- "$url" 2>/dev/null); then
      if [[ "$code" == 200 ]]; then printf 'Signed guardian-invitation browser: %s ready.\n' "$phase"; return 0; fi
      if [[ "$code" =~ ^[1-5][0-9][0-9]$ ]]; then status="HTTP-$code"; else status=invalid-http-status; fi
    else
      rc=$?
      case "$rc" in
        7) status=connection-refused ;;
        28) status=probe-timeout ;;
        *) status=transport-error ;;
      esac
    fi
    sleep 1
  done
  die "$phase did not become ready ($status)."
}
ready Keycloak 'http://127.0.0.1:8081/realms/eduverse/.well-known/openid-configuration' '' 180
# Reuse the unchanged identity-only branch: actual realm-signing service,
# not the ordinary browser matrix's generated JWTs or extra signing key.
identities=$(
 "${private_exec[@]}" "$tmp/identity.env" timeout -k 5s 90s python3 -I "$src/scripts/lib/live-keycloak-fixtures.py" "$tmp/unused-jwt.json" --family-exam-revision
) 2>"$tmp/identities.log" || die 'synthetic realm users unavailable.'
read -r registrar willow extra <<<"$identities"
uuid='^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
[[ "$registrar" =~ $uuid && "$willow" =~ $uuid && "$registrar" != "$willow" && -z "$extra" && ! -e "$tmp/unused-jwt.json" ]] ||
  die 'identity-only fixture did not return exact distinct subjects.'
guardian_identities=$(
 "${private_exec[@]}" "$tmp/guardian.env" timeout -k 3s 60s python3 -I "$src/scripts/qa/live-dual-guardian-keycloak.py"
) 2>"$tmp/guardian-keycloak.log" || die 'two verified synthetic guardians unavailable.'
read -r cedar_guardian willow_guardian extra <<<"$guardian_identities"
[[ "$cedar_guardian" =~ $uuid && "$willow_guardian" =~ $uuid && -z "$extra" &&
 "$cedar_guardian" != "$willow_guardian" && "$cedar_guardian" != "$registrar" &&
 "$willow_guardian" != "$registrar" && "$cedar_guardian" != "$willow" &&
 "$willow_guardian" != "$willow" && "$guardian_identities" == "$cedar_guardian $willow_guardian" ]] || die 'expected two distinct new guardian subjects.'
check_port 8080 || die 'API port occupied.'
(
 cd "$tmp"
 exec "${private_exec[@]}" "$tmp/api.env" timeout -k 5s 15m java -Djava.io.tmpdir="$tmp" -jar "${jars[0]}"
) >"$tmp/api.log" 2>&1 &
api_pid=$!;pids+=("$api_pid")
ready API 'http://127.0.0.1:8080/actuator/health' "$api_pid" 120
seed(){
 timeout -k 5s 45s "${compose[@]}" exec -T postgres sh -c \
  'PGPASSWORD="$POSTGRES_PASSWORD" exec psql -X -qAt --host 127.0.0.1 --username edu_migrate --dbname eduverse -v ON_ERROR_STOP=1 "$@"' \
  sh -v "registrar_subject=$registrar" -v "willow_staff_subject=$willow" -v "cedar_guardian_subject=$cedar_guardian" -v "willow_guardian_subject=$willow_guardian"
}
seed <"$src/infra/postgres/demo-school.sql" >"$tmp/seed.log" 2>&1 || die 'base synthetic seed refused.'
seed <"$src/infra/postgres/live-guardian-invitation-browser.sql" >>"$tmp/seed.log" 2>&1 || die 'private guardian-invitation fixture refused.'
ready Public-fixture 'http://127.0.0.1:8080/api/v1/public/schools/cedar-school' "$api_pid" 120
(
 cd "$src/apps/web"
 "${private_exec[@]}" "$tmp/web.env" timeout -k 5s 7m npm run build
) >"$tmp/web-build.log" 2>&1 || die 'production web build failed.'
check_port 3000 || die 'web port occupied.'
(
 cd "$src/apps/web"
 exec "${private_exec[@]}" "$tmp/web.env" timeout -k 5s 10m ./node_modules/.bin/next start --hostname 127.0.0.1 --port 3000
) >"$tmp/web.log" 2>&1 &
web_pid=$!;pids+=("$web_pid")
ready Web 'http://localhost:3000/schools/cedar-school' "$web_pid" 120
printf '%s\n' 'Signed guardian-invitation browser: running the isolated real Keycloak browser case.'
(
 cd "$src/apps/web"
 "${private_exec[@]}" "$tmp/browser.env" timeout -k 5s 5m ./node_modules/.bin/playwright test --config=playwright.guardian-invitation-live.config.ts \
  --workers=1 --reporter=json --trace=off --output="$tmp/browser-results"
) >"$tmp/browser.json" 2>"$tmp/browser.log" || die 'signed browser case failed; no result claimed.'
python3 -I - "$tmp/browser.json" <<'PY'
import json,sys
from pathlib import Path
p=Path(sys.argv[1])
if not 0<p.stat().st_size<=8*1024*1024:raise SystemExit(1)
def unique(items):
    d={}
    for k,v in items:
        if k in d:raise ValueError('duplicate report field')
        d[k]=v
    return d
r=json.loads(p.read_bytes(),object_pairs_hook=unique)
stats=r['stats']
if any(stats[k]!=v for k,v in {'expected':1,'unexpected':0,'flaky':0,'skipped':0}.items()):raise SystemExit(1)
suites=r['suites']
if len(suites)!=1 or suites[0].get('file')!='guardian-invitation.spec.ts' or suites[0].get('suites',[]):raise SystemExit(1)
specs=suites[0]['specs']
if len(specs)!=1 or specs[0].get('title')!="one genuine guardian establishes two child links by verified invitations and cannot reopen a revoked link":raise SystemExit(1)
tests=specs[0]['tests']
if len(tests)!=1 or tests[0].get('status')!='expected' or tests[0].get('expectedStatus')!='passed':raise SystemExit(1)
attempts=tests[0]['results']
if len(attempts)!=1 or attempts[0].get('status')!='passed' or attempts[0].get('retry')!=0:raise SystemExit(1)
projects=r['config']['projects']
if len(projects)!=1 or projects[0].get('retries')!=0 or projects[0].get('repeatEach')!=1:raise SystemExit(1)
print('Signed guardian-invitation browser: exact one case passed, zero skipped/flaky.')
PY
audit=$(seed <"$src/infra/postgres/live-guardian-invitation-browser-owner.sql" 2>"$tmp/audit.log") ||
  die 'owner comparison failed.'
[[ "$audit" == passed ]] || die 'owner comparison did not establish exact invitation, link, membership and audit state.'
printf 'Signed guardian-invitation browser: owner comparison passed for exact commit %s.\n' "$head"
