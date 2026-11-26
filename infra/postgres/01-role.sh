#!/usr/bin/env bash
(
set -eu
# Called only when the local database volume is first initialized.
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" --set=app_password="$EDU_DB_PASSWORD" <<'SQL'
CREATE ROLE edu_app LOGIN NOSUPERUSER NOBYPASSRLS PASSWORD :'app_password';
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
SQL
)
