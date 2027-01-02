# Hosting

Elyrii runs on one machine with Docker Compose: the server, its database, Kafka, the AI
workers and the model. The stack is described in `docker-compose-vm.yml`, at the root of
the repository.

## What runs

| Service | Role | Published port |
|---|---|---|
| `server` | Hono API and WebSocket | 3000 (`PORT`) |
| `postgres` | PostgreSQL 16 with pgvector | none |
| `db-migrate` | Applies the database migrations, then exits | none |
| `redpanda` | Kafka broker between the server and the workers | 9092, 9644 |
| `redpanda_console` | Web page to look at the topics | 8080 |
| `ollama` | Serves the model | 127.0.0.1:11434 |
| `ollama-init` | Adds the LoRA adapter to Ollama, then exits | none |
| `ai-bridge` | Chat replies | none |
| `quest-worker` | Challenge suggestions | none |
| `context-extractor` | Facts and memories found in chat, only with persistent context | none |
| `summary-worker` | Conversation summaries, profile `summaries` | none |
| `embedding-worker` | Memory search, profile `embeddings` | none |

There is no journal extractor in this file, and the server gets none of its settings.
[Journal extraction](../server/journal-extraction.md) therefore stays off here.

## Before the first start

1. **Install** Docker with Compose, and the NVIDIA container toolkit for the GPU. The
   Compose file does not ask for a GPU itself: make NVIDIA the default Docker runtime,
   otherwise Ollama runs on the CPU.
2. **Copy the adapter** to `elyrii_lora/`: at least `adapter_config.json` and
   `adapter_model.safetensors`. Without them `ollama-init` fails and the chat, challenge
   and extraction workers do not start.
3. **Write a `.env` file** next to `docker-compose-vm.yml`. Do not commit it:

| Variable | Value |
|---|---|
| `DB_PASSWORD`, `SECRET_KEY`, `REFRESH_SECRET_KEY` | Long random values. **The defaults are public, in this repository** |
| `PROMPT_VERSION` | Default: `3`, for adapters trained with prompt v2 (the current training pipeline) or v3. v3 is v2 plus [who created Elyrii](index.md#prompts-and-safety). An adapter trained with v1 needs `1` |
| `OLLAMA_BASE_MODEL` | The base model of the adapter. Default: `mistral-nemo:12b-instruct-2407-q4_K_M`. **An adapter trained on Mistral 7B needs `mistral:7b-instruct-v0.3-q4_K_M`** |
| `OLLAMA_TEMPERATURE` | How much chat replies vary. Default: `0.3`. Higher values made Nemo less reliable, see [Mistral Nemo 12B](training/hardware.md#mistral-nemo-12b) |

4. **Close ports 8080, 9092 and 9644** in the firewall. They have no login, and Compose
   publishes them on every network interface.

Three features have their own settings and guides:
[email](../server/password-reset.md), [Google sign-in](../server/google-oauth.md) and
[HTTPS](../server/password-reset.md#https-for-a-vps-ip-or-domain).

## Start and check

**If the server already has uploaded pictures, read [Avatars](../server/avatars.md) before you
update it.** The first update needs extra steps, otherwise they are lost.

```bash
docker compose -f docker-compose-vm.yml up --build -d
```

```bash
docker compose -f docker-compose-vm.yml ps -a
```

`db-migrate` and `ollama-init` must show `Exited (0)`. The first start is long, because
Ollama downloads the base model (7.5 GB). After one message in the app, check that the
model uses the GPU:

```bash
docker exec elyrii-ollama ollama ps
```

It must show `100% GPU`. Nemo needs about 9 GB of GPU memory when Ollama answers two
messages at once (`OLLAMA_NUM_PARALLEL=2`). If another program holds that memory when
Ollama loads the model, part of it runs on the CPU and replies are slow.

## Change the adapter

1. Pick an adapter that passed the gate (`gated_lora`) and the
   [release review](evaluation/release.md).
2. Keep a copy of the current `elyrii_lora/`, then replace its files.
3. Set `PROMPT_VERSION`, and `OLLAMA_BASE_MODEL` and `OLLAMA_TEMPERATURE` if the base
   model changes.
4. Import the adapter, then restart what changed:

```bash
docker compose -f docker-compose-vm.yml run --rm ollama-init
```

```bash
docker compose -f docker-compose-vm.yml up -d
```

With persistent context on, also update the tokenizer files and the model digest in their
manifest: the bridge refuses to answer when they do not match. See the
[tokenizer contract](../server/context-rollout.md#native-tokenizer-and-prompt-contract).

**Ollama must be able to import adapters.** Version 0.40.8 refuses them, and the Compose
file uses `ollama/ollama:latest`. Test a new image before you update the machine.
[Loading a LoRA adapter](lora-loading.md) shows how to evaluate one without Ollama.

## Optional features

They are all off by default. Each guide lists the exact settings:

| Feature | Turned on with | Guide |
|---|---|---|
| Facts and memories found in chat, and used in replies with the summary | `ENABLE_PERSISTENT_CONTEXT=true` | [Context rollout](../server/context-rollout.md) |
| Conversation summaries | `ENABLE_SUMMARIES=true`, profile `summaries` | [Rolling summaries](../server/rolling-summaries.md) |
| Memory search | `ENABLE_EMBEDDINGS=true`, profile `embeddings` | [Memory embeddings](../server/memory-embeddings.md) |
| Recent mood in replies | `ENABLE_MOOD_CONTEXT=true` | [Dated mood context](../server/context-rollout.md#dated-mood-log-context-229) |
| Journal memories in replies | `ENABLE_JOURNAL_RECALL=true` | [Journal recall](../server/journal-recall.md). **It failed its reviews: keep it off** |

## Run it locally

Start the server stack first, because it provides Kafka:

```bash
cd elyrii_server && docker compose up --build
```

Then start Ollama on your machine and the workers next to it. The default model is the
plain `mistral`, without the adapter:

```bash
ollama pull mistral
```

```bash
cd elyrii_ai && docker compose up --build
```

On Linux, Ollama must also accept connections from the containers. By default it only
listens on `127.0.0.1`, so start it with `OLLAMA_HOST=0.0.0.0` on a trusted network.

`elyrii_ai/docker-compose.yml` always starts the bridge, the challenge worker and the
context extractor. The profiles `journal-extraction`, `summaries` and `embeddings` add the
others.

## The old Fly.io prototype

The repository still holds a first prototype that ran vLLM on a Fly.io GPU, behind a small
controller. **The app does not use it, and it is not maintained:** the controller has no
authentication, and some of its build paths no longer exist. These files belong to it:

- `fly_controller.toml`, `fly_gpu.toml` and `docker_compose.yml`;
- `elyrii_ai/ai.py`, `ai_config.py`, `controller/`, `Dockerfile` and `vllm_entrypoint.sh`;
- the `gpu` profile of `elyrii_ai/docker-compose.yml`;
- `ai_deployment_script.sh`, `elyrii_ai_deployment_test.sh`, `local_development_script.sh`,
  `local_testing_script.sh` and `stop_local_development_env.sh` in `scripts/`.
