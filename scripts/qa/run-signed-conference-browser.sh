#!/usr/bin/env bash
# Independent, opt-in synthetic signed browser rehearsal. Never source .env.
# No existing canonical runner, report identity, historical pin or fixture is changed.
set +x
set -euo pipefail
umask 077
die(){ printf 'Signed conference browser: %s\n' "$*" >&2; exit 1; }
[[ $# == 0 && "${EDUVERSE_CONFERENCE_SIGNED_BROWSER:-}" == 1 ]] || die 'explicit disposable-run approval required.'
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
[[ $head =~ ^[a-f0-9]{40}$ && "$head" == "${EDUVERSE_CONFERENCE_APPROVED_SHA:-}" ]] || die 'exact approved commit is required.'
[[ -z $(git status --porcelain --untracked-files=all) ]] || die 'source checkout is not clean.'
[[ $(node -p 'process.versions.node.split(".")[0]') == 24 ]] || die 'Node 24 is required.'
java -version 2>&1 | grep -q 'version "21\.' || die 'Java 21 is required.'

# Select only the local Unix Docker endpoint; no SSH/TCP or inherited proxy.
if [[ -n "${DOCKER_HOST:-}" ]]; then docker_host=$DOCKER_HOST
else docker_host=$(docker context inspect --format '{{.Endpoints.docker.Host}}') || die 'Docker context unavailable.'
fi
[[ "$docker_host" = unix:///?* && "$docker_host" != *[[:cntrl:]]* && -S "${docker_host#unix://}" ]] ||
  die 'local Unix Docker socket required.'
tmp=$(mktemp -d /tmp/eduverse-conference-browser.XXXXXX)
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
  fi
  rm -rf -- "$tmp" || teardown=1
  [[ ! -e "$tmp" && ! -L "$tmp" ]] || teardown=1
  if ((teardown)); then printf 'Signed conference browser: disposable teardown failed; isolate runner.\n' >&2; exit 1; fi
  if ((result==0)); then printf '%s\n' 'Signed conference browser: disposable services and private inputs removed.'; fi
  exit "$result"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -m 700 "$tmp/home" "$tmp/source" "$tmp/browser-cache"
project="eduverse-conference-$(openssl rand -hex 12)"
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
printf '%s\n' 'Signed conference browser: building exact archived source.'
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
 EDUVERSE_SMOKE_OWNER_PASSWORD; do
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
 "EDUVERSE_SMOKE_OPERATOR_PASSWORD","EDUVERSE_SMOKE_OWNER_PASSWORD",
 "EDU_DB_URL","EDU_DB_USER","EDU_MIGRATION_USER","EDU_DB_PASSWORD","EDU_MIGRATION_PASSWORD","EDU_OIDC_ISSUER",
 "EDU_PLATFORM_PROVISIONER_SUBJECTS","EDU_HTTP_BIND","SERVER_PORT","SPRING_CONFIG_LOCATION","NEXT_TELEMETRY_DISABLED",
 "EDUVERSE_WEB_ORIGIN","EDUVERSE_API_ORIGIN","EDUVERSE_ALLOW_LOCAL_HTTP","EDUVERSE_OIDC_ISSUER","EDUVERSE_OIDC_CLIENT_ID",
 "EDUVERSE_OIDC_CLIENT_SECRET","EDUVERSE_SESSION_KEY","PLAYWRIGHT_BROWSERS_PATH","EDUVERSE_CONFERENCE_SIGNED_BROWSER"}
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
EDUVERSE_CONFERENCE_SIGNED_BROWSER=1
EDUVERSE_SMOKE_PASSWORD=$EDUVERSE_SMOKE_PASSWORD
EDUVERSE_SMOKE_OPERATOR_PASSWORD=$EDUVERSE_SMOKE_OPERATOR_PASSWORD
EDUVERSE_SMOKE_INVITE_PASSWORD=$EDUVERSE_SMOKE_INVITE_PASSWORD
EDUVERSE_SMOKE_OWNER_PASSWORD=$EDUVERSE_SMOKE_OWNER_PASSWORD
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
  printf 'Signed conference browser: checking %s readiness.\n' "$phase"
  while ((SECONDS < deadline)); do
    if [[ -n $pid ]] && ! kill -0 "$pid" 2>/dev/null; then die "$phase exited during startup."; fi
    # Match canonical signed local probe: no curlrc/proxy and IPv4 only.
    # Accept exact 200, never redirect; keep only a safe fixed status category.
    if code=$(curl --disable -4 --noproxy '*' --max-time 2 --silent --output /dev/null --write-out '%{http_code}' -- "$url" 2>/dev/null); then
      if [[ "$code" == 200 ]]; then printf 'Signed conference browser: %s ready.\n' "$phase"; return 0; fi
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
read -r initial_author initial_reader extra <<<"$identities"
uuid='^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
[[ "$initial_author" =~ $uuid && "$initial_reader" =~ $uuid && "$initial_author" != "$initial_reader" && -z "$extra" && ! -e "$tmp/unused-jwt.json" ]] ||
  die 'identity-only fixture did not return exact distinct subjects.'
# Resolve only the four expected verified local identities, no synthetic signing
# key, no extra client, no passwords/tokens returned in stdout.
printf 'KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD=%s\n' "$KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD" >"$tmp/lookup.env"
subjects=$(
 "${private_exec[@]}" "$tmp/lookup.env" timeout -k 3s 60s python3 -I "$src/scripts/qa/live-conference-browser-identities.py"
) 2>"$tmp/lookup.log" || die 'verified disposable conference identities unavailable.'
read -r conference_author conference_guardian conference_peer conference_foreign extra <<<"$subjects"
[[ "$conference_author" =~ $uuid && "$conference_guardian" =~ $uuid && "$conference_peer" =~ $uuid && "$conference_foreign" =~ $uuid &&
 "$conference_author" == "$initial_author" && "$conference_guardian" == "$initial_reader" && -z "$extra" &&
 "$subjects" == "$conference_author $conference_guardian $conference_peer $conference_foreign" &&
 "$conference_author" != "$conference_guardian" && "$conference_author" != "$conference_peer" && "$conference_author" != "$conference_foreign" &&
 "$conference_guardian" != "$conference_peer" && "$conference_guardian" != "$conference_foreign" && "$conference_peer" != "$conference_foreign" ]] ||
 die 'expected four distinct exact conference subjects.'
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
  sh -v "conference_author=$conference_author" -v "conference_guardian=$conference_guardian" -v "conference_peer=$conference_peer" -v "conference_foreign=$conference_foreign"
}
# This dedicated fixture seeds exact conference grants only. Never source demo-school.sql.
if ! seed <"$src/infra/postgres/live-conference-browser.sql" >"$tmp/seed.log" 2>&1; then
  # Only closed static fixture phase markers may leave the private log.
  # Never expose psql errors, rows, identities, credentials or statement text.
  stage=unavailable
  while IFS= read -r line; do
    case "$line" in
      QA_CONFERENCE_FIXTURE_PHASE=fresh|QA_CONFERENCE_FIXTURE_PHASE=school|QA_CONFERENCE_FIXTURE_PHASE=membership|QA_CONFERENCE_FIXTURE_PHASE=role|QA_CONFERENCE_FIXTURE_PHASE=module|QA_CONFERENCE_FIXTURE_PHASE=academic-year|QA_CONFERENCE_FIXTURE_PHASE=class|QA_CONFERENCE_FIXTURE_PHASE=assignment|QA_CONFERENCE_FIXTURE_PHASE=student|QA_CONFERENCE_FIXTURE_PHASE=placement|QA_CONFERENCE_FIXTURE_PHASE=guardian|QA_CONFERENCE_FIXTURE_PHASE=sibling-slot|QA_CONFERENCE_FIXTURE_PHASE=sibling-booking|QA_CONFERENCE_FIXTURE_PHASE=baseline|QA_CONFERENCE_FIXTURE_PHASE=commit)
        stage=${line#QA_CONFERENCE_FIXTURE_PHASE=} ;;
    esac
  done <"$tmp/seed.log"
  die "private conference fixture refused (phase: $stage)."
fi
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
printf '%s\n' 'Signed conference browser: running the isolated real Keycloak browser case.'
if ! (
 cd "$src/apps/web"
 "${private_exec[@]}" "$tmp/browser.env" timeout -k 5s 5m ./node_modules/.bin/playwright test --config=playwright.conference-browser-live.config.ts \
  --workers=1 --reporter=json --trace=off --output="$tmp/browser-results"
) >"$tmp/browser.json" 2>"$tmp/browser.log"; then
  # Read only the dedicated private fixed sentinel, never raw browser report, assertion or URL.
  stage=unavailable
  if [[ -f "$tmp/conference-browser.phase" && ! -L "$tmp/conference-browser.phase" ]]; then
    IFS= read -r last <"$tmp/conference-browser.phase" || last=''
    case "$last" in
      context|login-teacher|login-guardian|login-peer|login-foreign|plan-source|plan-target|browse-teacher|browse-sibling|browse-primary|reserve-original|review-replacement|deny-peer-foreign|deny-sibling|confirm-reopen|confirm-initial-disabled|confirm-check|confirm-submit|confirm-result|confirm-ui-fresh|confirm-ui-observed|confirm-ui-uncertain|confirm-ui-stale|confirm-ui-unavailable|confirm-ui-none|historical-first|cancel-destination|historical-cancelled|final-scope) stage=$last ;;
    esac
  fi
  if [[ "$stage" == confirm-ui-uncertain ]]; then
    # This read-only snapshot distinguishes exact persisted synthetic ledger states,
    # not whether a request was dispatched or is still running. It never qualifies a failed case.
    witness=unavailable
    if state=$(seed 2>"$tmp/failure-witness.log" <<'SQL_FAILURE_WITNESS'
begin transaction read only;
with source as (
 select * from school_conference_slot where school_id='ab100000-0000-4000-8000-000000000001' and year_id='ac710000-0000-4000-8000-000000000002' and class_id='ac710000-0000-4000-8000-000000000003'
 and facilitator_subject=:'conference_author' and facilitator_label='Synthetic assigned educator' and label='Synthetic original conference'
 and timezone='Asia/Kolkata' and state='OPEN'
 and starts_at at time zone timezone=service_on+time '09:00' and ends_at at time zone timezone=service_on+time '09:20'
), destination as (
 select * from school_conference_slot where school_id='ab100000-0000-4000-8000-000000000001' and year_id='ac710000-0000-4000-8000-000000000002' and class_id='ac710000-0000-4000-8000-000000000003'
 and facilitator_subject=:'conference_author' and facilitator_label='Synthetic assigned educator' and label='Synthetic replacement conference'
 and timezone='Asia/Kolkata' and state='OPEN'
 and starts_at at time zone timezone=service_on+time '10:00' and ends_at at time zone timezone=service_on+time '10:20'
), old_booking as (
 select b.* from school_conference_booking b join source s on (b.school_id,b.slot_id)=(s.school_id,s.id)
 where b.student_id='ac710000-0000-4000-8000-000000000005' and b.guardian_subject=:'conference_guardian'
), new_booking as (
 select b.* from school_conference_booking b join destination d on (b.school_id,b.slot_id)=(d.school_id,d.id)
 where b.student_id='ac710000-0000-4000-8000-000000000005' and b.guardian_subject=:'conference_guardian'

), expected_audits as (
 select a.id,a.action,a.resource_id from audit_event a
 where a.school_id='ab100000-0000-4000-8000-000000000001' and (
  (a.actor_subject=:'conference_author' and a.action='conferences.slot.created'
    and a.target_resource_id='ac710000-0000-4000-8000-000000000003'
    and (exists(select 1 from source s where s.id=a.resource_id) or exists(select 1 from destination d where d.id=a.resource_id)))
  or (a.actor_subject=:'conference_guardian' and (
    (a.action='conferences.reservation.created' and (exists(select 1 from old_booking o where o.id=a.resource_id and o.slot_id=a.target_resource_id)
      or exists(select 1 from new_booking n where n.id=a.resource_id and n.slot_id=a.target_resource_id)))
    or (a.action='conferences.reservation.cancelled' and exists(select 1 from old_booking o where o.id=a.resource_id and o.slot_id=a.target_resource_id))
    or (a.action='conferences.reservation.rescheduled' and exists(select 1 from old_booking o join new_booking n on o.school_id=n.school_id where n.id=a.resource_id and o.id=a.target_resource_id))
  ))
 )
), current_setup as (select
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school x) school,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_membership x) school_membership,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_role x) school_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from role_permission x) role_permission,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from membership_role x) membership_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_module_setting x) school_module_setting,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_year x) academic_year,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_class x) academic_class,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_staff x) class_staff,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student x) student,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_placement x) student_placement,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from guardian_relationship x) guardian_relationship,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_account x) student_account,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_attendance x) class_attendance,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_conference_slot x where x.id='ac710000-0000-4000-8000-000000000008') original_slots,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_conference_booking x where x.id='ac710000-0000-4000-8000-000000000009') original_bookings,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from audit_event x where not exists(select 1 from expected_audits a where a.id=x.id)) audits
)
, baseline_ok as (
 select (select count(*) from school_conference_slot)=3
 and (select count(*) from source)=1 and (select count(*) from destination)=1
 and (select service_on from source)=(select service_on from destination)
 and (select count(*) from old_booking)=1
 and (select count(*) from public.qa_signed_conference_baseline)=1
 and (select to_jsonb(x) from current_setup x)=(select to_jsonb(b) from public.qa_signed_conference_baseline b)
 and (select count(*) from expected_audits where action='conferences.slot.created')=2
 and (select count(distinct resource_id) from expected_audits where action='conferences.slot.created')=2 as ok
)
select case
 when (select ok from baseline_ok)
 and (select revision from source)=1 and (select revision from destination)=0
 and (select count(*) from school_conference_booking)=2 and (select count(*) from new_booking)=0
 and (select cancelled_at is null and cancelled_by is null from old_booking)
 and (select count(*) from expected_audits)=3
 and (select count(*) from expected_audits where action='conferences.reservation.created')=1
 and (select count(*) from audit_event where action like 'conferences.%')=3
 then 'exact-no-move'
 when (select ok from baseline_ok)
 and (select revision from source)=2 and (select revision from destination)=1
 and (select count(*) from school_conference_booking)=3 and (select count(*) from new_booking)=1
 and (select cancelled_at is not null and cancelled_by=:'conference_guardian' from old_booking)
 and (select cancelled_at is null and cancelled_by is null from new_booking)
 and (select booked_at from old_booking)<=(select booked_at from new_booking)
 and (select count(*) from expected_audits)=6
 and (select count(*) from expected_audits where action='conferences.reservation.created')=2
 and (select count(distinct resource_id) from expected_audits where action='conferences.reservation.created')=2
 and (select count(*) from expected_audits where action='conferences.reservation.cancelled')=1
 and (select count(*) from expected_audits where action='conferences.reservation.rescheduled')=1
 and (select count(*) from audit_event where action like 'conferences.%')=6
 then 'exact-move'
 else 'other' end;
