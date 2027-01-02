# Asynchronous context extraction

With [persistent context](context-rollout.md) on, an AI worker looks for facts and memories
worth keeping after each user message is saved. The server checks its proposals and stores
the valid ones. Replies never wait for this work. Users can correct or forget what is
stored through the [context API](context-lifecycle.md).

**It is off by default**, because it follows `ENABLE_PERSISTENT_CONTEXT` on the server.
While that setting is off:

- Messages are saved, but none is queued for extraction. Turning the setting on later does
  not extract them. They can still be sent as context for a newer message.
- The worker may run, but it receives no job.
- What was stored before stays in the database, and replies do not use it. Jobs queued
  while the setting was on wait until it is on again.

The setting applies to every user of a server.

The server uses separate Kafka clients for this work, with their own reconnections.

## Deployment

Run `bun run db:migrate` in `elyrii_server` before starting the updated server.
Migration `0002_extraction_outbox` adds jobs, reconciliation high-water marks, a
user context generation, and forgetting triggers. Use the migration runner rather
than `db:push`: the triggers are SQL migration objects, not Drizzle table fields.

Run the independent worker with:

```sh
cd elyrii_ai
pip install -r requirements-bridge.txt
python extraction_worker.py
```

Both the VM compose file and AI compose file include a `context-extractor` service
using the bridge image with this command. Set `KAFKA_BROKER`, `AI_BASE_URL`, and
`AI_MODEL` as for the response bridge. `EXTRACTION_AI_BASE_URL` and
`EXTRACTION_AI_MODEL` can point extraction at a dedicated inference service.
Separate workers remove application-level blocking; sharing the same model server
still shares its compute capacity. Extraction Kafka/model outages do not gate the
chat clients, although ordinary replies still depend on their own Kafka/model path.

### Time limit and context size

| Variable | Default | Role |
|---|---|---|
| `EXTRACTION_TIMEOUT_SECONDS` | `60` | Time allowed for one job, at most 110 |
| `EXTRACTION_CONTEXT_TOKENS` | `4096` | Context size requested from Ollama (`num_ctx`), more than 2048 |

The worker refuses to start with an invalid value.

**Time limit.** A message with eight facts takes about 19 seconds with Mistral 7B alone on
the GPU. Expect about 35 with Nemo, from its chat speed of 32 tokens per second, and more
while a chat reply is running. The limit stays under 120 seconds because the server then
sends the job again and ignores the late result. For the same reason, the worker skips an
attempt that the server has already replaced. One job also stays well under Kafka's
`max_poll_interval_ms` (300 seconds).

**Context size.** Keep it equal to the `num_ctx` of the chat model when both share an
Ollama. With another value, Ollama reloads the model for the extraction, then again for the
next reply. To use a larger context, give extraction its own Ollama with
`EXTRACTION_AI_BASE_URL`.

**Input that is too long.** The worker sends `truncate: false`; by default Ollama removes
the start of the input, instructions included, and answers normally. When the input or its
output does not fit, the worker leaves out the older half of the context messages and tries
again. It never shortens the source message. If that message does not fit alone, the job
fails with `invalid_input` and is not retried. Checked with Ollama 0.31.1.

## Wire contracts

The server schemas live in `modules/context/extraction.contracts.ts`. The AI worker
validates the job envelope independently and invokes the strict #222 extractor.
Kafka topics are `elyrii.context.extraction.jobs.v1` and
`elyrii.context.extraction.results.v1`, keyed by user ID. Restrict topic write access
to the server and AI worker: source checks do not authenticate arbitrary publishers.

Both envelopes carry `version: 1`, `jobId`, `requestId`, `userId`, `conversationId`,
`sourceMessageId`, `extractorVersion: "v1"`, and `attempt` (1–5). Jobs additionally
carry `input` with the persisted user source (`id`, `role`, `content`, `messageAt`),
bounded prior user-message `context`, and the user's stored timezone (UTC fallback).
Jobs do not expose their database sequence or forgetting generation to the model.

Success results add `status: "success"` and `output`, the #222 result with
`promptVersion: "v1"` and up to eight proposals. Failure results add
`status: "failure"` and `error: "inference_failed" | "invalid_input"`. Results
never echo the full input or private exception text. The model controls only the
candidate output; the worker copies correlation fields from the validated job.

## Delivery and recovery

With persistent context on, user-message insertion and outbox insertion share one database
transaction and a user-row lock. Assistant messages create no jobs. Failure in either insert rolls
back both. Oversized/unsupported source input is still saved for ordinary chat,
with a terminal `invalid_input` job instead of silently truncating its evidence.

