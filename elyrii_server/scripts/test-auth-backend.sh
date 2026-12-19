#!/usr/bin/env bash
# Backend-only auth tests, using a disposable PostgreSQL cluster and no .env file.
set -euo pipefail
cd "$(dirname "$0")/.."
postgres_bin="${POSTGRES_BINDIR:-$(pg_config --bindir)}"
runtime="$(mktemp -d "${TMPDIR:-/tmp}/elyrii-auth-backend.XXXXXX")"
export NODE_ENV=test DB_HOST=127.0.0.1 DB_PORT="${AUTH_TEST_DB_PORT:-15449}"
export DB_USER=integration_test DB_PASSWORD=fixture-local-only DB_NAME=elyrii_auth_test
export SECRET_KEY=local-auth-test-secret REFRESH_SECRET_KEY=local-auth-test-refresh-secret
export REQUIRE_EMAIL_VERIFICATION=false AUTH_BACKEND_INTEGRATION=1
cleanup() {
    result=$?
    trap - EXIT INT TERM
    "$postgres_bin/pg_ctl" -D "$runtime/data" -m fast -w stop >/dev/null 2>&1 || true
    echo "Disposable auth database stopped; diagnostics: $runtime"
    exit "$result"
}
trap cleanup EXIT INT TERM
if lsof -nP -iTCP:"$DB_PORT" -sTCP:LISTEN >/dev/null; then
    echo 'Choose an unused AUTH_TEST_DB_PORT.' >&2
    exit 1
fi
"$postgres_bin/initdb" -D "$runtime/data" --username="$DB_USER" --auth=trust --encoding=UTF8 --locale=C >/dev/null
"$postgres_bin/pg_ctl" -D "$runtime/data" -l "$runtime/postgres.log" -o "-h 127.0.0.1 -p $DB_PORT -c unix_socket_directories='' -c timezone=UTC" -w start >/dev/null
"$postgres_bin/createdb" -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" "$DB_NAME"
for migration in migrations/0000_existing_schema.sql migrations/0006_native_auth_recovery.sql migrations/0013_password_changed_at.sql; do
    "$postgres_bin/psql" -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -v ON_ERROR_STOP=1 -q -f "$migration"
done
"$postgres_bin/psql" -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -v ON_ERROR_STOP=1 -q -c 'ALTER TABLE users ADD COLUMN context_generation integer DEFAULT 0 NOT NULL'
bun --no-env-file test --timeout 30000 "$@"
