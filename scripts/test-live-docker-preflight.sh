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
for prerequisite in java mvn openssl curl npm node flutter; do
    ln -s unused-prerequisite "$tmp/bin/$prerequisite"
done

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

printf 'Passed 6 mock-only Docker preflight cases; no daemon, container, or network was started.\n'
