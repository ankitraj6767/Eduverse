# syntax=docker/dockerfile:1.29.0@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# Build context: apps/web (e.g. docker build -f apps/web/Dockerfile apps/web).
# Pin the official Node LTS multi-platform index; update tag and digest together.
FROM docker.io/library/node:24.22.3-bookworm-slim@sha256:873f586f3794f52281bd039bf02c048a0be08fde619338f9941bad1eb6b34530 AS base

FROM base AS build
ENV NEXT_TELEMETRY_DISABLED=1
RUN install -d -o 1000 -g 1000 /app
WORKDIR /app
USER 1000:1000
COPY --chown=1000:1000 package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY --chown=1000:1000 . ./
# No sign-in settings, database, API, or external assets are required to compile.
RUN --network=none mkdir -p public \
    && npm run build \
    && npm run typecheck \
    && test -f .next/standalone/server.js \
    && test -d .next/static \
    && test ! -d .next/standalone/node_modules/@playwright \
    && test ! -d .next/standalone/node_modules/playwright

FROM base AS runtime
LABEL org.opencontainers.image.title="Eduverse Web"
ENV NODE_ENV=production \
    NEXT_TELEMETRY_DISABLED=1 \
    HOSTNAME=0.0.0.0 \
    PORT=3000
WORKDIR /app
COPY --from=build /app/.next/standalone/ ./
COPY --from=build /app/.next/static/ ./.next/static/
COPY --from=build /app/public/ ./public/
# Application files remain root-owned; only the framework's runtime cache is writable.
RUN install -d -o 1000 -g 1000 -m 0750 /app/.next/cache
USER 1000:1000
EXPOSE 3000
# Local liveness only: the public home page exposes no private API or dependency status.
# Supply API and OIDC URLs and secrets at runtime, never as build arguments.
HEALTHCHECK --interval=30s --timeout=3s --start-period=15s --retries=3 \
  CMD ["node", "-e", "fetch('http://127.0.0.1:' + (process.env.PORT || 3000) + '/', {method:'HEAD', signal:AbortSignal.timeout(1800), redirect:'error'}).then(r=>process.exit(r.status===200?0:1),()=>process.exit(1))"]
CMD ["node", "server.js"]
