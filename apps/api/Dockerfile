# Build from the repository root: docker build -t eduverse-api:local apps/api
# Multi-platform manifests are pinned. Re-verify digests when updating Java or Maven.
FROM maven:3.9-eclipse-temurin-21-noble@sha256:99e61abcff91a9b1333463bd8451fb18495d6eba9250ac66a338b518f8278320 AS build
WORKDIR /workspace
COPY pom.xml ./
COPY src/main/ ./src/main/
# Integration verification is a separate PostgreSQL-backed CI job. Package the
# Spring Boot executable jar from source; never import targets from the host.
RUN mvn --batch-mode --no-transfer-progress -DskipTests package \
    && set -- target/school-api-*.jar \
    && test "$#" -eq 1 && test -f "$1" \
    && install -D -m 0444 "$1" /out/school-api.jar

FROM eclipse-temurin:21-jre-noble@sha256:54999a956a8bf8be9af0052790a6a832bf91a62fad3199fd194c3cc28057fc62 AS runtime
LABEL org.opencontainers.image.title="Eduverse School API"
RUN groupadd --gid 10001 eduverse \
    && useradd --uid 10001 --gid 10001 --home-dir /nonexistent --no-create-home --shell /usr/sbin/nologin eduverse \
    && command -v curl >/dev/null
WORKDIR /opt/eduverse
COPY --from=build /out/school-api.jar ./school-api.jar
USER 10001:10001
# Listen on the container network; EXPOSE does not publish a host port.
# Supply database, migration and OIDC settings at runtime, never at build time.
ENV HOME=/nonexistent \
    EDU_HTTP_BIND=0.0.0.0 \
    SERVER_SHUTDOWN=graceful
EXPOSE 8080
# Use the existing aggregate health endpoint. Keep the request on loopback
# even when the container has an outbound HTTP proxy configured.
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
    CMD test "$(curl --noproxy '*' --fail --silent --show-error --max-time 3 --output /dev/null --write-out '%{http_code}' "http://127.0.0.1:${SERVER_PORT:-8080}/actuator/health")" = 200
STOPSIGNAL SIGTERM
ENTRYPOINT ["java", "-jar", "/opt/eduverse/school-api.jar"]
