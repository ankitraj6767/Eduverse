#!/usr/bin/env bash
# Mock-only proof of the live script's early Docker checks. Never runs real Docker.
set -euo pipefail
umask 077

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
tmp=$(mktemp -d /tmp/eduverse-docker-preflight-mock.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p -- "$tmp/bin" "$tmp/frozen checkout/scripts"
cp -- "$source_dir/test-live.sh" "$tmp/frozen checkout/scripts/"
candidate="$tmp/frozen checkout/scripts/test-live.sh"

cat >"$tmp/bin/docker" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
if (($# == 2)) && [[ $1 == compose && $2 == version ]]; then
    printf 'compose-client-only\n' >>"$MOCK_LOG"
    exit 0
fi
if (($# == 3)) && [[ $1 == compose && $2 == version && $3 == --short ]]; then
    printf 'compose-client-short\n' >>"$MOCK_LOG"
    printf '%s\n' '2.24.4'
    exit 0
fi
if (($# == 4)) && [[ $1 == context && $2 == inspect && $3 == --format && $4 == '{{.Endpoints.docker.Host}}' ]]; then
    printf 'context-inspect\n' >>"$MOCK_LOG"
    printf '%s\n' "$MOCK_CONTEXT_ENDPOINT"
    exit 0
fi
if (($# == 5)) && [[ $1 == --host && $3 == version && $4 == --format && $5 == '{{.Server.Version}}' ]]; then
    printf 'server-probe|%s|host-env=%s|context-env=%s\n' "$2" "${DOCKER_HOST-unset}" "${DOCKER_CONTEXT-unset}" >>"$MOCK_LOG"
    printf '%s\n' "$MOCK_ENGINE_VERSION"
    exit 0
fi
printf 'UNEXPECTED_DOCKER_OPERATION\n' >>"$MOCK_LOG"
exit 99
MOCK
cat >"$tmp/bin/unused-prerequisite" <<'MOCK'
#!/usr/bin/env bash
printf 'UNEXPECTED_OTHER_OPERATION\n' >>"$MOCK_LOG"
exit 99
MOCK
chmod 0700 "$tmp/bin/docker" "$tmp/bin/unused-prerequisite"
for prerequisite in openssl curl npm flutter mktemp; do
    ln -s unused-prerequisite "$tmp/bin/$prerequisite"
done
cat >"$tmp/bin/java" <<'MOCK'
#!/bin/bash
set -euo pipefail
[[ $# == 1 && $1 == -version && ! ${JAVA_TOOL_OPTIONS+x} ]] || exit 99
printf 'openjdk version "%s"\n' "$(cat "${0%/*}/../api-java-version")" >&2
MOCK
cat >"$tmp/bin/mvn" <<'MOCK'
#!/bin/bash
set -euo pipefail
[[ $# == 1 && $1 == --version && $PWD == / && $MAVEN_SKIP_RC == 1 && ! ${MAVEN_OPTS+x} ]] || exit 99
root=$(cd -- "${0%/*}/.." && pwd -P)
printf 'Apache Maven %s (mock)\n' "$(cat "$root/maven-version")"
printf 'Java version: %s, vendor: Mock, runtime: %s\n' "$(cat "$root/maven-java-version")" "${JAVA_HOME:-$root/JDK 21}"
MOCK
mkdir -p "$tmp/JDK 21/bin" "$tmp/JRE 21/bin"
cat >"$tmp/JDK 21/bin/javac" <<'MOCK'
#!/bin/bash
set -euo pipefail
[[ $# == 1 && $1 == -version && ! ${JAVA_TOOL_OPTIONS+x} ]] || exit 99
printf 'javac %s\n' "$(cat "${0%/*}/../../maven-compiler-version")"
MOCK
chmod 0700 "$tmp/bin/java" "$tmp/bin/mvn" "$tmp/JDK 21/bin/javac"
printf '%s\n' 21.0.13 >"$tmp/api-java-version"
printf '%s\n' 3.9.16 >"$tmp/maven-version"
printf '%s\n' 21.0.13 >"$tmp/maven-java-version"
printf '%s\n' 21.0.13 >"$tmp/maven-compiler-version"
cat >"$tmp/bin/node" <<'MOCK'
#!/bin/bash
[[ $# == 1 && $1 == --version ]] || exit 99
printf '%s\n' v24.22.3
MOCK
cat >"$tmp/bin/df" <<'MOCK'
#!/bin/bash
printf '%s\n' 'Filesystem 1024-blocks Used Available Capacity Mounted on' 'mock 4194304 2097152 2097152 50% /'
MOCK
cat >"$tmp/bin/python3" <<'MOCK'
#!/bin/bash
set -euo pipefail
program=$(cat)
case $program in
    *'import socket'*)
        printf 'UNEXPECTED_PORT_PROBE\n' >>"$MOCK_LOG"
        exit 99
        ;;
    *'from zoneinfo import ZoneInfo'*)
        printf 'school-date-check\n' >>"$MOCK_LOG"
        [[ ${MOCK_DATE_VALID:-yes} == yes ]]
        ;;
    *) exec /usr/bin/python3 "$@" <<<"$program" ;;
esac
MOCK
chmod 0700 "$tmp/bin/node" "$tmp/bin/df" "$tmp/bin/python3"

test_env=(env -i PATH="$tmp/bin:/usr/bin:/bin" HOME="$tmp")
probe() {
    local name=$1 expected=$2 endpoint=$3 version=$4
    shift 4
    local log="$tmp/$name.trace" output="$tmp/$name.output" status
    : >"$log"
    if "${test_env[@]}" MOCK_LOG="$log" MOCK_CONTEXT_ENDPOINT="$endpoint" MOCK_ENGINE_VERSION="$version" "$@" >"$output" 2>&1; then
        printf 'Unexpected success in %s\n' "$name" >&2
        exit 1
    else
        status=$?
    fi
    [[ $status == 1 ]] && grep -Fxq -- "Live acceptance: $expected" "$output" ||
      { printf 'Wrong stopping point in %s:\n' "$name" >&2; cat -- "$output" >&2; exit 1; }
    if grep -q '^UNEXPECTED_' "$log"; then
        printf 'An operation after preflight was attempted in %s\n' "$name" >&2
        exit 1
    fi
}

no_trace() {
    if grep -Eq -- "$1" "$2"; then
        printf 'Unexpected preflight trace in %s\n' "$2" >&2
        exit 1
    fi
}

selected='unix:///run/eduverse-mock/selected.sock'
ambient='unix:///run/eduverse-mock/ambient.sock'

probe old-default 'canonical needs Docker Engine server v28.0.0 or newer (stable).' "$selected" '27.5.1' \
    DOCKER_CONTEXT=mock-context DOCKER_HOST="$ambient" bash "$candidate"
grep -Fxq 'context-inspect' "$tmp/old-default.trace"
grep -Fxq "server-probe|$selected|host-env=unset|context-env=unset" "$tmp/old-default.trace"

probe modern-default 'run npm ci in apps/web first.' "$ambient" '28.0.0' \
    DOCKER_HOST="$selected" bash "$candidate"
grep -Fxq "server-probe|$selected|host-env=unset|context-env=unset" "$tmp/modern-default.trace"
no_trace '^context-inspect$' "$tmp/modern-default.trace"

probe remote-context 'a local Docker Unix socket is required.' 'tcp://198.51.100.20:2376' '29.0.0' \
    DOCKER_CONTEXT=mock-untrusted DOCKER_HOST="$ambient" bash "$candidate"
grep -Fxq 'context-inspect' "$tmp/remote-context.trace"
no_trace '^server-probe\|' "$tmp/remote-context.trace"

probe remote-override 'a local Docker Unix socket is required.' "$selected" '29.0.0' \
    DOCKER_HOST='ssh://invalid.example.test' bash "$candidate"
no_trace '^(context-inspect|server-probe\|)' "$tmp/remote-override.trace"

probe malformed-unix 'a local Docker Unix socket is required.' "$selected" '29.0.0' \
    DOCKER_HOST='unix://relative.sock' bash "$candidate"
no_trace '^server-probe\|' "$tmp/malformed-unix.trace"

probe old-signed 'verified-applicant-status needs Docker Engine server v28.0.0 or newer (stable).' "$selected" '27.5.1' \
    bash "$candidate" --verified-applicant-status
grep -Fxq "server-probe|$selected|host-env=unset|context-env=unset" "$tmp/old-signed.trace"

checkout="$tmp/frozen checkout"
mkdir -p -- "$checkout/apps/web/node_modules/.bin" "$checkout/scripts/lib"
ln -s "$tmp/bin/unused-prerequisite" "$checkout/apps/web/node_modules/.bin/next"
ln -s "$tmp/bin/unused-prerequisite" "$checkout/apps/web/node_modules/.bin/playwright"
printf '%s\n' synthetic-pinned-fixture >"$checkout/scripts/lib/mock-fixture"
(cd -- "$checkout"; sha256sum scripts/lib/mock-fixture > scripts/lib/live-admission-lifecycle.sha256)

pass_preflight() {
    local mode=$1 log="$tmp/$1.trace" output="$tmp/$1.output"
    shift
    : >"$log"
    "${test_env[@]}" MOCK_LOG="$log" MOCK_CONTEXT_ENDPOINT="$selected" MOCK_ENGINE_VERSION='28.0.0' \
      DOCKER_HOST="$selected" bash "$candidate" "$@" >"$output" 2>&1 ||
      { printf 'No-start preflight failed for %s:\n' "$mode" >&2; cat -- "$output" >&2; exit 1; }
    grep -Fxq "Live prerequisites checked for $mode." "$output"
    grep -Fxq 'Preflight only: no test-port probes, fixture workspace, services or acceptance run.' "$output"
    grep -Fxq "server-probe|$selected|host-env=unset|context-env=unset" "$log"
    no_trace '^UNEXPECTED_' "$log"
}

pass_preflight canonical --preflight-only
pass_preflight library --library --preflight-only
pass_preflight admission-lifecycle --preflight-only --admission-lifecycle
grep -Fxq school-date-check "$tmp/admission-lifecycle.trace"
pass_preflight verified-applicant-status --verified-applicant-status --preflight-only
grep -Fxq compose-client-short "$tmp/verified-applicant-status.trace"
printf '%s\n' 17.0.13 >"$tmp/api-java-version"
probe old-api-java 'live acceptance requires Java 21 on PATH for the API runtime.' "$selected" '28.0.0' \
    bash "$candidate" --preflight-only
printf '%s\n' 21.0.13 >"$tmp/api-java-version"
printf '%s\n' 3.8.9 >"$tmp/maven-version"
probe old-maven 'live acceptance requires Maven 3.9+ running on Java 21.' "$selected" '28.0.0' \
    bash "$candidate" --preflight-only
printf '%s\n' 3.9.16 >"$tmp/maven-version"
printf '%s\n' 17.0.13 >"$tmp/maven-java-version"
probe old-maven-java 'live acceptance requires Maven 3.9+ running on Java 21.' "$selected" '28.0.0' \
    bash "$candidate" --preflight-only
printf '%s\n' 21.0.13 >"$tmp/maven-java-version"
probe maven-on-jre 'Maven selected a Java 21 runtime without a JDK compiler.' "$selected" '28.0.0' \
    JAVA_HOME="$tmp/JRE 21" bash "$candidate" --admission-lifecycle --preflight-only
printf '%s\n' 17.0.13 >"$tmp/maven-compiler-version"
probe wrong-maven-compiler 'Maven selected a JDK without a Java 21 compiler.' "$selected" '28.0.0' \
    bash "$candidate" --verified-applicant-status --preflight-only
printf '%s\n' 21.0.13 >"$tmp/maven-compiler-version"
probe expired-fixture 'admission lifecycle exact fixtures require school-local 2026-11-20 through 2027-09-25.' \
    "$selected" '28.0.0' MOCK_DATE_VALID=no bash "$candidate" --admission-lifecycle --preflight-only
printf '%s\n' synthetic-changed-fixture >"$checkout/scripts/lib/mock-fixture"
probe drifted-fixture 'exact V101–V103 signed fixture or helper changed.' "$selected" '28.0.0' \
    bash "$candidate" --preflight-only --admission-lifecycle
probe duplicate-preflight 'pass --preflight-only at most once.' "$selected" '28.0.0' \
    bash "$candidate" --preflight-only --preflight-only
probe conflicting-modes 'select at most one acceptance mode.' "$selected" '28.0.0' \
    bash "$candidate" --preflight-only --admission-lifecycle --verified-applicant-status
[[ ! -s $tmp/duplicate-preflight.trace && ! -s $tmp/conflicting-modes.trace ]]

printf 'Passed 19 mock-only live preflight cases; no daemon, container, or network was started.\n'
