# F27 challenge generation

The server registers a request with `QuestRepository.registerGenerationRequest`.
`getGenerationJob(userId, requestId)` returns a v1 job only for the owner of an
unfulfilled request. The job carries the registered version, request ID and user ID
plus a context containing the saved wellness goal, display language and two
rolling seven-day counts. The worker consumes `elyrii.ai.quest-requests.v1`
and publishes the v1 result to `elyrii.ai.quest-proposals` keyed by request ID.
The server validates the result and persists it through the #291 transaction.
Dispatch from the Challenges screen and scheduling are tracked in #293.

## Selection and privacy

Strict privacy mode or a missing or blank goal skips generation. The server counts
only the owner's mood check-ins and undeleted journal entries using the quest
engine's week boundary. If any counted row is suppressed, that activity's count
becomes null. This avoids disclosing the suppressed count and prevents a partial
count from setting a target the engine already considers complete. Generation
requires at least one available count. Zero is a valid starting point.

The Ollama prompt contains the goal and available counts. Account identifiers,
language, journal text, mood values and chat history stay outside the prompt.
The model selects `journal_count`, `mood_count` or `skip`. The worker validates
that choice against the available sources and derives a single weekly target
of current count plus one. It renders the title and description in French
or English from that choice and total. The snapshot is taken when the job
is assembled. Subsequent activity or aging out of older records can change
progress before acceptance.

A skip, invalid response or 30-second provider timeout produces no proposal.
Chat runs in its own consumer process. A Kafka publish failure propagates
before the worker commits the input offset, allowing redelivery.

## Fictional sample review, 2026-12-13

The local evaluation used Ollama 0.40.8 with `AI_MODEL=mistral:7b-instruct`
(Q4_K_M, digest `6577803aa9a036369e481d648a2baebb381ebc6e897f2bb9a766a2aa7bfbc1cf`)
and temperature zero. The live worker test captured both results at the publish
callback. The PostgreSQL suite independently submitted the same fixture results
to the Kafka handler and exercised acceptance and completion through HTTP.

| Saved goal and weekly activity | Model choice and rendered proposal | Review |
| --- | --- | --- |
| Je veux prendre le temps d’écrire dans mon journal. No entries or check-ins. | `journal_count` · **Un moment pour écrire** · Écris au total 1 note dans ton journal sur 7 jours glissants. | Pass. The first note directly serves the writing goal. Acceptance showed 0/1. Saving a journal entry completed it. |
| I want to understand my feelings by tracking my mood. One entry and three check-ins. | `mood_count` · **Checking in with my mood** · Log your mood 4 times in total in a rolling 7-day period. | Pass. The suggested action matches mood tracking. Three check-ins already counted, so acceptance showed 3/4. One more check-in through the mood API completed it. |

## Reproduction

From the repository root, use the bridge requirements, Bun and PostgreSQL
server tools. The live check requires the named model in local Ollama.

```sh
python -m unittest elyrii_ai.test.test_quest_generation elyrii_ai.test.test_chat_context
QUEST_LIVE_EVAL=1 AI_BASE_URL=http://127.0.0.1:11434 AI_MODEL=mistral:7b-instruct \
  python -m unittest elyrii_ai.test.test_quest_generation.QuestGenerationTests.test_configured_model
cd elyrii_server
RUN_FLUTTER_CONNECTED_TEST=0 bun run test:challenges
```

Both suites use `elyrii_ai/test/fixtures/quest_generation_v1.json`.
The Compose service `quest-worker` runs `python quest_worker.py` with
`KAFKA_BROKER`, `AI_BASE_URL` and `AI_MODEL` configured alongside the chat bridge.
