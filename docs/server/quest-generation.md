# Challenge generation

How the AI suggests a personal challenge. How challenges are then followed and completed
is described in [Challenges in the app](frontend-challenges.md).

## Opening Challenges

On opening or returning to the Challenges tab, the signed-in app refreshes its
lists (at most every 30 seconds) and independently sends `POST /challenge/proposals/generate`. Resuming
the app on that tab does the same. Demo sessions skip the command. Pull to
refresh and `GET /challenge/proposals` only read the lists.

The command uses the authenticated user ID and server-side profile. It takes
the same PostgreSQL account lock as proposal creation and transitions, then
reserves one request before publishing to Kafka. Concurrent opens on other
devices see that reservation. The reservation comes from the migrations
`0011_quest_generation_requests` and `0012_quest_generation_cooldown`. Requests made
before the second one have a null `requested_at` and stay outside the automatic schedule.

- An existing pending proposal blocks generation for as long as it remains pending.
- A successful request starts a 24-hour cooldown measured from the request time.
  Accepting keeps that schedule. Rejecting starts a fresh 24 hours from rejection.
- An unanswered request expires after 15 minutes. The next eligible open can
  try again, including after a provider skip, timeout or lost Kafka acknowledgement.
  Results arriving after expiry are discarded.
- The command returns 202 with the request ID when queued, 200 when skipped,
  and 503 if dispatch fails. It is always skipped when the Kafka consumers are off
  (`ENABLE_KAFKA_CONSUMERS`). The app keeps generation errors separate from
  list and action errors.
- After a 202, the app reloads its lists after 2, 5, 10 and 15 seconds, then four times
  every 30 seconds, until the suggestion appears.

`QuestRepository.reserveGenerationJob` builds a v1 job only for the owner of an
eligible request. The job carries the registered version, request ID and user ID
plus a context containing the saved wellness goal, display language and two
rolling seven-day counts. The worker consumes `elyrii.ai.quest-requests.v1`
and publishes the v1 result to `elyrii.ai.quest-proposals` keyed by request ID.
The server rechecks privacy, pending and rejected proposals, and the selected
weekly count before saving the proposal and its assignment in one transaction.
If the count changed during generation, the server discards the stale result.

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

A skip, invalid response or 120-second provider timeout produces no proposal. The
worker skips jobs too old to finish before the 15-minute expiry.
Chat runs in its own consumer process. When publishing a result fails, the
worker retries the send every 5 seconds without running inference again, until
the request's 15-minute expiry. It then logs `outcome=publish_failed` and moves
on. A failed offset commit is logged as `outcome=commit_failed`. The job is
then redelivered, and the API reports the repeated result as `duplicate`.

## Fictional sample review, 2026-12-13

These results predate the “Valider le défi” button: at that time, a challenge was
completed as soon as its target was reached. Today it becomes ready, and the person
completes it.

The local evaluation used Ollama 0.40.8 with `AI_MODEL=mistral:7b-instruct`
(Q4_K_M, digest `6577803aa9a036369e481d648a2baebb381ebc6e897f2bb9a766a2aa7bfbc1cf`)
and temperature zero. The live worker test captured both results at the publish
callback. The PostgreSQL suite independently submitted the same fixture results
to the Kafka handler and exercised acceptance and completion through HTTP.

| Saved goal and weekly activity | Model choice and rendered proposal | Review |
| --- | --- | --- |
| Je veux prendre le temps d’écrire dans mon journal. No entries or check-ins. | `journal_count` · **Un moment pour écrire** · Écris au total 1 note dans ton journal sur 7 jours glissants. | Pass. The first note directly serves the writing goal. Acceptance showed 0/1. Saving a journal entry completed it. |
| I want to understand my feelings by tracking my mood. One entry and three check-ins. | `mood_count` · **Checking in with my mood** · Log your mood 4 times in total in a rolling 7-day period. | Pass. The suggested action matches mood tracking. Three check-ins already counted, so acceptance showed 3/4. One more check-in through the mood API completed it. |

