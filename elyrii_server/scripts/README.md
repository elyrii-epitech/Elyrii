# Server scripts

Run these commands from `elyrii_server/`. The database scripts read the `DB_*` variables, and
use `localhost:5432` by default.

## Database

| Script | Run it with | Role |
|---|---|---|
| `db-migrate.ts` | `bun run db:migrate` | Applies the missing migrations. Docker Compose runs it at each start |
| `db-baseline.ts` | `bun run db:baseline` | Adopts a database created with `db:push`, only if it matches the first migration. Read the [database guide](../../docs/server/database.md) first |
| `embedding-backfill.ts` | `bun scripts/embedding-backfill.ts` | Queues search vectors for existing memories. Modes: `resume` (default), `backfill`, `rebuild` and `retry`. See [memory embeddings](../../docs/server/memory-embeddings.md) |
| `journal-backfill.ts` | `bun scripts/journal-backfill.ts <user-id> [after] [limit]` | Queues the older notes of one user for extraction, one page at a time. Needs `JOURNAL_BACKFILL_ENABLED=true`. See [journal extraction](../../docs/server/journal-extraction.md) |
| `clean-avatars.ts` | `bun scripts/clean-avatars.ts [--delete]` | Lists the uploaded pictures that no account uses, and deletes them with `--delete`. See [avatars](../../docs/server/avatars.md#delete-pictures-that-nobody-uses) |

## Tests

| Script | Run it with | Role |
|---|---|---|
| `test-auth-profile-mood.sh` | `bun run test:journal`, `test:coach`, `test:home`… | Starts the server on a temporary PostgreSQL and tests its routes |
| `test-auth-backend.sh` | `bun run test:google-oauth`, `test:apple-oauth`, `test:password-reset` | Same idea, for sign-in and password reset |
| `test-chat.sh` | `bun run test:chat` | Same idea, with a local Kafka and a fake AI worker |
| `test-context-db.sh` | `bash scripts/test-context-db.sh` | Tests the migrations and the context storage in a temporary Docker container |
| `evaluate-context.sh` | `bash scripts/evaluate-context.sh` | Runs the test above, then checks the prompts that the AI bridge builds from its data. Needs Python and `elyrii_ai/requirements.txt` |
| `test-ai-proposal.ts` | `bun scripts/test-ai-proposal.ts <user-id> [request-id]` | Sends a fake AI challenge to your **local** server through Kafka |

The [server README](../README.md#tests) says what each test needs. The remaining files are
helpers, used by these scripts: `chat-fixture-worker.ts`, `prepare-mobile-fixture.ts`,
`quest-fixture-model.ts` and the `test-*.sql` files.

## API reference

`generate-docs.sh` runs TypeDoc, with the settings in `typedoc.json`. This folder has its own
`package.json`, so TypeDoc stays out of the server's dependencies.

| Command | Role |
|---|---|
| `bun run docs:build` | Generates the reference in `docs/api/` |
| `bun run docs:serve` | Serves it on `http://localhost:8080`, the same port as the Redpanda console |
| `bash scripts/generate-docs.sh clean` | Deletes the generated files |

When you add a module to the server, add it to `entryPoints` in `typedoc.json`.
