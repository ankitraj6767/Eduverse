#!/usr/bin/env bash
# Independent synthetic host Flutter acceptance. Historical launchers are unchanged.
# A reviewed future lane supplies all three immutable Git pins, not credentials.
set -euo pipefail
umask 077
die() { printf 'Signed staff admission: %s\n' "$1" >&2; exit 1; }
[[ ${EDUVERSE_RUN_SIGNED_STAFF_ADMISSION:-} == 1 ]] || die 'explicit disposable-lane opt-in required.'
[[ $# == 3 ]] || die 'expected reviewed commit, API tree and mobile tree pins.'
head=$1 api_tree=$2 mobile_tree=$3
for pin in "$head" "$api_tree" "$mobile_tree"; do
  [[ $pin =~ ^[0-9a-f]{40}$ ]] || die 'only full immutable Git pins are accepted.'
done
[[ $(uname -s) == Linux ]] || die 'an isolated Linux host is required.'
repo=$(/usr/bin/git -C "$(dirname -- "${BASH_SOURCE[0]}")/.." rev-parse --show-toplevel)
[[ $(/usr/bin/git -C "$repo" rev-parse --verify HEAD) == "$head" &&
   $(/usr/bin/git -C "$repo" rev-parse "$head:apps/api") == "$api_tree" &&
   $(/usr/bin/git -C "$repo" rev-parse "$head:apps/mobile") == "$mobile_tree" &&
   -z $(/usr/bin/git -C "$repo" status --porcelain=v1 --untracked-files=all) ]] ||
  die 'the checkout or reviewed source trees differ from the approved lane pins.'
cd -- "$repo"
# Existing signed fixture inputs pinned to their independently reviewed bytes.
[[ $(/usr/bin/git rev-parse "$head:compose.yaml") == 312a36ee55e36eca8a906f0f2109faca4f94a126 ]] || die 'a pinned signed fixture or SDK dependency lock changed.'
[[ $(/usr/bin/git rev-parse "$head:infra/postgres/01-role.sh") == 7057d4cd9ae045bd2fc90935f2c947faa53406ff ]] || die 'a pinned signed fixture or SDK dependency lock changed.'
[[ $(/usr/bin/git rev-parse "$head:infra/keycloak/eduverse-realm.json") == ae9a6e8392c6ffbcb7497e1cd5724ebf74f3de6c ]] || die 'a pinned signed fixture or SDK dependency lock changed.'
[[ $(/usr/bin/git rev-parse "$head:infra/postgres/demo-school.sql") == eae2ef8583510cb0273d23a4aec7910f54b8df32 ]] || die 'a pinned signed fixture or SDK dependency lock changed.'
[[ $(/usr/bin/git rev-parse "$head:infra/postgres/live-verified-applicant-status.sql") == 927e62ba57fa30ddf048e11c5b559447b392bc95 ]] || die 'a pinned signed fixture or SDK dependency lock changed.'
[[ $(/usr/bin/git rev-parse "$head:scripts/lib/live-keycloak-fixtures.py") == 2686aec0beef4a56a87bfb94913ee068fcb75086 ]] || die 'a pinned signed fixture or SDK dependency lock changed.'
[[ $(/usr/bin/git rev-parse "$head:scripts/lib/live-report-card-fixtures.py") == 87c1bc90d242753291efb3e7e4c6d2e6b09466f5 ]] || die 'a pinned signed fixture or SDK dependency lock changed.'
[[ $(/usr/bin/git rev-parse "$head:apps/mobile/.fvmrc") == 36e51f93fcfaeaaa59ad7c7b054562de4fcfe439 ]] || die 'a pinned signed fixture or SDK dependency lock changed.'
[[ $(/usr/bin/git rev-parse "$head:apps/mobile/pubspec.lock") == dd2ce9acc1a272c5b47e00cfc1dd781f365847d2 ]] || die 'a pinned signed fixture or SDK dependency lock changed.'

[[ -z ${DOCKER_HOST:-} && -z ${DOCKER_CONTEXT:-} ]] || die 'remote or selected Docker engines are not allowed.'
docker_socket=$(readlink -f /var/run/docker.sock) || die 'local Docker Unix socket unavailable.'
[[ -S $docker_socket ]] || die 'local Docker Unix socket unavailable.'
docker_bin=$(type -P docker) || die 'Docker unavailable.'
flutter_bin=$(type -P flutter) || die 'verified Flutter SDK must be preinstalled.'
java_bin=$(type -P java) || die 'Java 21 required.'
mvn_bin=$(type -P mvn) || die 'Maven 3.9+ required.'
for tool in "$docker_bin" "$flutter_bin" "$java_bin" "$mvn_bin"; do
  [[ $tool = /* ]] || die 'absolute trusted tool paths required.'
done
docker_local=(env -u DOCKER_HOST -u DOCKER_CONTEXT "$docker_bin" --host "unix://$docker_socket")
engine=$("${docker_local[@]}" version --format '{{.Server.Version}}') || die 'local Docker server unavailable.'
compose_version=$("${docker_local[@]}" compose version --short) || die 'Docker Compose unavailable.'
python3 -I - "$engine" "$compose_version" <<'PY' || die 'Docker Engine 28+ and Compose 2.24.4+ required.'
import re, sys
for value, minimum in zip(sys.argv[1:], ((28,0,0),(2,24,4))):
    m=re.fullmatch(r"v?(\d+)\.(\d+)\.(\d+)(?:[-+]desktop(?:[.\d]+)?)?", value)
    if not m or tuple(map(int,m.groups())) < minimum: sys.exit(1)
PY
for path in /tmp "$repo"; do
  free=$(df -Pk -- "$path" | awk 'END{print $4}')
  [[ $free =~ ^[0-9]+$ && $free -ge 2097152 ]] || die 'need at least 2 GiB free.'
done
pub_cache=${PUB_CACHE:-$HOME/.pub-cache}
maven_cache=${EDUVERSE_SYNTHETIC_MAVEN_CACHE:-$HOME/.m2/repository}
[[ $pub_cache = /* && -d $pub_cache && $maven_cache = /* && -d $maven_cache ]] ||
  die 'precache locked Flutter and Maven dependencies before any fixture.'
tmp=$(mktemp -d /tmp/edu-auth-check.XXXXXX) || die 'private fixture directory unavailable.'
project="eduverse-staff-read-$(openssl rand -hex 12)"
started=0
api_pid=
test_pid=
success=false
compose=()
cleanup() {
  local code=$?
  trap - EXIT
  trap '' INT TERM
  for pid in "$test_pid" "$api_pid"; do
    if [[ -n $pid ]]; then kill -TERM "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
  done
  if ((started)) && ! timeout -k 5s 60s "${compose[@]}" down --volumes --remove-orphans >"$tmp/down.log" 2>&1; then
    printf '%s\n' 'Signed staff admission: disposable Compose cleanup failed.' >&2
    code=1
  fi
  rm -rf -- "$tmp" || code=1
  [[ ! -e $tmp && ! -L $tmp ]] || code=1
  if [[ $code == 0 && $success == true ]]; then
    printf '%s\n' 'Signed Flutter staff admission: 1 passed, no skips; protected data unchanged; private cleanup completed.'
  fi
  exit "$code"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -m 700 "$tmp/source" "$tmp/flutter-home" "$tmp/flutter-config" "$tmp/flutter-cache" "$tmp/maven-home"
# Only frozen checked-in inputs. Never read local application settings.
if ! /usr/bin/git archive "$head" \
    apps/api apps/mobile/lib apps/mobile/pubspec.yaml apps/mobile/pubspec.lock apps/mobile/.fvmrc \
    apps/mobile/qa/signed_staff_admission_case_test.dart compose.yaml \
    infra/postgres/01-role.sh infra/keycloak/eduverse-realm.json infra/postgres/demo-school.sql \
    infra/postgres/live-verified-applicant-status.sql scripts/lib/live-keycloak-fixtures.py \
    scripts/lib/live-report-card-fixtures.py | /usr/bin/tar -x -C "$tmp/source" --no-same-owner --no-same-permissions; then
  die 'could not freeze the approved source tree.'
fi
src="$tmp/source"
chmod 444 "$src/infra/postgres/01-role.sh" "$src/infra/keycloak/eduverse-realm.json"
flutter_env=(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$tmp/flutter-home" TMPDIR="$tmp"
  XDG_CONFIG_HOME="$tmp/flutter-config" XDG_CACHE_HOME="$tmp/flutter-cache" PUB_CACHE="$pub_cache"
  CI=true FLUTTER_SUPPRESS_ANALYTICS=true DART_SUPPRESS_ANALYTICS=true)
maven_env=(env -i PATH="$PATH" LC_ALL=C HOME="$tmp/maven-home" MAVEN_SKIP_RC=1)
if [[ -n ${JAVA_HOME:-} ]]; then
  [[ $JAVA_HOME = /* && $JAVA_HOME != *[[:cntrl:]]* ]] || die 'absolute selected JAVA_HOME required.'
  maven_env+=(JAVA_HOME="$JAVA_HOME")
fi
if ! (cd "$src/apps/mobile" &&
  timeout -k 5s 45s "${flutter_env[@]}" "$flutter_bin" --no-version-check --version --machine >"$tmp/flutter-version.json" &&
  python3 -I - "$tmp/flutter-version.json" .fvmrc <<'PY'
import json,sys
from pathlib import Path
runtime,pin=[json.loads(Path(name).read_text()) for name in sys.argv[1:]]
sys.exit(0 if runtime["frameworkVersion"]==pin["flutter"]=="3.50.1" else 1)
PY
  ); then die 'verified Flutter 3.50.1 required.'; fi
(cd "$src/apps/mobile" &&
  timeout -k 5s 90s "${flutter_env[@]}" "$flutter_bin" --no-version-check pub get --offline --enforce-lockfile) \
  >"$tmp/flutter-setup.log" 2>&1 || die 'locked offline Flutter dependencies unavailable.'
(cd / && timeout -k 5s 10s "${maven_env[@]}" "$mvn_bin" --version) >"$tmp/maven-version.log" 2>&1 ||
  die 'could not verify Maven runtime.'
python3 -I - "$tmp/maven-version.log" <<'PY' || die 'Maven 3.9+ and Java 21 required.'
import re,sys
from pathlib import Path
value=re.sub(r"\x1b\[[0-9;]*m","",Path(sys.argv[1]).read_text())
m=re.search(r"^Apache Maven (\d+)\.(\d+)\.(\d+)",value,re.M)
sys.exit(0 if m and tuple(map(int,m.groups())) >= (3,9,0) and re.search(r"^Java version: 21(?:[.,])",value,re.M) else 1)
PY
env -i PATH="$PATH" LC_ALL=C "$java_bin" -version >"$tmp/java-version.log" 2>&1 || die 'Java unavailable.'
grep -Eq '^(openjdk|java) version "21([.][0-9]+)*([+][0-9]+)?"' "$tmp/java-version.log" || die 'Java 21 required.'
printf '%s\n' '<settings xmlns="http://maven.apache.org/SETTINGS/1.2.0"/>' >"$tmp/maven-settings.xml"
(cd "$src/apps/api" && timeout -k 5s 6m "${maven_env[@]}" "$mvn_bin" -o -B \
    -s "$tmp/maven-settings.xml" -gs "$tmp/maven-settings.xml" "-Dmaven.repo.local=$maven_cache" -f pom.xml -DskipTests clean package) \
    >"$tmp/api-build.log" 2>&1 || die 'offline exact API build unavailable.'
artifacts=("$src/apps/api"/target/school-api-*.jar)
[[ ${#artifacts[@]} == 1 && -f ${artifacts[0]} ]] || die 'expected one runnable API JAR.'
# Probe fixed loopback ports before any credentials or disposable services.
python3 -I - <<'PY' || die 'fixed loopback fixture ports unavailable.'
import socket,errno,sys
for p in (15432,18080,18081):
    for family,address in ((socket.AF_INET,"127.0.0.1"),(socket.AF_INET6,"::1")):
        try:
            with socket.socket(family,socket.SOCK_STREAM) as probe: probe.bind((address,p))
        except OSError as e:
            if family==socket.AF_INET6 and e.errno in (errno.EAFNOSUPPORT,errno.EADDRNOTAVAIL,errno.EPROTONOSUPPORT): continue
            sys.exit(1)
PY
unset EDU_MIGRATION_PASSWORD EDU_DB_PASSWORD KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_OIDC_CLIENT_SECRET
for key in EDU_MIGRATION_PASSWORD EDU_DB_PASSWORD KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_OIDC_CLIENT_SECRET; do
  printf -v "$key" '%s' "$(openssl rand -hex 32)"
  printf '%s=%s\n' "$key" "${!key}" >>"$tmp/compose.env"
done
for key in EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD; do
  printf -v "$key" '%s' "$(openssl rand -hex 20)"
done
unset db_password migration_password
db_password=$EDU_DB_PASSWORD
migration_password=$EDU_MIGRATION_PASSWORD
unset HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy NODE_USE_ENV_PROXY
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
cat >"$tmp/compose.override.yaml" <<'YAML'
services:
  postgres:
    ports: !override ["127.0.0.1:15432:5432"]
    logging:
      driver: json-file
      options: {max-size: "10m", max-file: "1"}
  keycloak:
    ports: !override ["127.0.0.1:18081:8080"]
    environment:
      KC_HOSTNAME: http://localhost:18081
    logging:
      driver: json-file
      options: {max-size: "10m", max-file: "1"}
YAML
compose=("${docker_local[@]}" compose --project-name "$project" --project-directory "$src"
  --env-file "$tmp/compose.env" -f "$src/compose.yaml" -f "$tmp/compose.override.yaml")
timeout -k 5s 20s "${compose[@]}" config --format json >"$tmp/resolved.json" 2>"$tmp/compose-config.log" ||
  die 'cannot resolve private Compose config.'
python3 -I - "$tmp/resolved.json" "$src" "$project" <<'PY' || die 'resolved exact loopback, images, or isolated volumes differ.'
import json,sys
from pathlib import Path
c=json.loads(Path(sys.argv[1]).read_text())
s=c["services"]
if set(s)!={"postgres","keycloak"}: sys.exit(1)
for name,published,target,image,source,destination in (
 ("postgres",15432,5432,"postgres:17.12","infra/postgres/01-role.sh","/docker-entrypoint-initdb.d/01-role.sh"),
 ("keycloak",18081,8080,"quay.io/keycloak/keycloak:26.8.2","infra/keycloak/eduverse-realm.json","/opt/keycloak/data/import/eduverse-realm.json")):
    row=s[name]; ports=row["ports"]
    binds=[v for v in row["volumes"] if v["type"]=="bind"]
    if "network_mode" in row or row["image"]!=image or len(ports)!=1 or ports[0].get("host_ip")!="127.0.0.1" or int(ports[0]["published"])!=published or int(ports[0]["target"])!=target or ports[0].get("protocol","tcp")!="tcp" or len(binds)!=1 or binds[0]["source"]!=str(Path(sys.argv[2])/source) or binds[0]["target"]!=destination or binds[0].get("read_only") is not True: sys.exit(1)
for volume in c["volumes"].values():
    if volume.get("external") or not volume["name"].startswith(sys.argv[3]+"_"): sys.exit(1)
PY
rm -- "$tmp/resolved.json"
started=1
timeout -k 5s 4m "${compose[@]}" up --detach --wait --wait-timeout 120 >"$tmp/compose.log" 2>&1 ||
  die 'disposable Compose startup failed.'
ready() {
  local endpoint=$1 pid=${2:-} deadline=$((SECONDS+180))
  while ((SECONDS<deadline)); do
    if [[ -n $pid ]] && ! kill -0 "$pid" 2>/dev/null; then return 1; fi
    if curl --disable -4 --noproxy '*' --connect-timeout 2 --max-time 2 --fail --silent --output /dev/null -- "$endpoint"; then return 0; fi
    sleep 1
  done
  return 1
}
ready 'http://127.0.0.1:18081/realms/eduverse/.well-known/openid-configuration' || die 'disposable Keycloak not ready.'
if ! identities=$(
  export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
  timeout -k 5s 2m python3 -I "$src/scripts/lib/live-keycloak-fixtures.py" "$tmp/jwt-fixtures.json" --verified-applicant-status
) 2>"$tmp/identity.log"; then die 'synthetic identities unavailable.'; fi
read -r registrar operator willow_registrar extra <<<"$identities"
[[ -z $willow_registrar && -z $extra && $registrar =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ &&
   $operator =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ && $registrar != "$operator" ]] ||
  die 'invalid synthetic registrar.'
(
  # Do not pass secrets as arguments to env/java. Clear inherited exported
  # configuration first, then export only the disposable API settings.
  export -n db_password migration_password tmp java_bin artifacts
  for variable in $(compgen -e); do
    case $variable in PATH|LANG|LC_ALL) ;; *) unset "$variable" 2>/dev/null || true ;; esac
  done
  export HOME="$tmp" TMPDIR="$tmp" LANG=C.UTF-8
  export EDU_DB_URL=jdbc:postgresql://127.0.0.1:15432/eduverse EDU_DB_USER=edu_app EDU_MIGRATION_USER=edu_migrate
  export EDU_DB_PASSWORD="$db_password" EDU_MIGRATION_PASSWORD="$migration_password"
  export EDU_OIDC_ISSUER=http://localhost:18081/realms/eduverse EDU_PLATFORM_PROVISIONER_SUBJECTS=
  export EDU_HTTP_BIND=127.0.0.1 SERVER_PORT=18080 SPRING_CONFIG_LOCATION=classpath:/application.yml
  cd "$tmp"
  exec timeout -k 5s 15m "$java_bin" -Djava.io.tmpdir="$tmp" -jar "${artifacts[0]}"
) >"$tmp/api.log" 2>&1 &
api_pid=$!
ready 'http://127.0.0.1:18080/actuator/health' "$api_pid" || die 'disposable API not ready.'
seed() {
  timeout -k 5s 45s "${compose[@]}" exec -T postgres \
    sh -c 'PGPASSWORD="$POSTGRES_PASSWORD" exec psql -X -qAt --host 127.0.0.1 --username edu_migrate --dbname eduverse -v ON_ERROR_STOP=1 "$@"' sh \
    -v "registrar_subject=$registrar" "$@"
}
seed <"$src/infra/postgres/demo-school.sql" >"$tmp/seed.log" 2>&1 || die 'base synthetic school seed failed.'
ready 'http://127.0.0.1:18080/api/v1/public/schools/cedar-school' "$api_pid" || die 'synthetic school not ready.'
if ! identities=$(
  export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD EDUVERSE_SMOKE_PASSWORD EDUVERSE_SMOKE_INVITE_PASSWORD EDUVERSE_SMOKE_OPERATOR_PASSWORD EDUVERSE_SMOKE_OWNER_PASSWORD TMPDIR="$tmp"
  timeout -k 5s 90s python3 -I "$src/scripts/lib/live-report-card-fixtures.py" "$tmp/report-fixtures.json" --verified-applicant-status
) 2>"$tmp/report-identity.log"; then die 'synthetic signed fixture unavailable.'; fi
read -r status_registrar reviewer publisher guardian student extra <<<"$identities"
[[ $status_registrar == "$registrar" && -z $extra ]] || die 'synthetic actor mismatch.'
seen=()
for subject in "$registrar" "$reviewer" "$publisher" "$guardian" "$student"; do
  [[ $subject =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ ]] || die 'invalid synthetic actor.'
  for prior in "${seen[@]}"; do [[ $subject != "$prior" ]] || die 'duplicate synthetic actor.'; done
  seen+=("$subject")
done
seed -v "reviewer_subject=$reviewer" -v "publisher_subject=$publisher" -v "guardian_subject=$guardian" -v "student_subject=$student" \
  <"$src/infra/postgres/live-verified-applicant-status.sql" >>"$tmp/seed.log" 2>&1 || die 'exact synthetic admission seed failed.'
(
  cd "$src/apps/mobile"
  ulimit -f 524288
  exec timeout -k 5s 130s "${flutter_env[@]}" EDUVERSE_SIGNED_DART_STAFF_ADMISSION=1 \
    "EDUVERSE_SIGNED_DART_STAFF_ADMISSION_FIXTURE=$tmp/report-fixtures.json" \
    "$flutter_bin" --no-version-check test --no-pub --concurrency=1 --reporter json qa/signed_staff_admission_case_test.dart
) >"$tmp/flutter.json" 2>"$tmp/flutter.log" &
test_pid=$!
wait "$test_pid" || die 'exact signed Flutter admission check failed.'
test_pid=
python3 -I - "$tmp/flutter.json" <<'PY' || die 'missing exact successful unskipped Flutter receipt.'
import json,sys
from pathlib import Path
events=[json.loads(line) for line in Path(sys.argv[1]).read_text().splitlines() if line.startswith("{")]
title="authenticated exact staff admission progress uses real Dart HTTP and Keycloak"
ids=[e["test"]["id"] for e in events if e.get("type")=="testStart" and e["test"]["name"]==title]
if len(ids)!=1: sys.exit(1)
done=[e for e in events if e.get("type")=="testDone" and e.get("testID")==ids[0]]
if len(done)!=1 or done[0]["result"]!="success" or done[0]["skipped"] or not any(e.get("type")=="done" and e.get("success") is True for e in events): sys.exit(1)
PY
if ! audit=$(seed 2>"$tmp/audit.log" <<< 'select public.qa_v96_verified_applicant_status_audit();'); then die 'owner audit unavailable.'; fi
[[ $audit == unchanged ]] || die 'protected synthetic fixture changed.'
success=true