The dispatcher polls each second in batches of at most 20. It claims due jobs with
`FOR UPDATE SKIP LOCKED`, increments the attempt, and commits an `awaiting` lease
before publishing. A lost acknowledgement or process crash may duplicate delivery;
it cannot lose the durable job. A result deadline of 120 seconds plus exponential
backoff recovers lost jobs/results. Explicit publish/model failures back off 5,
10, 20, 40, then 80 seconds, with at most five attempts. The general backoff helper
caps at five minutes. Unknown/invalid envelopes eventually exhaust the same bound.

The AI worker commits only the processed Kafka record's offset, after the result
publish succeeds. Failed publishes reconnect and replay. The server commits the
result offset only after the reconciliation transaction returns; database errors
escape the handler and trigger replay. A crash after database commit is safe
because the completed job cannot apply again. Late attempts and duplicate failure
results cannot change completed work or continually extend retry deadlines.

`context_extraction_jobs` records `pending`, `awaiting`, `retry`, `completed`,
`failed`, or `discarded`, attempt count, next attempt time, and a bounded error code.
Inspect failures without reading chat content:

```sql
SELECT status, last_error, count(*)
FROM context_extraction_jobs
GROUP BY status, last_error;
```

Pending/retry/awaiting jobs recover automatically. Failed jobs are terminal and
need operator investigation; no automatic infinite retries or public replay API
is provided. Never reset completed/discarded jobs, high-water marks or generation
values to force replay: these fields protect idempotency and forgotten data.
Keep completion records and high-water marks while their user/source remains;
do not purge them without designing equivalent durable tombstones. User deletion
cascades jobs and high-water marks; source deletion cascades its jobs.

## Storage decisions and ordering

Result application locks the owning user before the job. It checks every envelope
identity field against the stored job and revalidates the still-existing user
source and conversation. Evidence and temporal phrases must quote that source;
non-null event instants must occur in evidence. Extra fields, model-proposed expiry
or validity, incompatible classification, and mismatched source IDs are rejected.
The whole proposal batch is validated before any writes.

Only certain proposals are persisted: the current storage DTO cannot represent
the certainty of tentative statements without losing that metadata. A short-term memory
expires 48 hours after the message or the event it describes, whichever came first.
Processing it late does not extend this: a proposal that has already expired is skipped.
Identical facts are deduplicated by key and canonical JSON
value. Identical memories are deduplicated by readable content, retention and event
instant; repeating an existing memory does not extend its expiry.

User-locked outbox sequence is the deterministic precedence for automated fact
corrections, including sources saved at the same timestamp. Per-key high-water
marks prevent older results from replacing a newer value even when messages arrive
out of order. A changed fact supersedes the old row and inserts a new active row
within the same transaction. Completion and deduplication marks commit atomically
with every candidate write; an intermediate failure rolls everything back.

A chat proposal never replaces a fact that comes from the journal, or a fact changed after
the message was sent. It also skips any key that the user corrected or asked to forget.

Distinct memory text is not automatically assumed to correct another memory: the
extractor does not say which one it would replace, and the server does not guess. Users
correct a fact or a memory through the [context API](context-lifecycle.md), which also
discards their pending extraction.

## Forgetting

Deleting a fact/memory, or transitioning it to `deleted`, increments the user's
context generation via database triggers. Forgetting everything (`DELETE /context/all`)
also increments it, so it works even while all context is still
pending. Claims/results from an earlier generation are discarded. New user
statements snapshot the new generation and can introduce fresh context.

This barrier deliberately discards *all* older pending extraction for the user,
including unrelated candidates, rather than risking recreation of forgotten data.
Repository corrections/deletions take the same user lock as result application.
Direct concurrent SQL deletions can encounter ordinary PostgreSQL deadlock errors;
callers must retry the transaction. Failed transactions cannot partially revive
context. Deleting a source/user removes its jobs through foreign keys, and late
results for absent jobs are discarded without recreating them.

## Verification

```sh
# From the repository root; PostgreSQL runs in a disposable pgvector container.
bash elyrii_server/scripts/test-context-db.sh
bun test elyrii_server/modules/context
python -m unittest discover -s elyrii_ai/test -p 'test_*.py'
```

Database tests exercise atomic persistence, publish failure, abandoned leases,
bounded model failure, replay, competing dispatchers, concurrent/out-of-order
corrections, duplicate proposals, partial-write rollback, ownership, retention,
source/user deletion, forgetting and embedding invalidation. Server contract tests
reuse all the extractor fixtures. Worker tests mock inference and publishing, including
publish failure and valid empty results. These do not claim real-model extraction
accuracy; the model-backed evaluation procedure remains in the AI extraction docs.

## Journal sources

Journal extraction uses a separate versioned adapter and opt-in worker. See
[Journal extraction](journal-extraction.md) for evidence policy, limits, rollout,
backfill and evaluation. The chat v1 contract remains unchanged.
