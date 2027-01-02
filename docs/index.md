# Elyrii

Elyrii is a mobile app for young people who feel isolated. It combines a caring AI companion
with a private journal, small daily challenges, guided programmes and meditation. The app is
in French, and Elyrii replies in French or in English. It is the end-of-study project of a
student team at EPITECH Paris.

This site explains how Elyrii is built and how to work on it:

| Section | What you will find |
|---|---|
| [Mobile](mobile/index.md) | The Flutter app: development, screens, design system, accessibility and releases |
| [Server](server/index.md) | The API: database, accounts, features and the memory of Elyrii |
| [AI](ai/index.md) | The AI workers and the model: hosting, training and evaluation |

## Overview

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

- **The app** only talks to the server.
- **The server** checks the session and saves everything: accounts, notes, moods, chats,
  challenges. It is one application, split into modules.
- **The AI workers** write the chat replies, suggest challenges, and look for facts worth
  remembering. They never write to the database: they send their results back through Kafka,
  and the server checks them first.

## Technical choices

| Choice | What it gives |
|---|---|
| Flutter | One codebase for Android and iOS |
| Bun and Hono | One TypeScript server for HTTP and WebSocket. It replaced several separate services |
| PostgreSQL with pgvector | Accounts, content and memory search in the same database |
| Kafka protocol, with Redpanda | AI jobs run outside the server, so a slow model does not block the app |
| Ollama on our own machine | Messages are not sent to an outside AI provider |
| Mistral with a LoRA adapter | An open model that we train for Elyrii's tone, in French and in English |

## Getting started

1. Run the whole project with the
   [steps in the README](https://github.com/elyrii-epitech/Elyrii#run-it-locally).
2. Then read the guide for the part you work on:
    - Mobile: [development](mobile/development.md)
    - Server: [server README](https://github.com/elyrii-epitech/Elyrii/tree/main/elyrii_server)
      and [database](server/database.md)
    - AI: [run it locally](ai/hosting.md#run-it-locally) and [training](ai/training.md)
3. Before you open a pull request, read
   [Contributing](https://github.com/elyrii-epitech/Elyrii#contributing).

To preview this site while you write, run this from the root of the repository:

```bash
pip install mkdocs mkdocs-material
```

```bash
mkdocs serve
```

The *Generated Docs* pages are only added when the site is published, with the latest API
references built on `main`. In a preview, warnings about `api/index.md` are normal.
