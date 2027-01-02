# Elyrii server

The server is one application, written in TypeScript with [Hono](https://hono.dev) and run
by [Bun](https://bun.sh). It answers the app over HTTP and a WebSocket, stores everything in
PostgreSQL, and gives the slow AI work to Python workers through Kafka.

To start it, change its settings or run its tests, follow the
[server README](https://github.com/elyrii-epitech/Elyrii/tree/main/elyrii_server). When it
runs, `/swagger` shows most of the HTTP routes. The workers have
[their own section](../ai/index.md).

## Database

- [Database](database.md): start PostgreSQL, apply or add a migration, test

## Accounts

- [Accounts, profile and mood](frontend-auth-profile-mood.md): sign-up, sessions, activation
  email, profile and daily mood
- [Avatars](avatars.md): where uploaded pictures are stored, when they are deleted, and the
  first update of a server that already has some
- [Sign in with Google](google-oauth.md)
- [Password reset](password-reset.md): code by email, SMTP or webhook, and
  [HTTPS on a VPS](password-reset.md#https-for-a-vps-ip-or-domain)

## Features of the app

- [Home](frontend-home.md)
- [Chat](frontend-chat.md)
- [Journal](frontend-journal.md)
- [Challenges](frontend-challenges.md) and [challenge generation](quest-generation.md)
- [Coach](frontend-coach.md)
- [Meditation](frontend-meditation.md)
- [Settings and account export](frontend-settings.md)

## Memory

Elyrii can remember facts, preferences and events, and use them in a later reply:

```text
chat message or journal note
        |
        |  extraction by an AI worker, checked by the server
        v
facts and memories  -->  embeddings (search by meaning)
        |                        |
        +-----------+------------+
                    v
   context retrieval  <--  conversation summary, latest mood
                    |
                    v
        prompt of the next reply
```

**By default, Elyrii extracts and remembers nothing.** `ENABLE_PERSISTENT_CONTEXT=true`
starts the extraction from chat and lets replies use what is stored. The other steps also
have their own switch.

| Guide | What it covers | Default |
|---|---|---|
| [Context extraction](context-extraction.md) | Facts and memories found in chat | Follows persistent context |
| [Journal sources](journal-source-foundation.md) | How a memory keeps its link to a note | Always recorded |
| [Journal extraction](journal-extraction.md) | Facts and memories found in the journal | Off, failed its quality review |
| [Rolling summaries](rolling-summaries.md) | One summary per conversation | Off |
| [Memory embeddings](memory-embeddings.md) | Vectors used to search memories | Off |
| [Context retrieval](context-retrieval.md) | Choosing what matters for a message | Follows persistent context |
| [Journal recall](journal-recall.md) | Using journal memories in replies | Off, failed its live reviews |
| [Context rollout](context-rollout.md) | Persistent context, mood context and prompt limits | Off |
| [Context lifecycle](context-lifecycle.md) | Reading, correcting, forgetting and cleaning up | Routes on. Cleanup is on in the VM stack |