## Monthly garden acceptance check

Run the two commands below from `elyrii_server`. Both run
`elyrii_app/test/frontend/challenges_connected_test.dart` with
`QUEST_INTEGRATION=1`, which requests a proposal, waits for delivery and
accepts it. Prepare Flutter
packages and Bun dependencies, start Docker and install
`elyrii_ai/requirements-bridge.txt` in the worker's Python environment.
Set `QUEST_PYTHON` to that interpreter and `POSTGRES_BINDIR` to the PostgreSQL
server tools directory if the defaults (`python3` and `pg_config --bindir`)
do not resolve them. The live run requires the selected model in Ollama.

```sh
bun run test:quest-generation
AI_BASE_URL=http://127.0.0.1:11434 AI_MODEL=mistral:7b-instruct bun run test:quest-garden-live
```

Each command starts a fresh API, PostgreSQL database, Redpanda broker and Python
worker. The first uses a deterministic Ollama response. The second checks the
configured model tag, prints its digest and sends the job to that Ollama server.
The runner prints the diagnostics directory containing `worker.log` and
`api.log`. Match the worker's `published` request ID to the API's `created`
entry.

### Results on 2026-12-13

As above, these runs predate the “Valider le défi” button. They came from a widget-level garden harness (router, challenge
cards, dashboard and monthly garden at 412 × 915) that is not in the
repository. The commands above cover generation, delivery and acceptance,
not the garden screens.

Each run registered a fictional account with the goal “Je veux suivre mon
humeur pour mieux comprendre mes émotions.” The dashboard confirmed one
neutral check-in and zero journal entries. The proposal list was empty
before opening **Défis**. In each run the worker published one result for
the account and the API created one pending assignment.

| Observed state | Deterministic | Live Mistral |
| --- | --- | --- |
| Opening Défis and refreshing after delivery | Pending, 0 flowers | Pending, 0 flowers |
| Tapping Accepter | Active 1/2, 0 flowers | Active 1/2, 0 flowers |
| Tapping Bien on Accueil and returning to Défis | Completed 2/2, 1 flower | Completed 2/2, 1 flower |
| Pulling to refresh and restoring the session in a new app tree | 1 after each | 1 after each |
| Browsing November, returning to December and opening the flower | 0 then 1, details opened | 0 then 1, details opened |
| Verdict | Pass | Pass |

Both runs displayed **À l’écoute de mon humeur** with the requirement
“Enregistre ton humeur 2 fois au total sur 7 jours glissants.” The model's
`mood_count` choice directly supports the saved tracking goal. The weekly
target of two credited the initial check-in and required exactly one new
dashboard action. The December flower matched the accepted assignment ID,
title and local completion date of December 13 at every check.

The deterministic request was `28d4c80b-f453-4562-90f3-aa93d70194e8`.
The live request was `649db689-62a6-493c-8e06-caf63a409f07`. Ollama 0.40.8
served `mistral:7b-instruct` with the digest recorded above. The worker's
HTTP request to the live model returned 200, and the same request ID
appeared in the worker and API outcome logs.

## Reproduction

For the connected deterministic check, install the bridge requirements in
the Python environment, prepare the Flutter packages, and provide Docker,
Bun and PostgreSQL server tools. Run from `elyrii_server` with
`QUEST_PYTHON` pointing to the bridge interpreter if it differs from `python3`.

```sh
bun run test:quest-generation
```

The runner starts disposable PostgreSQL and Redpanda, the HTTP API, the
Python worker and a local Ollama fixture. It exercises concurrent opens,
an unavailable provider, expiry, replay and rejection. The Flutter provider
test saves a fictional goal, requests a suggestion, refreshes, switches
accounts and accepts the owner's suggestion with 0/1 progress. The page
widget test covers tab visibility and background request failure.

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
