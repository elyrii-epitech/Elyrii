# Database

Elyrii keeps all its data in one PostgreSQL 16 database. The pgvector extension adds the
memory search. This page covers starting it, changing it, upgrading an old one, and how
Elyrii stores what it remembers about a user.

## Start only the database

From the repository root:

```bash
docker compose -f docker_compose_postgres.yml up -d --build
```

This starts PostgreSQL, then a `db-migrate` container that applies the migrations and exits.
To check the result:

```bash
docker compose -f docker_compose_postgres.yml logs db-migrate
```

By default, the user and password are `postgres`, the database is `elyrii_db` and the port is
5432, open to this machine only. Change them with `DB_USER`, `DB_PASSWORD`, `DB_NAME` and
`DB_PORT`, in the environment or in a `.env` file.

`elyrii_server/docker-compose.yml` and `docker-compose-vm.yml` start the same database, with
the server or the whole stack around it.

- **Never run two of these files at the same time.** In a folder named `Elyrii`, they all use
  the volume `elyrii_pg_data`. Two PostgreSQL servers on the same files can corrupt them.
- **Deleting the volume deletes the data.** Recreating a container does not.

## What it holds

| Area | Tables |
|---|---|
| Accounts | `users`, `user_settings`, `tokens`, `revoked_access_tokens`, `oauth_accounts`, `email_verification_tokens`, `password_reset_tokens` |
| Chat | `chat_messages`, `deleted_chat_conversations` |
| Mood and journal | `mood_logs`, `journal_entries`, `journal_tags`, `journal_entry_tags`, `journal_media` |
| Challenges | `challenges`, `user_challenges`, `points_ledger`, `quest_generation_requests` |
| Coach, meditation and Home | `coach_journeys`, `coach_sessions`, `meditation_sessions`, `home_activities`, `home_commands` |
| Notifications | `notifications` |
| What Elyrii remembers | `user_context_facts`, `user_memories`, `memory_embeddings`, `conversation_summaries` |
| How it is prepared | `context_source_versions`, `context_source_events`, `context_extraction_jobs`, `context_extraction_keys`, `journal_extraction_jobs`, `conversation_summary_tasks`, `embedding_models`, `memory_embedding_jobs`, `embedding_backfills` |

The schema is written with Drizzle, in `elyrii_server/config/db/`.

## Migrations

`db-migrate` applies the missing migrations at each start, in one transaction: if one fails,
none is kept. To run it yourself, with the `DB_*` variables set:

```bash
cd elyrii_server && bun run db:migrate
```

### Order

**The number in a file name does not give the order.** Two branches were merged with the same
numbers, so 0006 to 0009 each exist twice. The order is the one of
`elyrii_server/migrations/meta/_journal.json`. Always use the full name:

| Order | Migration | Adds |
|---|---|---|
| 1 | `0000_existing_schema` | The tables that existed before migrations |
| 2 | `0001_three_context_storage` | Facts, memories, summaries and vectors |
| 3 | `0002_extraction_outbox` | Extraction jobs for chat messages |
| 4 | `0003_rolling_summaries` | Summary tasks |
| 5 | `0004_memory_embeddings_jobs` | Embedding models and jobs |
| 6 | `0005_brainy_mystique` | Forgotten messages stay forgotten |
| 7 | `0006_mood_context_suppression` | Same for mood records |
| 8 | `0007_journal_source_foundation` | The journal as a source of memories |
| 9 | `0008_journal_extraction` | Extraction jobs for journal notes |
| 10 | `0006_native_auth_recovery` | Password reset tokens |
| 11 | `0007_journal_mobile_contracts` | Journal pages, and protection against duplicate notes |
| 12 | `0008_chat_mobile_contracts` | Chat pages, links between a message and its reply, deleted conversations |
| 13 | `0009_coach_journeys` | Coach programmes |
| 14 | `0010_home_activities` | Home activities |
| 15 | `0009_journal_memory_expiry` | A journal memory can expire without its note being forgotten |
| 16 | `0011_quest_generation_requests` | Requests for AI challenges |
| 17 | `0012_quest_generation_cooldown` | When each request was made |
| 18 | `0013_password_changed_at` | Date of the last password reset |

### Add a migration

**Do not apply what `bun run db:generate` writes without checking it.** It compares the schema
with snapshot files that are not in the repository. On a fresh clone, it writes a migration
that creates every table again. The recent migrations were written by hand:

1. Change the schema in `config/db/`.
2. Write `migrations/<next number>_<name>.sql`.
3. Add it at the end of `_journal.json`, with a `when` **later than the last one**. Otherwise,
   databases that are up to date skip it.
4. Add it to the lists in `scripts/test-*.sh` if their tests need it: they apply migrations by
   name.
