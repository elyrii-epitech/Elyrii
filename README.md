# Elyrii — Your personal AI companion

*End‑of‑Study Master Project – EPITECH Paris*

Elyrii is a mobile app for young people who feel isolated. It combines a caring AI
companion with a private journal, small daily challenges, guided programmes and meditation.
The app is in French. Elyrii replies in French or in English.

> *This repository is the final master‑level project of a student team in the EPITECH Paris
> PGE program.*

## Table of contents

- [Features](#features)
- [Architecture](#architecture)
- [Tech stack](#tech-stack)
- [Run it locally](#run-it-locally)
- [Tests](#tests)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [Licence](#licence)
- [Acknowledgements](#acknowledgements)

## Features

| Part of the app | What it does |
|---|---|
| Chat | Talk with Elyrii at any time. Emergency numbers are always one tap away |
| Mood and journal | Daily mood, private notes, search, text export, and a review by week, month or quarter |
| Challenges (*Défis*) | Small goals, some suggested by the AI. Each completed one grows a flower in a monthly garden |
| Coach | Guided programmes, one step at a time, that can be paused |
| Meditation (*Méditer*) | Breathing and meditation sessions, with sound |
| Mascot | Elyrii is a 3D companion with outfits to unlock |
| Account | Email and password, or Google and Apple when they are configured. A demo works without an account, but without the chat. Data can be exported or deleted from the app |

**Privacy.** Passwords are hashed with Argon2id. On the phone, notes and chats are encrypted
with a key kept in the Keychain or Keystore. The model runs on our own machine, so messages
are not sent to an outside AI provider. They are **not** end‑to‑end encrypted: the server has
to read them to generate a reply. The server also notes facts and memories from the chat.
Replies do not use them unless you [turn that on](docs/server/context-rollout.md).

## Architecture

```text
Flutter app (Android, iOS)
        |
        |  HTTP and WebSocket
        v
Hono server (Bun)  <------->  PostgreSQL 16 + pgvector
        |
        |  Kafka topics (Redpanda)
        v
Python AI workers  <------->  Ollama: Mistral + LoRA adapter
```

The server is one application, split into modules: auth, chat, coach, context, journal,
meditation, notification, quest and user. Replies and other AI jobs go through Kafka, so a
slow model does not block the server.

| Folder | Content |
|---|---|
| `elyrii_app/` | Flutter app |
| `elyrii_server/` | API server and database migrations |
| `elyrii_ai/` | AI workers, training and evaluation |
| `docs/` | Documentation site (MkDocs) |
| `scripts/` | App checks, HTTPS setup and mascot tools |

## Tech stack

| Layer | Technology |
|---|---|
| App | Flutter 3.47.4, Dart 3.13.3 |
| Server | TypeScript 5, Bun, Hono, Drizzle ORM |
| Sign‑in | JWT, Argon2id, optional Google and Apple sign‑in |
| Database | PostgreSQL 16 with pgvector |
| Messaging | Kafka protocol, served by Redpanda |
| AI | Mistral Nemo 12B with a LoRA adapter, served by Ollama. Workers in Python |
| Containers | Docker and Docker Compose |
| CI/CD | GitHub Actions |

## Run it locally

You need:

- **Docker** with Compose
- **Flutter 3.47.4 / Dart 3.13.3**, pinned in `elyrii_app/.fvmrc`
- **[Ollama](https://ollama.com)**, for the chat replies

```bash
git clone https://github.com/elyrii-epitech/Elyrii.git
```

**1. Start the server.** This also starts PostgreSQL, applies the migrations and starts
Kafka. The API listens on port 3000.

```bash
cd elyrii_server && docker compose up --build
```

**2. Start the AI**, in another terminal. Without this step, the app works but Elyrii does
not reply.

```bash
ollama pull mistral
```

```bash
cd elyrii_ai && docker compose up --build
```

On Linux, Ollama must also accept connections from the containers: see
[run it locally](elyrii_ai/docs/hosting.md#run-it-locally).

**3. Start the app**, on an Android emulator or an iOS simulator:

```bash
cd elyrii_app && flutter pub get --enforce-lockfile
```

```bash
cd elyrii_app && flutter run
```

The app finds the server by itself. For a physical phone or another address, see the
[mobile development guide](docs/mobile/development.md).

**Other cases:**

- To start only the database: `docker compose -f docker_compose_postgres.yml up`.
- To keep a database created earlier with `db:push`, read the
  [database guide](docs/server/database.md) first.
- To deploy the whole stack on one machine, follow the
  [hosting guide](elyrii_ai/docs/hosting.md).

## Tests

| Part | Command | Notes |
|---|---|---|
| Server | `cd elyrii_server && bun install && bun test` | Needs [Bun](https://bun.sh). Database tests skip themselves |
| Server, with a database | `bun run test:journal`, `test:coach`, `test:chat`… | The full list is in `elyrii_server/package.json`. Each one starts a temporary PostgreSQL, so `initdb` and `pg_ctl` must be installed |
| AI | `python -m unittest discover -s elyrii_ai/test -p "test_*.py"` | Python 3.12, after `pip install -r elyrii_ai/requirements.txt` |
| App | `bash scripts/flutter_ci_check.sh` | Format, design rules, static analysis and tests, as in CI |

GitHub Actions builds the server image on every pull request. It also runs the app checks
when `elyrii_app/` changes, and the AI tests when `elyrii_ai/` changes. **The server's own
tests do not run in CI yet**: run them before you open a pull request.

## Documentation

The site is published at
[elyrii-epitech.github.io/Elyrii](https://elyrii-epitech.github.io/Elyrii). The same pages are
in this repository:

- [Mobile app](docs/mobile/index.md)
- [Server](docs/server/index.md)
- [AI](elyrii_ai/docs/index.md)

## Contributing

1. Create a branch from `dev`: `feature/<you>/<topic>`, `fix/<you>/<topic>` or
   `docs/<you>/<topic>`.
2. Use [conventional commits](https://www.conventionalcommits.org), such as
   `feat(chat): …`, `fix(mobile): …` or `docs: …`.
3. Update the documentation and the tests with the code.
4. Open a pull request to `dev`. The repository rules ask for four approving reviews, and a
   new push cancels earlier approvals.

A release merges `dev` into `main`.

## Licence

**No licence has been chosen yet.** Until a `LICENSE` file is added, default copyright
applies: the code cannot be reused without the authors' permission.

Two of the datasets used to train the adapter are limited to non‑commercial use. See
[training data](elyrii_ai/docs/training.md#data).

## Acknowledgements

- **EPITECH Paris**, for the academic framework and mentorship.
- **Mistral AI**, for its open models.
- The authors of the [training datasets](elyrii_ai/docs/training.md#data).
- The open‑source libraries listed in `package.json`, `pubspec.yaml` and the Python
  requirements files.

If you find a problem, open an issue on GitHub.