rollback;
SQL_FAILURE_WITNESS
    ); then
      case "$state" in
        exact-no-move|exact-move|other) witness=$state ;;
      esac
    fi
    printf 'Signed conference browser: failure-only owner witness=%s.\n' "$witness"
  fi
  die "signed browser case failed (phase: $stage); no result claimed."
fi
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
if len(suites)!=1 or suites[0].get('file')!='conference.spec.ts' or suites[0].get('suites',[]):raise SystemExit(1)
specs=suites[0]['specs']
if len(specs)!=1 or specs[0].get('title')!="genuine guardian browser atomically reschedules only the reviewed child and checks cancelled historical receipt":raise SystemExit(1)
tests=specs[0]['tests']
if len(tests)!=1 or tests[0].get('status')!='expected' or tests[0].get('expectedStatus')!='passed':raise SystemExit(1)
attempts=tests[0]['results']
if len(attempts)!=1 or attempts[0].get('status')!='passed' or attempts[0].get('retry')!=0:raise SystemExit(1)
projects=r['config']['projects']
if len(projects)!=1 or projects[0].get('retries')!=0 or projects[0].get('repeatEach')!=1:raise SystemExit(1)
print('Signed conference browser: exact one case passed, zero skipped/flaky.')
PY
audit=$(seed <"$src/infra/postgres/live-conference-browser-owner.sql" 2>"$tmp/audit.log") ||
  die 'owner comparison failed.'
[[ "$audit" == unchanged ]] || die 'owner comparison did not establish two exact teacher slots, one original booking and one cancelled replacement, exact audits and unchanged sibling/scopes.'
printf 'Signed conference browser: owner comparison passed for exact commit %s.\n' "$head"
