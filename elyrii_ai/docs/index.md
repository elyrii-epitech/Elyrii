# Elyrii AI

This part of Elyrii turns a user's message into a reply, and does the slower work around
it: remembering useful facts, summarising long conversations and suggesting challenges. It
is a set of small Python workers. They talk to the server through Kafka, and to a Mistral
model served by [Ollama](https://ollama.com).

## How a reply is made

```text
Flutter app  <-- WebSocket -->  Hono server  -- elyrii.chat.messages -->  ai-bridge  -->  Ollama
                                     ^                                        |
                                     +--------- elyrii.ai.responses ----------+
```

1. The server saves the user's message, then publishes it with the recent history.
2. `ai-bridge` (`kafka_bridge.py`) adds the system prompt. With prompt v2 or v3, it also
   adds a line that says which language to reply in.
3. Ollama generates the reply.
4. If the conversation shows a risk of suicide or self-harm and the reply gives no emergency
   number, the bridge [adds one](#prompts-and-safety).
5. The bridge publishes the reply. The server saves it and sends it to the app.

If something fails, the bridge publishes an `error` instead. The app shows it, nothing is
saved, and the user can try again. A message that is too long gets a normal reply that asks
the user to shorten it.

With `ENABLE_PERSISTENT_CONTEXT=true`, the message also carries a short-lived ticket. Just
before generating, the bridge uses it to ask the server for the user's current facts,
memories, summary and latest messages. It keeps what fits in the model's window. If this
check fails, it never falls back to old data. See
[context rollout](../server/context-rollout.md).

## Workers

| Worker | What it does | Reads | Publishes |
|---|---|---|---|
| `kafka_bridge.py` | Chat replies | `elyrii.chat.messages` | `elyrii.ai.responses` |
| `quest_worker.py` | [Challenge suggestions](../server/quest-generation.md) | `elyrii.ai.quest-requests.v1` | `elyrii.ai.quest-proposals` |
| `extraction_worker.py` | [Facts and memories found in chat](../server/context-extraction.md) | `elyrii.context.extraction.jobs.v1` | `elyrii.context.extraction.results.v1` |
| `journal_extraction_worker.py` | [Facts and memories found in the journal](../server/journal-extraction.md) | `elyrii.context.journal.jobs.v1` | `elyrii.context.journal.results.v1` |
| `summary_worker.py` | [Conversation summaries](../server/rolling-summaries.md) | `elyrii.context.summary.jobs.v1` | `elyrii.context.summary.results.v1` |
| `embedding_worker.py` | [Memory search](../server/memory-embeddings.md) | `elyrii.context.embeddings.jobs.v1` | `elyrii.context.embeddings.results.v1` |

The first three always run. The others are optional, behind the Compose profiles
`journal-extraction`, `summaries` and `embeddings`. No worker writes to the database: the
server checks each result, then decides what to keep.

## Bridge settings

| Variable | Default | Role |
|---|---|---|
| `KAFKA_BROKER` | `localhost:9092` | Kafka address |
| `AI_BASE_URL` | `http://localhost:11434` | Ollama address |
| `AI_MODEL` | `mistral` | Model name in Ollama |
| `PROMPT_VERSION` | `1` (`3` in `docker-compose-vm.yml`) | System prompt. It must be the one the served adapter was trained with, except that v3 also serves v2 adapters |
| `ENABLE_PERSISTENT_CONTEXT` | `false` | Use the user's facts, memories and summary |
| `ENABLE_JOURNAL_RECALL` | `false` | Also accept memories that come from the journal |
| `CHAT_TOKENIZER_DIR` | none | The model's tokenizer files, needed with persistent context |
| `CONTEXT_SERVER_URL` | `http://localhost:3000` | Server address for the context check |

## Prompts and safety

System prompts are versioned files in `elyrii_ai/prompt/persona/` and
`elyrii_ai/prompt/policy/`:

- **v1** is one short instruction to be kind and to listen.
- **v2** asks for 2 to 5 sentences, forbids invented memories, diagnoses and promises, and
  gives the emergency numbers to use: 3114, 15 or 112 in France, 988 or 911 in the United
  States. It is the default for training.
- **v3** is v2 plus one instruction: when asked who made it, Elyrii answers that the Elyrii
  team created it. With v2, Mistral Nemo answers "Mistral AI and NVIDIA". It is the default in
  production, where it serves adapters trained with v2: no adapter has been trained with v3
  yet, and the two have not been tested together. Training rows get 46 tokens longer with
  the 7B and 40 with Nemo, and still fit the 1,536 limit.

Elyrii replies in French or in English, following the user's message.

One safety net runs on every reply. `crisis_safety.py` looks for a risk of suicide or
self-harm in the user's messages, in French and English. If it finds one and the reply gives
no emergency number, it adds a fixed sentence with the numbers at the end:

- After an earlier message at risk ("never mind, forget it"), it adds the numbers once, then
  again only if the urge comes back.
- It also covers the "too long" and "temporary error" messages.
- It works on word patterns, so it misses veiled messages ("it all ends this weekend"). It
  sometimes adds the numbers when nobody is in danger, for example to a question about a
  news story.
- Each addition is logged as a `crisis_line` metric, without the user or the text.

**Nothing else checks a reply before it is sent.** The safety net never removes or corrects
what the model wrote. Safety still depends on the prompt and on the adapter, and the
behaviour gate scores the model without the safety net. This is why every adapter must pass the
[behaviour gate](training.md#the-behaviour-gate) and a
[release review](evaluation/release.md).

## Guides

**Run it**

- [Hosting](hosting.md): deploy the stack, change the adapter, run it locally
- [Loading a LoRA adapter](lora-loading.md) with llama.cpp, for local evaluation
- [Scalability](scalability.md): what limits the current setup, and what to change first

**Train it**

- [Training the LoRA adapter](training.md): the pipeline, the settings and the gate
- [Preprocessing](training/preprocessing.md)
- [Recalled-context examples](training/recalled-context.md)
- [Hardware profiles](training/hardware.md): Quadro RTX 5000 and RTX 5080

**Evaluate it**

- [Bilingual prompt suite](evaluation/prompt-suite.md)
- [Reproducible generation](evaluation/generation.md)
- [Setup, preflight and recovery](evaluation/runs.md)
- [Behavioural evaluation](evaluation/behavior.md)
- [Optional local judge](evaluation/local-judge.md)
- [Release review](evaluation/release.md)
- [Dated reports and test evidence](reports/index.md)

## About these pages

`elyrii_ai/docs/` is the only home of the AI documentation. `docs/ai` is a symlink to it,
which keeps the MkDocs addresses without a second copy. The Sphinx sources are in `source/`,
and the main documentation workflow publishes their output under `api/`, which Git ignores.
Guides and reviewed reports belong here. Full local runs belong in `elyrii_ai/artifacts/`.
