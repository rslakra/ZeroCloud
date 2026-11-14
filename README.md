# ZeroCloud

A small, reusable local-AI stack: run your models on your own machine **once** and use them from any project. No cloud account, no API keys, and nothing leaves your machine (ports are published on `127.0.0.1` only).

- **Model-agnostic.** Nothing is tied to a model family. The chat, embedding, coding and speech-to-text models are just names in lists in `.env`; change a name, run `make setup-models`, and you are on a different model. Models are downloaded a single time into one folder on disk (`DATA_DIR`), so you don't pay the disk space or the download again for each project.
- **Plain API, no ZeroCloud code in your projects.** Clients talk to the OpenAI-compatible REST API (`/v1`), so any app, SDK or editor plugin that can call such an endpoint works by changing a base URL.
- **Local by design.** One command starts it, one folder holds the models, and `make stop` leaves your downloads on disk.

Today the stack runs **Ollama** (chat, embedding and coding models) and **Speaches** (faster-whisper speech-to-text). Clients only see the OpenAI-style API, so another OpenAI-compatible server could replace either one without any client change. The provisioning commands (`make setup-models`, `list-models`, `remove-models`) use Ollama's tooling, though, so swapping the backend also means adapting the Makefile and `docker-compose.yml`.

## 🚀 Quick Start

```bash
cd ZeroCloud
make setup           # creates .env from .env.sample — review DATA_DIR and the model lists
make start           # starts the containers
make setup-models    # downloads every model listed in .env, coding models included (first run only)
make check           # confirms the endpoints answer
```

Endpoints once it is running:

- Ollama (chat + embeddings): `http://localhost:11434/v1`
- Speech-to-text: `http://localhost:8000/v1`

### Usage

```bash
make help            # list targets
make setup           # create .env from .env.sample (never overwrites an existing .env)
make start           # start everything (or: make start SERVICES=ollama)
make check           # test that both endpoints answer
make stop            # stop the containers (models stay on disk)
make status          # container status
make logs            # follow logs (or: make logs SERVICES=ollama)
make setup-models    # download all listed models; installed ones are skipped (FORCE=1 re-pulls)
make list-models     # what is installed
make remove-models   # remove the models listed in .env (asks first; YES=1 skips; MODELS="a b" limits)
make disk-usage      # size of the model folders
make show-config     # Makefile variables
```

All targets resolve paths from the folder that contains the Makefile, so `make -C ZeroCloud start` works from anywhere.

## ✨ Features