5. Run the [database test](#test-the-database).

Never edit a migration that was already applied. `bun run db:push` skips the migration
history: use it only on a database you can throw away.

## Upgrade a database created with `db:push`

The first migration describes the old schema. An old database must adopt it before it can
receive the others.

**1. Stop the server and back up**, before you change the PostgreSQL image:

```bash
docker compose -f docker_compose_postgres.yml exec -T postgres sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB"' > elyrii-before-context.sql
```

Use the Compose file, credentials and database name of your own deployment, and keep the same
ones in every step.

**2. Start PostgreSQL on the new image and rebuild its indexes.** The old image was based on
Alpine and the new one is based on Debian. They sort text differently, so the old text indexes
are out of order: searches can miss rows, and unique columns can accept duplicates. PostgreSQL
does not warn about it.

```bash
docker compose -f docker_compose_postgres.yml up -d postgres
```

```bash
docker compose -f docker_compose_postgres.yml exec -T postgres sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "REINDEX DATABASE;" -c "ALTER DATABASE \"$POSTGRES_DB\" REFRESH COLLATION VERSION;"'
```

You can also restore the backup into a new volume instead.

**3. Adopt the first migration, then apply the others:**

```bash
docker compose -f docker_compose_postgres.yml build db-migrate
```

```bash
docker compose -f docker_compose_postgres.yml run --rm db-migrate bun run db:baseline
```

```bash
docker compose -f docker_compose_postgres.yml run --rm db-migrate
```

`db:baseline` compares your tables, columns, constraints and indexes with the first
migration. If anything differs, it changes nothing: fix the difference, then try again. A
database that already has a migration history only needs `db:migrate`.

**4. Check that the migrations succeeded, then restart the server.** They can lock large
message tables for a while, so plan a quiet moment. To go back, restore the backup. Never
delete the original volume to retry.

## What Elyrii remembers

Elyrii collects facts and memories from the chat by default, but replies do not use them until
you turn on [persistent context](context-rollout.md). There are three layers:

| Layer | Tables | Content |
|---|---|---|
| Stable facts and preferences | `user_context_facts` | A named key and its value, read directly |
| The current conversation | `chat_messages`, `conversation_summaries` | The latest messages, and one summary per conversation |
| Past experiences | `user_memories`, `memory_embeddings` | Short texts, and the vectors used to search them |

Each fact or memory records:

- **Its origin**: `explicit` when the user said it, `inferred` when it was deduced.
- **Its source**: the chat message or the journal note, with its version. Deleting a message
  deletes what came from it. Editing or deleting a note retires what came from it: the rows
  stay, but are never used again.
- **Its status**: `active`, `superseded` or `deleted`. A user has only one active fact per key.

A memory also has three kinds of dates, which must not be confused:

| Column | Meaning |
|---|---|
| `event_at` | When it happened, if known |
| `valid_from`, `valid_until` | When it describes the user's situation |
| `expires_at` | When Elyrii must stop using it |

A short-term memory always expires: 48 hours after the message or the event, whichever came
first. Reads leave out expired rows at once, and a [cleanup job](context-lifecycle.md) deletes
them later. Foreign keys prevent a fact, a memory or a summary from pointing to another user's
data. They do not replace access checks: every query must also filter by the signed-in user.

Vectors come from `embeddinggemma:300m` and have 768 dimensions. The column accepts other
sizes, so another model can be added later. There is no approximate index: a search reads all
the vectors of the user.

### Writing to these tables

`ContextRepository` (`repository/context.repository.ts`) holds the base rules. Create it with a
user ID that comes from a verified token, never from a model's answer.

| Method | What it does |
|---|---|
| `createFact`, `replaceFact` | Adds a fact, or replaces the active one. Fails if another write changed it first |
| `createMemory`, `correctMemory` | Adds a memory, or replaces it with a new one and deletes the old vectors |
| `listEligibleFacts`, `listEligibleMemories` | Active and valid rows only. 100 by default, 200 at most |
| `getFact`, `getMemory` | One row of this user, even replaced or deleted. Returns `null` once it has expired |
| `putSummary`, `getSummary` | Writes or reads the summary of a conversation |
| `getRecentMessages` | The latest messages, oldest first, without the forgotten or expired ones |
| `putEmbedding`, `getEmbeddings` | Vectors of an active memory. A vector made for an older text is refused |
| `forgetAll` | Deletes everything Elyrii remembers about the user, and prevents it from coming back |

The running server mostly uses more specific repositories, for
[extraction](context-extraction.md), [summaries](rolling-summaries.md),
[vectors](memory-embeddings.md), [search](context-retrieval.md) and
[corrections](context-lifecycle.md). They follow the same rules. A correction made in the app
keeps the same ID, while `correctMemory` creates a new one.

## Test the database

```bash
bash elyrii_server/scripts/test-context-db.sh
```

This only needs Docker. It builds the migration image and runs in a temporary PostgreSQL, so it
never touches your data. It checks a new install, a repeated migration, the upgrade of an old
database, the refusal of a modified schema, and the storage rules above.
