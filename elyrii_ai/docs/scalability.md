# Scalability

This page is an outlook, not a plan that is being built. It lists what limits the current
setup, and what to change first if Elyrii gets many more users.

Nobody has load-tested Elyrii yet. Measure how long a reply takes on the real GPU, and how
many messages arrive at peak time, before choosing any hardware.

## What limits it today

| Part | Today | Limit |
|---|---|---|
| Chat replies | One `ai-bridge` that handles one message at a time | Users wait for each other. This is the first bottleneck |
| Model | One Ollama on one GPU, shared by the chat and all the workers | A summary or an extraction can delay a reply |
| Server | One process that keeps the WebSocket connections in memory | A second server would receive replies for sockets it does not hold |
| Kafka | One Redpanda broker | If it stops, no new reply is generated |
| Database | One PostgreSQL, on the same machine | It holds all the data, and the Compose files set up no backup |
| Traffic | No limit on chat messages per user, except 8 waiting per connection | One user can fill the queue |

Conversations, moods, journals and memories are all in PostgreSQL, so a restart loses no
saved data.

## What to change, in order

1. **Protect the data.** Back up PostgreSQL to another machine, and test a restore.
2. **Reply to several users at once.** Give `elyrii.chat.messages` several partitions and
   start several bridges: they already share the `elyrii-ai-bridge` consumer group. Let
   Ollama run parallel requests if the GPU has enough memory.
3. **Keep chat first.** Move extraction, summaries and embeddings to another Ollama. Each of
   these workers already accepts its own address (`EXTRACTION_AI_BASE_URL`,
   `SUMMARY_AI_BASE_URL`, `EMBEDDING_AI_BASE_URL`).
4. **Limit each user.** Add a message quota on the server before the queue gets long.
5. **Run several servers.** A reply must first be able to reach the server that holds the
   user's socket, for example through a shared channel between servers.
6. **Add GPUs.** A server made for many parallel requests, such as vLLM, becomes useful here.
   The bridge speaks Ollama's protocol, so this needs a code change.

Kafka already separates the server from the AI. This is what makes steps 2, 3 and 6 possible
without touching the app.
