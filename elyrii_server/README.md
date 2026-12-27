# Elyrii server

One Bun application, built with Hono. It serves the HTTP API and the chat WebSocket, stores
the data in PostgreSQL, and sends AI work to the
[Python workers](../elyrii_ai/docs/index.md) through Kafka.

## Start it

```bash
cd elyrii_server && docker compose up --build
```

This starts PostgreSQL, applies the migrations, then starts Kafka (Redpanda) and the server.

| Address | What it is |
|---|---|
| `http://localhost:3000` | API and WebSocket (`PORT`) |
| `http://localhost:3000/swagger` | List of the routes, to try them in a browser |
| `http://localhost:8080` | Redpanda console, to look at the Kafka topics |
| `localhost:5432` | PostgreSQL, from this machine only (`DB_PORT`) |

Elyrii only replies when the AI workers run too: see
[run it locally](../elyrii_ai/docs/hosting.md#run-it-locally).

### Restart at each change

To work on the server without rebuilding its image, run only the database in Docker:

```bash
cd elyrii_server && docker compose up -d postgres db-migrate
```

```bash
cd elyrii_server && bun install && SECRET_KEY=dev REFRESH_SECRET_KEY=dev-refresh bun run dev
```

Everything works this way except the chat and AI suggestions. They need Kafka, which this
Compose file only makes reachable from the other containers.

## Modules

| Module | Route | Role |
|---|---|---|
| `auth` | `/auth` | Registration, sign-in, email verification, password reset |
| `user` | `/user` | Profile, mood, settings, mascot, Home activities, export, account deletion |
| `chat` | `/chat` | WebSocket, conversations and history. `/internal/chat-context` gives the AI bridge the current context |
| `journal` | `/journal` | Notes, tags and media |
| `quest` | `/challenge` | Challenges, AI suggestions and completion |
| `coach` | `/coach` | Guided programmes and their steps |
| `meditation` | `/meditation` | Catalog and sessions |
| `notification` | `/notifications` | In-app notifications |
| `context` | `/context` | Facts, memories and summaries, and what the user can correct or forget |

Every module has a `/health` route, except `context`.

## Settings

Local use needs no settings. These are the main ones:

| Variable | Default | Role |
|---|---|---|
| `SECRET_KEY`, `REFRESH_SECRET_KEY` | public values in Compose | Sign the access and refresh tokens. **Change them on any shared server** |
| `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`, `DB_NAME` | local PostgreSQL | Database |
| `KAFKA_BROKER`, or `REDPANDA_HOST` and `REDPANDA_PORT` | `localhost:9092` | Kafka |
| `ENABLE_KAFKA_CONSUMERS` | `false` | Turns on chat replies and AI jobs. Always on when `NODE_ENV` is `development` or `production` |
| `PUBLIC_URL` | none | Public address, used in links sent by email and in avatar addresses |
| `CORS_ORIGIN` | every origin | Allowed browser origins, separated by commas |
| `APPLE_CLIENT_ID` | none | Client ID accepted in Apple tokens: the bundle ID of the iOS app, `com.eip.elyrii`. Apple sign-in answers `503` without it |
| `REQUIRE_EMAIL_VERIFICATION` | `false` | Asks new users to confirm their email. Always on when `NODE_ENV` is `production` |
| `AVATAR_UPLOAD_DIR` | `./uploads/avatars` | Where avatars are stored |

- **A Compose file only passes the variables it lists.** Add a new one there first.
- **Uploaded pictures are kept in a Docker volume**, so recreating the container does not delete
  them. The first update of a server that already has some needs
  [extra steps](../docs/server/avatars.md).

These features have their own guides: [email](../docs/server/password-reset.md),
[Google sign-in](../docs/server/google-oauth.md) and
[personalised replies](../docs/server/context-rollout.md).

## Database

The schema is in `config/db/`, and each change needs a migration in `migrations/`. Write it
by hand: on a fresh clone, `bun run db:generate` writes one that creates every table again.
Follow [Add a migration](../docs/server/database.md#add-a-migration), then apply it with
`bun run db:migrate`.

Use `db:push` only on a database you can throw away: it does not record migrations. The
[database guide](../docs/server/database.md) explains how to upgrade a database created
with it.

## Tests

```bash
cd elyrii_server && bun install && bun test
```

Tests that need a database skip themselves. To run those, use the scripts below. Each one
starts a temporary PostgreSQL, then stops it. They need PostgreSQL installed on your machine
(`pg_config`, `initdb`, `pg_ctl`) and `lsof`:

| Script | Covers |
|---|---|
| `test:auth-profile-mood`, `test:journal` | Accounts, profile, uploaded pictures, mood and journal. Both names run the same tests |
| `test:challenges`, `test:coach`, `test:meditation`, `test:settings`, `test:home` | One part of the app each |
| `test:google-oauth`, `test:apple-oauth`, `test:password-reset` | Google sign-in, Apple sign-in, password reset |
| `test:chat` | Chat over Kafka. Also needs the Kafka command-line tools and `rg` (ripgrep) |
| `test:quest-generation` | AI suggestions with a fake model. Also needs Docker |
| `test:quest-garden-live` | The same with a real Ollama model, named in `AI_MODEL` |

The migrations and the context storage have their own test, which only needs Docker:

```bash
bash elyrii_server/scripts/test-context-db.sh
```

The [scripts README](scripts/README.md) describes the other scripts.

## API reference

`bun run docs:build` generates a reference of the code in `docs/api/`, which is not
committed. `bun run docs:serve` opens it on port 8080. The Redpanda console uses the same
port, so stop it first.

## Folders

```text
elyrii_server/
├── index.ts, main.ts   Entry point, and the list of routes
├── seed.ts             Adds the built-in challenges at startup
├── config/             Database schema and Kafka connection
├── middleware/         Authentication
├── migrations/         Database migrations
├── modules/            One folder per module
├── repository/         Database access
├── utils/              Shared functions
├── scripts/            Maintenance, tests and API reference
└── docs/               Landing page of the API reference
```

More guides are in the [server documentation](../docs/server/index.md).
