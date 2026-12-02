#!/usr/bin/env bash
# Local-only acceptance with a fixed in-memory fixture, never a real school/API.
set -euo pipefail
cd "$(dirname "$0")/.."
web='http://127.0.0.1:3347'
api='http://127.0.0.1:8347'
ready() { curl -fsS --max-time 1 "$1" >/dev/null 2>&1; }
occupied() { curl -sS --max-time 1 "$1" >/dev/null 2>&1; }
if occupied "$web/" || occupied "$api/health"; then
  echo 'Acceptance loopback ports 3347 or 8347 are occupied. Stop the other listener and retry.' >&2
  exit 1
fi
test -f .next/server/server-reference-manifest.json || { echo 'Run npm run build first.' >&2; exit 1; }
logs="$(mktemp -d)"
apis= webs=
cleanup() {
  local result=$?
  for pid in "$apis" "$webs"; do
    if [[ -n "$pid" ]]; then
      kill "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
    fi
  done
  if (( result != 0 )); then
    tail -n 30 "$logs"/{api,web}.log >&2 || true
  fi
  rm -rf -- "$logs"
}
trap cleanup EXIT
env -i PATH="$PATH" HOME="$HOME" EDUVERSE_HOMEWORK_ACCEPTANCE=1 \
  node e2e/fixture.mjs >"$logs/api.log" 2>&1 & apis=$!
env -i PATH="$PATH" HOME="$HOME" NODE_ENV=production EDUVERSE_WEB_ORIGIN="$web" EDUVERSE_API_ORIGIN="$api" \
  EDUVERSE_ALLOW_LOCAL_HTTP=1 EDUVERSE_OIDC_ISSUER="$api" EDUVERSE_OIDC_CLIENT_ID=fixture \
  EDUVERSE_OIDC_CLIENT_SECRET=non-secret-test-value \
  EDUVERSE_SESSION_KEY="$(node -e "console.log(Buffer.alloc(32,93).toString('base64url'))")" \
  node node_modules/next/dist/bin/next start --hostname 127.0.0.1 --port 3347 >"$logs/web.log" 2>&1 & webs=$!
for _ in {1..30}; do
  if ready "$web/" && ready "$api/health"; then break; fi
  kill -0 "$apis" && kill -0 "$webs" || exit 1
  sleep 1
done
ready "$web/" && ready "$api/health" || exit 1
EDUVERSE_HOMEWORK_ACCEPTANCE=1 node --test qa-homework-lifecycle/homework-lifecycle.test.mjs
