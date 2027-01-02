#!/usr/bin/env bash
# Starts only disposable local services; never reads a production .env.
set -euo pipefail
cd "$(dirname "$0")/.."
postgres_bin="${POSTGRES_BINDIR:-$(pg_config --bindir)}"
runtime="$(mktemp -d "${TMPDIR:-/tmp}/elyrii-auth-profile-mood.XXXXXX")"
export DB_HOST=127.0.0.1 DB_PORT="${MOBILE_TEST_DB_PORT:-15448}"
export DB_USER=integration_test DB_PASSWORD=fixture-local-only DB_NAME=elyrii_frontend_test
export NODE_ENV=test PORT="${MOBILE_TEST_API_PORT:-3188}"
export SECRET_KEY=local-auth-integration-secret REFRESH_SECRET_KEY=local-auth-refresh-integration-secret
export REQUIRE_EMAIL_VERIFICATION=false ENABLE_KAFKA_CONSUMERS=false KAFKAJS_NO_PARTITIONER_WARNING=1
export AUTH_PROFILE_MOOD_INTEGRATION=1 MOBILE_TEST_API_URL="http://127.0.0.1:$PORT"
export JOURNAL_INTEGRATION=1
# Uploaded pictures go with the other temporary files, not in the checkout.
export AVATAR_UPLOAD_DIR="$runtime/avatars"
# Challenge fixtures create proposals directly; the route is disabled everywhere else.
export ALLOW_DIRECT_QUEST_PROPOSALS=true
unset PASSWORD_RESET_MAIL_WEBHOOK PASSWORD_RESET_MAIL_SECRET EMAIL_VERIFICATION_MAIL_WEBHOOK EMAIL_VERIFICATION_MAIL_SECRET
api_pid=""
broker_id=""
worker_pid=""
model_pid=""
cleanup() {
    result=$?
    trap - EXIT INT TERM
    for pid in "$api_pid" "$worker_pid" "$model_pid"; do
        if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
    done
    if [[ -n "$broker_id" ]]; then docker stop -t 3 "$broker_id" >/dev/null || true; fi
    "$postgres_bin/pg_ctl" -D "$runtime/data" -m fast -w stop >/dev/null 2>&1 || true
    if [[ "$result" -ne 0 ]]; then tail -80 "$runtime/api.log" 2>/dev/null || true; fi
    echo "Local services stopped; diagnostics: $runtime"
    exit "$result"
}
trap cleanup EXIT INT TERM
if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null ||
   lsof -nP -iTCP:"$DB_PORT" -sTCP:LISTEN >/dev/null; then
    echo "Choose unused MOBILE_TEST_API_PORT and MOBILE_TEST_DB_PORT values." >&2
    exit 1
fi
"$postgres_bin/initdb" -D "$runtime/data" --username="$DB_USER" --auth=trust --encoding=UTF8 --locale=C >/dev/null
"$postgres_bin/pg_ctl" -D "$runtime/data" -l "$runtime/postgres.log" -o "-h 127.0.0.1 -p $DB_PORT -c timezone=UTC" -w start >/dev/null
"$postgres_bin/createdb" -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" "$DB_NAME"
psql_fixture=("$postgres_bin/psql" -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -v ON_ERROR_STOP=1 -q)
# Mobile fixture uses the context columns read by the user, mood and journal
# repositories. The pgvector/AI migration suite is a separate check.
"${psql_fixture[@]}" -f migrations/0000_existing_schema.sql
"${psql_fixture[@]}" -c '
    ALTER TABLE mood_logs ADD COLUMN context_suppressed boolean DEFAULT false NOT NULL;
    ALTER TABLE journal_entries ADD COLUMN context_revision integer DEFAULT 1 NOT NULL,
        ADD COLUMN context_suppressed boolean DEFAULT false NOT NULL;'