- **Download once, reuse everywhere** — one data folder, shared by every project that connects
- **Generic, editable model lists** — `LLM_MODELS`, `EMBEDDING_MODELS` and `STT_MODELS` in `.env`; add or remove names and re-run `make setup-models`
- **Coding models included** — `CODE_MODELS` (chat / edit / agent) and `CODE_COMPLETION_MODELS` (editor autocomplete) are downloaded by `make setup-models` with everything else; leave them empty to skip ([details](#coding-models))
- **Idempotent** — `make setup-models` skips installed models, so it is safe to re-run and works offline once everything is downloaded
- **Three ways to connect** — from the host, from another container through a shared Docker network, or through `host.docker.internal`
- **Durable storage** — defaults to `~/ZeroCloud`, outside `~/Downloads`

### Limits

- **CPU only in Docker on macOS.** Docker Desktop containers cannot use the Apple GPU, so large models are slow. See [Faster on a Mac](#faster-on-a-mac).
- **Memory.** `llama3.1:8b` needs roughly 8 GB of RAM; Docker Desktop must be allowed that much (Settings → Resources). Pick a smaller model on small machines.
- **No authentication.** Anyone who can reach the ports can use the models. They are bound to `127.0.0.1`; don't publish them further without adding a proxy with auth.
- **One stack per data folder.** Don't run two stacks against the same `DATA_DIR` at the same time.
- The Docker images (`ollama/ollama`, `speaches`) are configurable but were not started in this repository's CI. Check `STT_IMAGE` tags and model names against the upstream docs for your hardware.

## 📋 Prerequisites

- **Docker** with Compose v2 (`docker compose`)
- **`make`** and **`curl`**
- Disk space for the models you choose

Rough download sizes (check each model's page for exact numbers):

| Model | Kind | Size |
| ----- | ---- | ---- |
| `llama3.2:3b` | chat | ~2 GB |
| `llama3.1:8b` | chat (default) | ~5 GB |
| `qwen2.5:7b` | chat | ~5 GB |
| `nomic-embed-text` | embeddings, 768 dimensions (default) | ~0.3 GB |
| `mxbai-embed-large` | embeddings, 1024 dimensions | ~0.7 GB |
| `Systran/faster-whisper-small` | speech-to-text (default) | ~0.5 GB |
| `qwen2.5-coder:1.5b` | code autocomplete (default) | ~1 GB |
| `qwen2.5-coder:7b` | code chat / edit (default) | ~5 GB |

## ⚙️ Configuration

### Environment variables (`.env`)

| Variable | Description | Default |
| -------- | ----------- | ------- |
| `DATA_DIR` | Base folder for all models (`~` is expanded by `make`) | `~/ZeroCloud` |
| `OLLAMA_IMAGE` / `STT_IMAGE` | Container images | `ollama/ollama:latest` / `ghcr.io/speaches-ai/speaches:latest-cpu` |
| `OLLAMA_PORT` / `STT_PORT` | Ports published on `127.0.0.1` | `11434` / `8000` |
| `LLM_MODELS` | Space-separated Ollama chat models | `"llama3.1:8b"` |
| `EMBEDDING_MODELS` | Space-separated Ollama embedding models | `"nomic-embed-text"` |
| `STT_MODELS` | Space-separated faster-whisper model ids | `"Systran/faster-whisper-small"` |
| `CODE_MODELS` | Space-separated Ollama coding models for chat / edit / agent use; empty skips them | `"qwen2.5-coder:7b"` |
| `CODE_COMPLETION_MODELS` | Space-separated small Ollama models for editor autocomplete; empty skips them | `"qwen2.5-coder:1.5b"` |

Several models are fine, for example `LLM_MODELS="llama3.1:8b qwen2.5:7b"`. Every embedding model has its own vector size; if a project stores embeddings, it must be configured with the size of the model it uses.

### Make variables

| Variable | What it does |
| -------- | ------------ |
| `SERVICES` | Limit `start` / `logs` to some services: `make start SERVICES=ollama` |
| `FORCE` | `make setup-models FORCE=1` pulls again even if installed |
| `MODELS` | Limits `make remove-models` to these space-separated names, which must be in the `.env` model lists (`MODEL` is accepted as an alias) |
| `YES` | `make remove-models YES=1` removes without asking for confirmation |
| `COMPOSE` | Compose command (default: `docker compose` with `--project-directory`, `--env-file` and `-f` pointing into this folder) |

### Names used by the containers

| What | Name |
| ---- | ---- |
| Compose project | `zerocloud` |
| Ollama container (service `ollama`, only when no native Ollama is serving) | `zerocloud-ollama` |
| Speech-to-text container (service `speech2text`) | `zerocloud-speech2text` |
| Docker network | `zerocloud` |

## 💾 Where the models are stored

```
$DATA_DIR/
├── ollama/      # Ollama models  → /root/.ollama in the container
└── hf-cache/    # Speech-to-text models (Hugging Face cache) → /home/ubuntu/.cache/huggingface/hub
```

These are plain bind-mounted folders, not Docker named volumes, so `docker volume ls` shows nothing for this project. `make stop` removes the containers but keeps this folder; deleting the folder is what frees the disk space. When a native Ollama is serving, `ollama/` stays unused and its models live in the native Ollama's own folder instead (see [Which Ollama is serving](#which-ollama-is-serving-the-container-or-a-native-one)); `hf-cache/` is always used.

```bash
make disk-usage                       # size per folder
make list-models                      # what is installed
ls "$DATA_DIR/ollama/models/manifests/registry.ollama.ai/library"
```

### Removing models

`make remove-models` is the reverse of `make setup-models`: it removes the models listed in `.env` (`LLM_MODELS`, `EMBEDDING_MODELS`, `CODE_MODELS`, `CODE_COMPLETION_MODELS`, `STT_MODELS`) that are installed, and nothing else. Models you added yourself are never touched. It shows the list and asks before removing; `YES=1` skips the question, and `MODELS="a b"` limits it to some of the listed names.

A model that was already installed before you ran `make setup-models`, and that is also listed in `.env`, counts as listed and will be removed too. Take it out of the `.env` list first if you want to keep it.

Speech-to-text models are removed through the speech-to-text server, so its container must be running. If that fails, the command says so; delete the model's folder under `DATA_DIR/hf-cache` (named like `models--Systran--faster-whisper-small`) instead.

## 🔁 Reusing the models from another project

Start this stack first (`make start`), then connect the other project in whichever way fits.

### Settings to use in the client

Any OpenAI-compatible client needs a base URL, a model name, and a non-empty API key (the value is ignored).

| Setting | From the host | From a container on the `zerocloud` network | From any container, through the host |
| ------- | ------------- | ------------------------------------------- | ------------------------------------ |
| Chat and embeddings base URL | `http://localhost:11434/v1` | `http://zerocloud-ollama:11434/v1` | `http://host.docker.internal:11434/v1` |
| Speech-to-text base URL | `http://localhost:8000/v1` | `http://zerocloud-speech2text:8000/v1` | `http://host.docker.internal:8000/v1` |
| Model names | the ones in `LLM_MODELS`, `EMBEDDING_MODELS`, `CODE_MODELS`, `CODE_COMPLETION_MODELS`, `STT_MODELS` | same | same |

`host.docker.internal` works on Docker Desktop (macOS, Windows). On Linux add `extra_hosts: ["host.docker.internal:host-gateway"]` to the client's service.

### Which Ollama is serving: the container or a native one?

`make start` prints which one it uses. If an Ollama is already answering on port `11434` (for example the macOS app, `brew services` or `ollama serve`) it uses that one and starts only `speech2text`. Otherwise it starts the `zerocloud-ollama` container. The endpoint on the host is the same either way, but a few things differ:

| | Container mode (`zerocloud-ollama` runs) | Native mode (an Ollama already on `:11434`) |
| --- | --- | --- |
| From the host | `http://localhost:11434/v1` | `http://localhost:11434/v1` |
| From a container on the `zerocloud` network | `http://zerocloud-ollama:11434/v1` | **not available**: use `http://host.docker.internal:11434/v1` |
| Where the models are stored | `DATA_DIR/ollama` | the native Ollama's own folder, normally `~/.ollama` |
| Manage models | `make setup-models`, `make list-models`, `make remove-models` | the same commands (they call the native `ollama` command) |
| Speech-to-text | always the container: `http://localhost:8000/v1`, or `http://zerocloud-speech2text:8000/v1` on the network | same |
| Speed on a Mac | CPU only | uses the Apple GPU |

To see which mode you are in:

```bash
make list-models     # first lines say "from the ollama container" or "from the native Ollama on port 11434"
make status          # shows which zerocloud containers are running
```

In native mode a client in another Compose project still joins the `zerocloud` network, but only to reach speech-to-text by name:

```yaml
services:
  my-app:
    networks: [zerocloud]                                     # for speech2text
    environment:
      LLM_BASE_URL: http://host.docker.internal:11434/v1      # native Ollama, through the host
      STT_BASE_URL: http://zerocloud-speech2text:8000/v1
networks:
  zerocloud:
    external: true
```

Notes for native mode:

- The model names a client uses must be installed in that Ollama: check `make list-models`. To reuse models you already have, put those names in `LLM_MODELS`, `EMBEDDING_MODELS` and the coding lists in `.env` instead of the defaults, so `make setup-models` skips them.
- A native Ollama listens on `127.0.0.1` by default. From a container, `host.docker.internal` normally reaches it on Docker Desktop for Mac, but I haven't tested that here. On Linux the native Ollama must listen on an address the container can reach (for example `OLLAMA_HOST=0.0.0.0:11434`), which also exposes it to your network, so be careful.
- If you later stop the native Ollama and run `make stop && make start`, ZeroCloud starts the container instead. Clients on the host notice nothing, but clients in containers must switch to the `zerocloud-ollama` URL, and the container has its own, initially empty, model folder (`make setup-models` fills it).

### A. App running on the host

Point the app at `http://localhost:11434/v1` and `http://localhost:8000/v1`. Nothing else to configure.

### B. App in another Docker Compose project (recommended)

Join the shared network and use the container names. This is the container-mode setup; if a native Ollama is serving, see [Which Ollama is serving](#which-ollama-is-serving-the-container-or-a-native-one) for the URLs to use instead:

```yaml
# in the other project's docker-compose.yml
services:
  my-app:
    image: my-app
    networks: [zerocloud]
    environment:
      LLM_BASE_URL: http://zerocloud-ollama:11434/v1
      STT_BASE_URL: http://zerocloud-speech2text:8000/v1

networks:
  zerocloud:
    external: true
```

The network is created by this project's `make start`. If the other project starts first, Compose fails with "network zerocloud declared as external, but could not be found".

### C. Quick test with curl

```bash
curl -s http://localhost:11434/v1/chat/completions -H 'content-type: application/json' \
  -d '{"model":"llama3.1:8b","messages":[{"role":"user","content":"Say hello in five words."}]}'

curl -s http://localhost:11434/v1/embeddings -H 'content-type: application/json' \
  -d '{"model":"nomic-embed-text","input":"hello world"}'
```

### D. Reuse models you already downloaded (for example from Syntix IWS)

Syntix `iws` stores models in `~/Downloads/Data/Syntix/ollama` and `~/Downloads/Data/Syntix/hf-cache`, the same layout used here, so nothing needs downloading again. Stop the `iws` containers first: they publish the same ports (`11434`, `8000`) and use the same files.

```bash
# copy once (keeps the originals), then use the new location
cp -R ~/Downloads/Data/Syntix/ollama/.   ~/ZeroCloud/ollama/
cp -R ~/Downloads/Data/Syntix/hf-cache/. ~/ZeroCloud/hf-cache/
make start && make list-models
```

Or skip the copy and set `DATA_DIR=~/Downloads/Data/Syntix` in `.env`, but `~/Downloads` is often cleaned or synced, so copying to a durable folder is safer. Once this stack is the single source of models, the `iws` project can drop its own Ollama and speech-to-text containers and use the endpoints above (that change is not made in `iws` yet).

### E. Setting this up on another machine

```bash
# on the new machine
git clone <this repository> && cd ZeroCloud
make setup && make start && make setup-models     # downloads again

# or copy the models you already have (both stacks stopped)
rsync -a ~/ZeroCloud/ user@new-machine:~/ZeroCloud/
```

Model files are portable between machines of the same OS and CPU family; after copying, `make list-models` should show them.

## 💻 Coding models

Code assistants (editor plugins, terminal agents) can use the same Ollama endpoint. Coding models have their own variables in `.env` and are downloaded by the same `make setup-models` as everything else. With the defaults they add about 6 GB; set `CODE_MODELS=""` and `CODE_COMPLETION_MODELS=""` to skip them.

```bash
# edit CODE_MODELS / CODE_COMPLETION_MODELS in .env if you want other models, then:
make start
make setup-models             # installed models are skipped; FORCE=1 pulls again
make list-models
```

### Two roles, two kinds of model

| Role | Variable | What suits it | Default |
| ---- | -------- | ------------- | ------- |
| Chat, edit and agent tasks (explain, refactor, write tests) | `CODE_MODELS` | the biggest model your RAM allows | `qwen2.5-coder:7b` |
| Autocomplete while typing (fill-in-the-middle) | `CODE_COMPLETION_MODELS` | a small, fast model: latency matters more than size | `qwen2.5-coder:1.5b` |

### Choosing a model by memory

Sizes are rough 4-bit downloads; the memory to run a model is about 1.5 times its download, plus room for a long context.

| Model | Download | Memory to run | Notes |
| ----- | -------- | ------------- | ----- |
| `qwen2.5-coder:1.5b` | ~1 GB | 4 GB | autocomplete |
| `qwen2.5-coder:3b` / `starcoder2:3b` | ~2 GB | 4–6 GB | autocomplete, a bit better |
| `qwen2.5-coder:7b` | ~5 GB | 8 GB | all-rounder (default) |
| `qwen2.5-coder:14b` | ~9 GB | 16 GB | noticeably stronger |
| `deepseek-coder-v2:16b` | ~9 GB | 16 GB | mixture-of-experts, quick for its size |
| `qwen2.5-coder:32b` | ~20 GB | 32 GB | strongest of the Qwen2.5-Coder family |
| `qwen3-coder:30b` | ~19 GB | 32 GB | newer, aimed at agentic coding |

Model names and sizes change over time: check [ollama.com/library](https://ollama.com/library) for what is current, and read each model's licence before commercial use.

### Connect a coding tool

Use the OpenAI-compatible settings, or the tool's built-in Ollama provider:

| Setting | Value |
| ------- | ----- |
| Base URL | `http://localhost:11434/v1` (from a container: `http://zerocloud-ollama:11434/v1`) |
| API key | any non-empty text, for example `ollama` |
| Chat / edit model | a name from `CODE_MODELS` |
| Autocomplete model | a name from `CODE_COMPLETION_MODELS` |

```bash
# quick test
curl -s http://localhost:11434/v1/chat/completions -H 'content-type: application/json' \
  -d '{"model":"qwen2.5-coder:7b","messages":[{"role":"user","content":"Write a Python function that reverses a string."}]}'

# Aider (terminal pair-programmer)
OLLAMA_API_BASE=http://127.0.0.1:11434 aider --model ollama_chat/qwen2.5-coder:7b
```

Example for the Continue editor extension (its config format changes between versions, so check its docs):

```yaml
models:
  - name: Qwen2.5 Coder 7B
    provider: ollama
    model: qwen2.5-coder:7b
    apiBase: http://localhost:11434
    roles: [chat, edit, apply]
  - name: Qwen2.5 Coder 1.5B
    provider: ollama
    model: qwen2.5-coder:1.5b
    apiBase: http://localhost:11434
    roles: [autocomplete]
```

### Tips

- **Use native Ollama for autocomplete.** In Docker on macOS the models run on the CPU, which is usually too slow for typing-time suggestions. See [Faster on a Mac](#faster-on-a-mac); the endpoint stays the same.
- **Give the model a longer context.** Ollama's default context window is small, so code assistants may seem to ignore files or cut answers short. Recent Ollama versions read the `OLLAMA_CONTEXT_LENGTH` environment variable (for example `16384`); add it under `environment:` on the `ollama` service in `docker-compose.yml`. A longer context uses more memory. I haven't verified this against the image version you pull.
- **Keep two models loaded only if RAM allows.** Chat and autocomplete models are loaded on demand and unloaded after a few idle minutes; running both at once needs the sum of their memory.
- **Remove what you don't use:** `make remove-models` frees the disk space of the models listed in `.env`. A model you pulled by hand and never listed (for example `qwen2.5-coder:14b`) is not touched; remove it with `ollama rm qwen2.5-coder:14b`.

## ⚡ Faster on a Mac

Containers on macOS run on the CPU only. For much faster chat and embeddings, use the native Ollama app (it uses the Apple GPU) and keep only the speech-to-text container. You don't have to configure anything:

```bash
make start           # sees an Ollama already answering on :11434, uses it, starts only speech2text
make setup-models    # downloads the models into that native Ollama (needs the `ollama` command)
make list-models     # says which Ollama it is talking to
```

`make start` does not launch the native Ollama for you. If none is running, it starts the Ollama container (CPU only on a Mac) and prints a note; to use the native one, run `make stop`, start it yourself (open the Ollama app, or run `ollama serve`), then `make start` again.

`make start` only uses a running Ollama when nothing else was requested and the process on the port answers like Ollama. Otherwise it stops with a message that explains the options. You can also ask for it explicitly with `make start SERVICES=speech2text`.

Clients keep using `http://localhost:11434/v1` unchanged. From a container, use `http://host.docker.internal:11434/v1` (the `zerocloud-ollama` name does not exist in this mode). Models then live in the native Ollama's own folder (normally `~/.ollama`), not in `DATA_DIR/ollama`; only the speech-to-text models are stored under `DATA_DIR`. The full comparison and a Compose example for clients are in [Which Ollama is serving](#which-ollama-is-serving-the-container-or-a-native-one).

## 🔒 Security

- Ports are published on `127.0.0.1` only. There is no authentication, so don't expose them beyond the machine.
- Never commit `.env`; only `.env.sample` is tracked.
- Model data lives in `DATA_DIR`, outside the repository.

## 📁 Project Layout

```
ZeroCloud/
├── docker-compose.yml   # ollama, speech2text, and the shared "zerocloud" network
├── Makefile             # setup, start, stop, status, logs, setup-models, list-models, …
├── .env.sample          # DATA_DIR, images, ports, model lists (general and coding)
├── .gitignore           # ignores .env
└── README.md            ← you are here
```

## 🛠️ Troubleshooting

| Issue | Fix |
| ----- | --- |
| `Error: … .env not found` | `make setup` |
| `make start`: "port 11434 (or 8000) is already in use" | Something else holds the port: the native Ollama app, or the `iws` stack (`syntix-ollama`, `syntix-speech2text`). If it is an Ollama, `make start` uses it automatically (or run `make start SERVICES=speech2text`); otherwise stop it, or change `OLLAMA_PORT` / `STT_PORT` in `.env` |
| `the ollama container is not running` / `Skipped … the speech2text container is not running` | `make start`, then retry. `make list-models` only reports it; `make setup-models` and `make remove-models` skip that part and exit with an error |
| `the Docker daemon is not running` | Start Docker Desktop, then retry |
| `network zerocloud … could not be found` (other project) | Run `make start` here first |
| `model … not found` from a client | `make setup-models`, and make sure the client uses a name from `make list-models` |
| Very slow answers | CPU-only Docker: use a smaller model (`llama3.2:3b`) or the native Ollama app ([Faster on a Mac](#faster-on-a-mac)) |
| Container is killed / out of memory | Raise Docker Desktop memory or use a smaller model |
| Transcription hangs or fails while offline | Set `HF_HUB_OFFLINE=1` on the `speech2text` service so it uses only the cached model (untested here) |
| `make setup-models` re-downloads nothing | Expected: installed models are skipped; `FORCE=1` pulls again |
| Code assistant ignores files or cuts answers short | The context window is too small; see [Coding models → Tips](#coding-models) |
| Autocomplete is laggy | Use a smaller `CODE_COMPLETION_MODELS` entry and native Ollama instead of Docker on a Mac |

## 📚 References

| Link | Description |
| ---- | ----------- |
| [Ollama](https://github.com/ollama/ollama) | Local LLM runtime |
| [Ollama OpenAI compatibility](https://github.com/ollama/ollama/blob/main/docs/openai.md) | `/v1` chat and embeddings API |
| [Ollama model library](https://ollama.com/library) | Model names and sizes |
| [Speaches](https://github.com/speaches-ai/speaches) | OpenAI-compatible faster-whisper server |

## 👤 Author

- **Rohtash Lakra** — [@rslakra](https://github.com/rslakra)