"${psql_fixture[@]}" -f migrations/0006_native_auth_recovery.sql
"${psql_fixture[@]}" -f migrations/0007_journal_mobile_contracts.sql
"${psql_fixture[@]}" -f migrations/0009_coach_journeys.sql
"${psql_fixture[@]}" -f migrations/0010_home_activities.sql
"${psql_fixture[@]}" -f migrations/0011_quest_generation_requests.sql
"${psql_fixture[@]}" -f migrations/0012_quest_generation_cooldown.sql
"${psql_fixture[@]}" -f migrations/0013_password_changed_at.sql
if [[ "${QUEST_INTEGRATION:-0}" == 1 ]]; then
    # The real API also starts its extraction consumer when Kafka is enabled.
    bun --no-env-file scripts/prepare-chat-fixture.ts "$runtime/context.sql"
    "${psql_fixture[@]}" -f "$runtime/context.sql" -f migrations/0002_extraction_outbox.sql \
        -c 'ALTER TABLE context_extraction_jobs ADD COLUMN source_revision integer DEFAULT 1 NOT NULL'
    unset REDPANDA_URL REDPANDA_HOST KAFKA_BROKER_URL
    export ENABLE_KAFKA_CONSUMERS=true KAFKA_BROKER="127.0.0.1:${QUEST_TEST_KAFKA_PORT:-19092}"
    broker_id=$(docker run --rm -d -p "$KAFKA_BROKER:9092" docker.redpanda.com/redpandadata/redpanda:latest \
        redpanda start --overprovisioned --smp 1 --memory 1G --reserve-memory 0M --check=false \
        --kafka-addr PLAINTEXT://0.0.0.0:9092 --advertise-kafka-addr "PLAINTEXT://$KAFKA_BROKER")
    for attempt in {1..60}; do
        if docker exec "$broker_id" rpk cluster info -X brokers=localhost:9092 >/dev/null 2>&1; then break; fi
        sleep 0.3
    done
    if ! docker exec "$broker_id" rpk cluster info -X brokers=localhost:9092 >/dev/null 2>&1; then
        echo "Redpanda broker failed to start." >&2; docker logs "$broker_id" 2>&1 | tail -40; exit 1
    fi
    if [[ "${MOBILE_TEST_SCOPE:-}" == quest-garden-live ]]; then
        export AI_BASE_URL="${AI_BASE_URL:-http://127.0.0.1:11434}" AI_MODEL="${AI_MODEL:?Set AI_MODEL to the installed Ollama model}"
        bun --no-env-file run scripts/quest-fixture-model.ts
    else
        export AI_BASE_URL="http://127.0.0.1:${QUEST_TEST_MODEL_PORT:-11593}" AI_MODEL=quest-fixture
        bun --no-env-file run scripts/quest-fixture-model.ts >"$runtime/model.log" 2>&1 &
        model_pid=$!
        for attempt in {1..100}; do
            if ! kill -0 "$model_pid" 2>/dev/null; then cat "$runtime/model.log"; exit 1; fi
            if curl -fs "$AI_BASE_URL/health" >/dev/null; then break; fi
            sleep 0.2
        done
        curl -fs "$AI_BASE_URL/health" >/dev/null
    fi
    "${QUEST_PYTHON:-python3}" -B ../elyrii_ai/quest_worker.py >"$runtime/worker.log" 2>&1 &
    worker_pid=$!
else
    "${psql_fixture[@]}" -c 'ALTER TABLE users ADD COLUMN context_generation integer DEFAULT 0 NOT NULL'
fi
bun --no-env-file run index.ts >"$runtime/api.log" 2>&1 &
api_pid=$!
ready=false
for attempt in {1..50}; do
    if [[ -n "$worker_pid" ]] && ! kill -0 "$worker_pid" 2>/dev/null; then cat "$runtime/worker.log"; exit 1; fi
    if curl --silent --fail "$MOBILE_TEST_API_URL/auth/health" >/dev/null &&
       { [[ -z "$worker_pid" ]] || grep -q 'Consumer has joined.*"groupId":"quest-service"' "$runtime/api.log"; }; then ready=true; break; fi
    if ! kill -0 "$api_pid" 2>/dev/null; then break; fi
    sleep 0.2
done
if [[ "$ready" != true ]]; then echo "Local API failed to start." >&2; exit 1; fi
if [[ "${MOBILE_TEST_SCOPE:-}" == home ]]; then
    export HOME_INTEGRATION=1
    bun --no-env-file test --timeout 30000 modules/user/home-connected.integration.test.ts
    flutter_connected_tests=(test/frontend/home_connected_test.dart)
    ios_connected_test=integration_test/home_connected_test.dart
elif [[ "${MOBILE_TEST_SCOPE:-}" == settings ]]; then
    export SETTINGS_INTEGRATION=1
    bun --no-env-file test --timeout 30000 modules/user/settings-connected.integration.test.ts
    flutter_connected_tests=(test/frontend/settings_connected_test.dart)
    ios_connected_test=integration_test/settings_connected_test.dart
elif [[ "${MOBILE_TEST_SCOPE:-}" == coach ]]; then
    export COACH_INTEGRATION=1
    bun --no-env-file test --timeout 30000 modules/coach/coach-connected.integration.test.ts
    flutter_connected_tests=(test/frontend/coach_connected_test.dart)
    ios_connected_test=integration_test/coach_connected_test.dart
elif [[ "${MOBILE_TEST_SCOPE:-}" == meditation ]]; then
    export MEDITATION_INTEGRATION=1
    bun --no-env-file test --timeout 30000 modules/meditation/meditation-connected.integration.test.ts
    flutter_connected_tests=(test/frontend/meditation_connected_test.dart)
    ios_connected_test=integration_test/meditation_connected_test.dart
elif [[ "${MOBILE_TEST_SCOPE:-}" == challenges ]]; then
    export CHALLENGES_INTEGRATION=1
    bun --no-env-file test --timeout 30000 modules/quest/challenges-connected.integration.test.ts
    flutter_connected_tests=(test/frontend/challenges_connected_test.dart)
    ios_connected_test=integration_test/challenges_connected_test.dart
elif [[ "${MOBILE_TEST_SCOPE:-}" == quest-garden-live ]]; then
    # QUEST_INTEGRATION=1 enables the generation block of this test.
    flutter_connected_tests=(test/frontend/challenges_connected_test.dart)
else
    bun --no-env-file test --timeout 30000 modules/user/auth-profile-mood.integration.test.ts modules/user/avatar-files.integration.test.ts modules/auth/auth-database.integration.test.ts modules/journal/journal-connected.integration.test.ts
    flutter_connected_tests=(test/frontend/auth_profile_mood_connected_test.dart test/frontend/journal_connected_test.dart)
    ios_connected_test=integration_test/auth_profile_mood_test.dart
fi
if [[ "${RUN_FLUTTER_CONNECTED_TEST:-1}" == 1 || "${MOBILE_TEST_SCOPE:-}" == quest-garden-live ]]; then
    (cd ../elyrii_app && flutter test --no-pub "${flutter_connected_tests[@]}" \
        --dart-define=QUEST_INTEGRATION="${QUEST_INTEGRATION:-0}" \
        --dart-define=ELYRII_API_URL="$MOBILE_TEST_API_URL" \
        --dart-define=MOBILE_API_INTEGRATION=true --dart-define=MOBILE_TEST_API_URL="$MOBILE_TEST_API_URL")
fi
if [[ -n "${IOS_SIMULATOR_UDID:-}" && "${MOBILE_TEST_SCOPE:-}" != quest-garden-live ]]; then
    (cd ../elyrii_app && flutter test --no-pub "${IOS_CONNECTED_TEST:-$ios_connected_test}" \
        -d "$IOS_SIMULATOR_UDID" --dart-define=ELYRII_ENV=development --dart-define=ELYRII_API_URL="$MOBILE_TEST_API_URL" \
        --dart-define=HOLD_CHALLENGES_QA_FRAME="${HOLD_CHALLENGES_QA_FRAME:-false}" \
        --dart-define=HOLD_MEDITATION_QA_FRAME="${HOLD_MEDITATION_QA_FRAME:-false}" \
        --dart-define=HOLD_COACH_QA_FRAME="${HOLD_COACH_QA_FRAME:-false}" \
        --dart-define=HOLD_SETTINGS_QA_FRAME="${HOLD_SETTINGS_QA_FRAME:-false}" \
        --dart-define=HOLD_HOME_QA_FRAME="${HOLD_HOME_QA_FRAME:-false}")
fi
