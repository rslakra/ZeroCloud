# ZeroCloud

A small, reusable local stack for testing before you deploy: run AI models on your own machine **once** and use them from any project, and start local infra services (databases, an image registry, an AWS emulator, a mail catcher) when you need them. No cloud account, no API keys, and nothing leaves your machine (ports are published on `127.0.0.1` only).

- **Model-agnostic.** Nothing is tied to a model family. The chat, embedding, coding and speech-to-text models are just names in lists in `.env`; change a name, run `make setup-models`, and you are on a different model. Models are downloaded a single time into one folder on disk (`DATA_DIR`), so you don't pay the disk space or the download again for each project.
- **Plain API, no ZeroCloud code in your projects.** Clients talk to the OpenAI-compatible REST API (`/v1`), so any app, SDK or editor plugin that can call such an endpoint works by changing a base URL.
- **Local by design.** One command starts it, one folder holds the models, and `make stop` leaves your downloads on disk.

Besides the AI containers, ZeroCloud can run **local infra services** (databases, an image registry, an AWS emulator with S3, a mail catcher) so you can test an app end to end on your machine before deploying it to a cloud. See [Local infra services](#-local-infra-services).

Today the AI stack runs **Ollama** (chat, embedding and coding models) and **Speaches** (faster-whisper speech-to-text). Clients only see the OpenAI-style API, so another OpenAI-compatible server could replace either one without any client change. The provisioning commands (`make setup-models`, `verify-models`, `check-updates`, `update-models`, `list-models`, `remove-models`) use Ollama's tooling, though, so swapping the backend also means adapting the Makefile and `docker-compose.yml`.

## 🚀 Quick Start

```bash
cd ZeroCloud
make setup           # creates .env from .env.sample — review DATA_DIR and the model lists
make start           # starts the containers
make setup-models    # downloads every model listed in .env, coding models included (first run only)
make check           # confirms the endpoints answer
```

The default model lists in `.env.sample` include several large Qwen coding models and download about 135 GB in total. Trim `CODE_MODELS` and `CODE_COMPLETION_MODELS` in `.env` to what your machine can run before `make setup-models` (see [Coding models](#-coding-models)).

Endpoints once it is running:

- Ollama (chat + embeddings): `http://localhost:11434/v1`
- Speech-to-text: `http://localhost:8000/v1`

### Infra services (optional)

```bash
make start-infra     # databases, image registry, LocalStack (AWS), Mailpit, Adminer
make show-infra      # URLs and connection strings
make check-infra     # are they answering?
```

Ports, credentials and details: [Local infra services](#-local-infra-services).

### Usage

```bash
make help            # list targets
make setup           # create .env from .env.sample (never overwrites an existing .env)
make start           # start everything (or: make start SERVICES=ollama)
make check           # test that both endpoints answer
make stop            # stop ALL containers, AI and infra (data stays on disk)
make start-infra     # start the infra services (GROUP=db|registry|aws|tools or SERVICES="postgres redis")
make stop-infra      # stop only the infra services (same options)
make clear-infra     # stop and delete the infra containers AND their images (asks first; YES=1 skips)
make show-infra      # URLs and connection strings for the infra services
make check-infra     # test that the running infra services answer
make db-create ENGINE=postgres DB=shop   # create a database (engines: postgres, mysql, mongo)
make db-list         # list the databases you created
make db-backup       # dump every database into DATA_DIR/<engine>/backups/<database>/
make db-restore ENGINE=postgres DB=shop  # restore the newest backup (FILE=path to pick one)
make status          # container status
make logs            # follow logs (or: make logs SERVICES=ollama)
make setup-models    # download all listed models; installed ones are skipped (FORCE=1 re-pulls)
make verify-models   # offline check: is every model listed in .env on disk? (exit 1 if not)
make check-updates   # online: which listed models have a newer version? (downloads nothing)
make update-models   # online: pull only the listed models that have a newer version
make find-models     # online: list the newest official Ollama models (QUERY=qwen LIMIT=20)
make list-models     # per server and port: models installed / loaded, their role and what they are for
make lms-start       # optional: start the LM Studio server (http://localhost:1234/v1)
make lms-stop        # stop the LM Studio server
make remove-models   # remove the models listed in .env (asks first; YES=1 skips; MODELS="a b" limits)
make disk-usage      # size of the model folders
make show-config     # Makefile variables
```

All targets resolve paths from the folder that contains the Makefile, so `make -C ZeroCloud start` works from anywhere.

## ✨ Features

- **Download once, reuse everywhere** — one data folder, shared by every project that connects
- **Generic, editable model lists** — `LLM_MODELS`, `EMBEDDING_MODELS` and `STT_MODELS` in `.env`; add or remove names and re-run `make setup-models`
- **Coding models included** — `CODE_MODELS` (chat / edit / agent) and `CODE_COMPLETION_MODELS` (editor autocomplete) are downloaded by `make setup-models` with everything else; leave them empty to skip ([details](#-coding-models))
- **Optional LM Studio support** — `LMSTUDIO_MODELS` is handled by the same `make setup-models`, `verify-models`, `list-models` and `remove-models` as the Ollama models, and `make lms-start` / `lms-stop` run its server, so clients with an "LM Studio" provider find models too ([details](#-lm-studio-optional))
- **Idempotent** — `make setup-models` skips installed models, so it is safe to re-run and works offline once everything is downloaded
- **Stays current on demand** — `make check-updates` shows which models have a newer build, `make update-models` pulls only those, and `make find-models` lists new official models to consider ([details](#keeping-models-current))
- **Three ways to connect** — from the host, from another container through a shared Docker network, or through `host.docker.internal`
- **Durable storage** — defaults to `~/ZeroCloud`, outside `~/Downloads`
- **Infra services on demand** — Postgres, MySQL, MongoDB, Redis, an image registry with a web UI, LocalStack (AWS), Mailpit and Adminer start only when you run `make start-infra`, each with its own data folder ([details](#-local-infra-services))
- **Per-database backups** — `make db-create`, `db-backup` and `db-restore` keep a dump folder per database
- **Clean-up** — `make stop-infra` stops the infra services, `make clear-infra` also deletes their Docker images

### Limits

- **CPU only in Docker on macOS.** Docker Desktop containers cannot use the Apple GPU, so large models are slow. See [Faster on a Mac](#faster-on-a-mac).
- **Memory.** `llama3.1:8b` needs roughly 8 GB of RAM; Docker Desktop must be allowed that much (Settings → Resources). Pick a smaller model on small machines. The large default coding models need far more (`qwen3-coder-next` wants 48–64 GB of unified memory, `qwen4:35b-a3b` about 48 GB): see [Choosing a model by memory](#choosing-a-model-by-memory).
- **Disk.** The default model lists add up to about 135 GB. `make disk-usage` shows what the models use.
- **No authentication.** Anyone who can reach the ports can use the models. They are bound to `127.0.0.1`; don't publish them further without adding a proxy with auth.
- **One stack per data folder.** Don't run two stacks against the same `DATA_DIR` at the same time.
- The Docker images (`ollama/ollama`, `speaches`) are configurable but were not started in this repository's CI. Check `STT_IMAGE` tags and model names against the upstream docs for your hardware.

## 🧪 Local infra services

Run the pieces a typical app needs in the cloud, locally, so you can test before you deploy. They use the Compose profile `infra` (plus one profile per group), so `make start` still starts only the AI containers and `make start-infra` starts these. The containers are named `zerocloud-*` and share the `zerocloud` network.

| Service | Container | Host address (default) | Group |
| ------- | --------- | ---------------------- | ----- |
| PostgreSQL 18 | `zerocloud-postgres` | `localhost:5432` | `db` |
| MySQL 8.4 | `zerocloud-mysql` | `localhost:3306` | `db` |
| MongoDB 7 | `zerocloud-mongo` | `localhost:27017` | `db` |
| Redis 7 | `zerocloud-redis` | `localhost:6379` | `db` |
| Docker image registry | `zerocloud-registry` | `localhost:5050` | `registry` |
| Registry web UI | `zerocloud-registry-ui` | <http://localhost:5051> | `registry` |
| LocalStack (AWS emulator: S3, SQS, SNS, DynamoDB, Lambda…) | `zerocloud-localstack` | `http://localhost:4566` | `aws` |
| Mailpit (catches outgoing mail) | `zerocloud-mailpit` | SMTP `localhost:1025`, inbox <http://localhost:8025> | `tools` |
| Adminer (Postgres / MySQL web UI) | `zerocloud-adminer` | <http://localhost:8088> | `tools` |

The Postgres address is `localhost:5432` unless something else already uses that port. Postgres.app, for example, does by default; then set `POSTGRES_PORT=5433` (or any free port) in `.env`, and `make show-infra` prints the real address. `make start-infra` checks all the ports first and stops with a message if one is taken, so you never get a half-started stack.

```bash
make start-infra                    # everything above
make start-infra GROUP=db           # only the databases (groups: db, registry, aws, tools)
make start-infra SERVICES="postgres redis"
make show-infra                     # connection strings, built from your .env
make check-infra                    # are the running ones answering?
make stop-infra                     # stop the infra services, keep the AI containers (data stays on disk)
make clear-infra                    # also delete their Docker images to free disk space (asks first)
```

Default credentials are `zerocloud` for every user, password and database name. To see the values your stack really uses (they come from `.env`), run `make show-infra`: it prints connection URLs and a **Logins** table with the user, password and database of each service, plus how to fill in Adminer's login form. Change them in `.env`; note that users and databases are created only when a data folder is empty, so after changing them delete the matching folder under `DATA_DIR` (for example `~/ZeroCloud/postgres/data`). Pin the `*_IMAGE` variables to the versions you run in the cloud. Postgres is `postgres:18` by default; Postgres 18 stores its files under `/var/lib/postgresql/18/docker`, so the compose file mounts `$DATA_DIR/postgres/data` at `/var/lib/postgresql`. To run an older image such as `postgres:15`, also change that mount target in `docker-compose.yml` to `/var/lib/postgresql/data`. A data folder can't be shared between major versions: if you already started Postgres 16 from this stack, either move `$DATA_DIR/postgres` aside (your old data stays in it; note that the old layout had the files directly in that folder, the new one uses `postgres/data`) or migrate with `pg_dump` / `pg_upgrade`.

### Freeing disk space: `make clear-infra`

`make stop-infra` removes the containers but keeps the Docker images, so the next start is quick. `make clear-infra` also deletes the images the infra services use, which frees disk space (LocalStack alone is about 1.8 GB). It lists what it will delete and asks first; `YES=1` skips the question. It takes the same `GROUP=` and `SERVICES=` options as `stop-infra`.

- Your data under `DATA_DIR` is **not** touched, and neither are the AI containers and images.
- An image that another container still uses is kept, never forced.
- The images are downloaded again on the next `make start-infra`.

### One folder per container, and per database

Each database server (Postgres, MySQL, MongoDB) has its own folder with `data/`, `init/` and `backups/`. A server stores **all** its databases together in `data/`, in the engine's own file format, so it cannot keep a separate folder per database there. The per-database sub-folders are for backups and are created for you:

```bash
make db-create ENGINE=postgres DB=shop     # creates the database and backups/shop/
make db-create ENGINE=mysql DB=shop        # MySQL also grants it to MYSQL_USER
make db-list                               # databases in every running engine (system ones hidden)
make db-backup                             # every database of every running engine
make db-backup ENGINE=postgres DB=shop     # one database -> ~/ZeroCloud/postgres/backups/shop/shop-<time>.sql.gz
make db-restore ENGINE=postgres DB=shop    # newest backup; FILE=path/to/file.sql.gz to pick another
```

Backups are logical dumps (`pg_dump`, `mysqldump`, `mongodump`), so they also work to move data to a real cloud database. Restore into an empty database: a dump is replayed as is. MongoDB backups are `.archive.gz` files and creating a database there adds a small `_zerocloud` collection, because Mongo only creates databases on first write. Redis has numbered databases rather than named ones, so it only has `data/`.

To create databases automatically, put a `.sql` (or `.sh`) file in `init/`, for example `~/ZeroCloud/postgres/init/01-shop.sql` with `CREATE DATABASE shop;`. Those scripts run **only on the first start with an empty `data/`**; use `make db-create` for an already running server.

### Pushing an image to the local registry

```bash
docker tag my-app localhost:5050/my-app:dev
docker push localhost:5050/my-app:dev
curl -s http://localhost:5050/v2/_catalog        # or browse http://localhost:5051
docker pull localhost:5050/my-app:dev
```

Docker treats `localhost` registries as trusted, so no TLS or `insecure-registries` setting is needed from the host. The registry listens on `5050` rather than `5000` because macOS AirPlay Receiver already uses `5000`. Other machines or a Kubernetes cluster that pulls from it need the registry reachable by name and configured as insecure; that is not set up here.

### Using the services from another project

From the host, use the `localhost` addresses above. From a container, join the `zerocloud` network (see [Reusing the models](#-reusing-the-models-from-another-project), option B) and use the container name with the container's own port:

| Service | URL from a container on the network |
| ------- | ----------------------------------- |
| Postgres | `postgresql://zerocloud:zerocloud@zerocloud-postgres:5432/zerocloud` |
| MySQL | `mysql://zerocloud:zerocloud@zerocloud-mysql:3306/zerocloud` |
| MongoDB | `mongodb://zerocloud:zerocloud@zerocloud-mongo:27017/?authSource=admin` |
| Redis | `redis://zerocloud-redis:6379` |
| Registry | `zerocloud-registry:5000` |
| S3, SQS, SNS… (LocalStack) | `http://zerocloud-localstack:4566` (use path-style S3 addressing) |
| SMTP (Mailpit) | `zerocloud-mailpit:1025`, no TLS, no login |

### Notes and limits

- Every container has its own folder under `DATA_DIR` (see [Where the data is stored](#-where-the-data-is-stored)), so data never mixes between containers. Mailpit messages are not kept after a restart. LocalStack keeps its state in `localstack/data`, but I'm not sure the free edition restores resources after a restart, so don't depend on it.
- LocalStack: use any non-empty access key and secret and region `us-east-1`. The image is pinned to `localstack/localstack:4.14`, the newest tag that starts without an account token (I tested it, and `2026.3`; tags from `2026.3` on, including `latest`, exit with "License activation failed" unless `LOCALSTACK_AUTH_TOKEN` is set). It gets no further updates; to use a newer one, set `LOCALSTACK_IMAGE` and a token from <https://app.localstack.cloud>. Lambda needs the Docker socket, which is off by default because it gives the container control of Docker on this machine (see the commented line in `docker-compose.yml`). For S3 use LocalStack, for example `aws --endpoint-url http://localhost:4566 s3 mb s3://my-bucket`. There is no MinIO: its official Docker images are no longer published (`minio/minio` on Docker Hub and `quay.io/minio/minio` both fail to pull).
- The databases listen on `127.0.0.1` with simple passwords. This is for local testing only; never reuse these credentials anywhere real.
- Adminer covers Postgres and MySQL. For MongoDB and Redis use `mongosh` / `redis-cli` (`docker exec -it zerocloud-mongo mongosh -u zerocloud -p zerocloud`) or a desktop client.
- `make stop` stops **everything**, AI and infra; `make stop-infra` stops only the infra services; `make clear-infra` also deletes their images (see [Freeing disk space](#freeing-disk-space-make-clear-infra)).
- **What was tested** (Docker Desktop on a Mac): the images pull and start, `make check-infra` sees their ports answer, and LocalStack 4.14 creates and deletes an S3 bucket. **Not tested:** the `make db-*` backup and restore commands, `make clear-infra` actually deleting (only its cancel path was run), Lambda, and `init/` scripts. Some images (for example Mongo) can be slow or unhappy on bind mounts with older Docker Desktop file sharing; if so, switch Docker Desktop to VirtioFS.

## 📋 Prerequisites

- **Docker** with Compose v2 (`docker compose`)
- **`make`** and **`curl`** (`make check-infra` also uses `nc`, which macOS includes; `make check-updates` also uses `shasum` or `sha256sum`, `mktemp` and `awk`, which macOS and Linux include)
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
| `qwen4:35b-a3b` | code chat / edit / agent (default) | ~37 GB |
| `qwen3.8:27b` | code chat / edit / agent (default) | ~18 GB |
| `qwen3-coder-next` | code chat / edit / agent (default) | ~52 GB |
| `qwen3-coder:30b` | code autocomplete (default) | ~19 GB |
| `qwen3.5:9b` | code autocomplete (default) | ~7 GB |

## ⚙️ Configuration

### Environment variables (`.env`)

| Variable | Description | Default |
| -------- | ----------- | ------- |
| `DATA_DIR` | Base folder for all models (`~` is expanded by `make`) | `~/ZeroCloud` |
| `OLLAMA_IMAGE` / `STT_IMAGE` | Container images | `ollama/ollama:latest` / `ghcr.io/speaches-ai/speaches:latest-cpu` |
| `OLLAMA_PORT` / `STT_PORT` | Ports published on `127.0.0.1` | `11434` / `8000` |
| `POSTGRES_*`, `MYSQL_*`, `MONGO_*`, `REDIS_*`, `REGISTRY_*`, `LOCALSTACK_*`, `MAILPIT_*`, `ADMINER_*` | Image, port and credentials of each [infra service](#-local-infra-services); all are listed in `.env.sample` and have the same defaults in `docker-compose.yml` | see `.env.sample` |
| `LLM_MODELS` | Space-separated Ollama chat models | `"llama3.1:8b"` |
| `EMBEDDING_MODELS` | Space-separated Ollama embedding models | `"nomic-embed-text"` |
| `STT_MODELS` | Space-separated faster-whisper model ids | `"Systran/faster-whisper-small"` |
| `LMSTUDIO_PORT` | Port of the LM Studio server (optional, see [LM Studio](#-lm-studio-optional)) | `1234` |
| `LMSTUDIO_MODELS` | Space-separated LM Studio catalog names or Hugging Face URLs for `make setup-models`; empty downloads nothing | `""` |
| `CODE_MODELS` | Space-separated Ollama coding models for chat / edit / agent use; empty skips them | `"qwen2.5-coder:7b qwen4:35b-a3b qwen3.8:27b qwen3-coder-next"` |
| `CODE_COMPLETION_MODELS` | Space-separated Ollama models for editor autocomplete; empty skips them | `"qwen2.5-coder:1.5b qwen3-coder:30b qwen3.5:9b"` |

Several models are fine, for example `LLM_MODELS="llama3.1:8b qwen2.5:7b"`. Every embedding model has its own vector size; if a project stores embeddings, it must be configured with the size of the model it uses.

### Make variables

| Variable | What it does |
| -------- | ------------ |
| `SERVICES` | Limit `start` / `logs` to some services: `make start SERVICES=ollama`; also `start-infra` / `stop-infra` / `clear-infra`: `make start-infra SERVICES="postgres redis"` (`check-infra` always checks every infra port) |
| `GROUP` | `start-infra`, `stop-infra` and `clear-infra` act on one group of infra services: `make start-infra GROUP=db` (or `registry`, `aws`, `tools`) |
| `ENGINE` / `DB` / `FILE` | For `db-create`, `db-list`, `db-backup`, `db-restore`: the database server (`postgres`, `mysql`, `mongo`), the database name (letters, digits, `_`), and an explicit backup file to restore |
| `FORCE` | `make setup-models FORCE=1` pulls again even if installed |
| `MODELS` | Limits `make remove-models` to these space-separated names, which must be in the `.env` model lists (`MODEL` is accepted as an alias). Also limits `make check-updates` and `make update-models`; those accept any Ollama model name, and show the role `-` for one that isn't in a list |
| `QUERY` / `LIMIT` | For `make find-models`: only official models whose name matches `QUERY` (letters, digits, `.`, `_`, `-`), and at most `LIMIT` of them (default 20) |
| `YES` | `make remove-models YES=1` and `make clear-infra YES=1` run without asking for confirmation |
| `COMPOSE` | Compose command (default: `docker compose` with `--project-directory`, `--env-file` and `-f` pointing into this folder) |

### Names used by the containers

| What | Name |
| ---- | ---- |
| Compose project | `zerocloud` |
| Ollama container (service `ollama`, only when no native Ollama is serving) | `zerocloud-ollama` |
| Speech-to-text container (service `speech2text`) | `zerocloud-speech2text` |
| Dev service containers | `zerocloud-postgres`, `-mysql`, `-mongo`, `-redis`, `-registry`, `-registry-ui`, `-localstack`, `-mailpit`, `-adminer` |
| Docker network | `zerocloud` |

## 💾 Where the data is stored

```
$DATA_DIR/
├── ollama/      # Ollama models  → /root/.ollama in the container
├── hf-cache/    # Speech-to-text models (Hugging Face cache) → /home/ubuntu/.cache/huggingface/hub
├── postgres/    # one folder per container; mysql/ and mongo/ look the same
│   ├── data/            # engine files, all databases of this server (never edit by hand)
│   ├── init/            # *.sql / *.sh scripts, run once on the first start with an empty data/
│   └── backups/         # made by `make db-backup`
│       └── shop/        # one sub-folder per database
│           └── shop-20250101-120000.sql.gz
├── redis/data/          # Redis files
├── registry/data/       # pushed container images
└── localstack/data/     # LocalStack state and cache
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

To see which models each server (and port) has, what each is for, and which mode you are in:

```bash
make list-models     # the Ollama heading says "(the ollama container)" or "(a native Ollama)"
make status          # shows which zerocloud containers are running
```

`make list-models` prints one table per server: Ollama (`OLLAMA_PORT`), speech-to-text (`STT_PORT`) and LM Studio (`LMSTUDIO_PORT`). `STATE` is `loaded` (in memory now; Ollama loads a model on first use and unloads it when idle), `installed` or `available`. `ROLE` is the `.env` list the model is in (chat, embeddings, code chat/agent, autocomplete), and `BEST FOR` comes from [`models.info`](models.info). A model you pulled by hand and never listed in `.env` gets its role and description from `models.info` if it has a line there; otherwise the role is `-` and `BEST FOR` says to add a line. A server that isn't running is reported, not an error. It asks the servers over HTTP, so it needs neither the `ollama` nor the `lms` command; Docker is only used to label the Ollama mode. For Ollama models it also shows the model `ID` (the same 12 characters as `ollama list`) and the `SIZE` on disk; speech-to-text and LM Studio don't report these, so they show `-`. It doesn't show when a model was last modified: use `ollama list` for that.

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

Code assistants (editor plugins, terminal agents) can use the same Ollama endpoint. Coding models have their own variables in `.env` and are downloaded by the same `make setup-models` as everything else. With the defaults they add about 135 GB (the Qwen models in [Qwen models kept for offline use](#qwen-models-kept-for-offline-use) are most of it); set `CODE_MODELS=""` and `CODE_COMPLETION_MODELS=""` to skip them.

```bash
# edit CODE_MODELS / CODE_COMPLETION_MODELS in .env if you want other models, then:
make start
make setup-models             # installed models are skipped; FORCE=1 pulls again
make list-models
```

### Qwen models kept for offline use

`.env.sample` lists these Qwen models, so `make setup-models` downloads them once and they then work with no internet. Download sizes come from the Ollama registry; the memory figures are rough 4-bit estimates.

| Model (Ollama tag) | Architecture | Active params | Context | Download | Memory to run | Best for |
| ------------------ | ------------ | ------------- | ------- | -------- | ------------- | -------- |
| `qwen4:35b-a3b` | MoE | ~3.8B | 1M | ~37 GB | ~16–24 GB VRAM plus system RAM | best overall local coding, huge repositories, UI / frontend generation |
| `qwen3.8:27b` | dense | 27B | 256K | ~18 GB | ~17–24 GB VRAM | complex algorithmic logic, deep reasoning, multimodal debugging |
| `qwen3-coder-next` | hybrid MoE (80B) | 3B | 256K | ~52 GB | ~48–64 GB unified RAM | multi-file agent workflows (Cline, OpenCode, Aider) on Apple Silicon |
| `qwen3-coder:30b` | MoE (30B) | 3.3B | 256K | ~19 GB | ~18–24 GB VRAM | fill-in-the-middle autocomplete, fast bug fixes |
| `qwen3.5:9b` | dense | 9B | 128K–256K | ~7 GB | ~8 GB VRAM | entry-level GPUs, inline autocomplete, quick scripts |

Notes:

- The five models together are about 130 GB. Take out the names your machine can't run before `make setup-models`; an existing `.env` is never overwritten by `make setup`, so edit its `CODE_MODELS` and `CODE_COMPLETION_MODELS` lines.
- `qwen4:35b-a3b` is the registry's 4-bit (`q4_K_M`) build and is about 37 GB on disk, more than the 16–24 GB VRAM figure: Ollama keeps the rest in system RAM. A 35.9 GB `qwen4:35b-a3b-nvfp4` tag also exists.
- The registry has no `qwen3-coder:8b`, so the entry-level slot uses `qwen3.5:9b`.
- Ollama's model library changes; check a tag still exists with `curl -s -o /dev/null -w "%{http_code}\n" https://registry.ollama.ai/v2/library/qwen4/manifests/35b-a3b` (200 means it does).

To use them offline:

```bash
make start
make setup-models     # once, while online
make verify-models    # works with no internet: lists each model as ok or MISSING
```

### Keeping models current

Everything above works offline. These three commands need internet and are the only ones that look at what is new:

```bash
make find-models                      # newest official models in the Ollama library
make find-models QUERY=qwen LIMIT=10  # official models matching a name, marked if already in .env
make check-updates                    # has a model you listed been re-published? downloads nothing
make update-models                    # pull only the ones that changed (MODELS="a b" limits both)
```

- **What each line means.** Both commands print a table, so you can see what every model is for:

  ```
    STATUS         MODEL                  ROLE             BEST FOR
    up to date     llama3.1:8b            chat             General chat and reasoning, 128K context (default chat model)
    up to date     nomic-embed-text       embeddings       Text embeddings (768 dims) for search and RAG
    not installed  qwen3-coder:30b        autocomplete     Autocomplete (FIM) and fast bug fixes, 256K context
  ```

  `ROLE` is the `.env` list the model is in: `LLM_MODELS` is `chat`, `EMBEDDING_MODELS` is `embeddings`, `CODE_MODELS` is `code chat/agent`, `CODE_COMPLETION_MODELS` is `autocomplete`. `BEST FOR` comes from [`models.info`](models.info), one `name|description|role` line per model, with the name written exactly as in `.env` (Ollama's `:latest` tag is left off, so `llama3.2`, not `llama3.2:latest`). The `role` is optional and used only for a model that isn't in a `.env` list. A model without a line there still gets its `ROLE` and a blank description: add a line for any model you add yourself.
- **`check-updates` / `update-models`** compare each installed model with the registry. Ollama's local model ID is the SHA-256 of the model's manifest, and the registry serves the same manifest, so a different hash means a newer build of that tag. A pull then downloads only the changed layers. Models that aren't installed are reported as `not installed` and left to `make setup-models`. Speech-to-text models aren't covered; re-fetch one with `make setup-models FORCE=1`.
- **`find-models`** reads ollama.com's public search page and lists official `library/` models only (no community uploads). The page has no official API, so if its layout changes this command may print nothing; the other two use the registry and are not affected.
- **Choosing is still up to you.** "Newest" is not "best", and nothing is added to `.env` automatically: that way a download of tens of GB never starts unasked. Read the model's page for its tags, sizes, licence and benchmarks, add `name:tag` to the right list in `.env`, then run `make setup-models` and `make verify-models`.
- **Moving to a new generation** (for example from `qwen4` to a future `qwen5`) is the same step: replace the name in `.env`, run `make setup-models`, then `make remove-models MODELS="old-name"` once you no longer need the old one (it must still be listed in `.env` when you run that).
- **What was tested:** `find-models` (with and without `QUERY`) and `check-updates` / `update-models` against the installed models, all up to date at the time. The "UPDATE" result and the re-pull itself were not exercised, because nothing was out of date.

### Two roles, two kinds of model

| Role | Variable | What suits it | Default |
| ---- | -------- | ------------- | ------- |
| Chat, edit and agent tasks (explain, refactor, write tests) | `CODE_MODELS` | the biggest model your RAM allows | `qwen2.5-coder:7b`, `qwen4:35b-a3b`, `qwen3.8:27b`, `qwen3-coder-next` |
| Autocomplete while typing (fill-in-the-middle) | `CODE_COMPLETION_MODELS` | a small, fast model: latency matters more than size | `qwen2.5-coder:1.5b`, `qwen3-coder:30b`, `qwen3.5:9b` |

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
| `qwen3.8:27b` | ~18 GB | 24 GB | dense, deep reasoning |
| `qwen4:35b-a3b` | ~37 GB | 48 GB | MoE, 1M context |
| `qwen3-coder-next` | ~52 GB | 64 GB | 80B hybrid MoE, agent workflows |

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

## 🖥️ LM Studio (optional)

Some clients (Cline, Roo, Kilo, Continue…) have an **LM Studio** provider that looks for LM Studio's own server on port `1234`, not for Ollama. If you see "LM Studio (local): No models found", that server isn't running or has no models. ZeroCloud can manage LM Studio next to Ollama:

- LM Studio is a desktop app, so it runs **on the host, not in Docker**, and keeps its models in its own folder (`~/.lmstudio/models`), not in `DATA_DIR`. Ollama and LM Studio don't share model files.
- ZeroCloud drives it through LM Studio's `lms` command line tool. Install LM Studio from <https://lmstudio.ai>, open it once, and run `~/.lmstudio/bin/lms bootstrap` if `lms` isn't on your `PATH` (the Makefile also looks in `~/.lmstudio/bin`).

```bash
# 1. list the models you want in .env (names from the LM Studio catalog, or Hugging Face URLs)
#    LMSTUDIO_MODELS="some-catalog-name https://huggingface.co/<user>/<repo>"
make setup-models        # also downloads them with `lms get`; installed ones are skipped (FORCE=1 repeats)
make lms-start           # starts the server on LMSTUDIO_PORT (default 1234)
make list-models         # includes what LM Studio has on disk
make check               # also reports whether LM Studio answers
make lms-stop
```

Then pick the **LM Studio** provider in your client; it finds the server at `http://localhost:1234`, and models are loaded on first use. Any OpenAI-compatible client can use `http://localhost:1234/v1`; from a container use `http://host.docker.internal:1234/v1` (turn on "Serve on Local Network" in LM Studio's server settings if a container can't connect).

Notes:

- **Ports.** LM Studio (`1234`), Ollama (`11434`) and speech-to-text (`8000`) use different ports by default. `make start`, `make start-infra` and `make lms-start` compare every port in `.env` (AI, LM Studio and infra) and stop with an error naming both variables if two are equal. `make lms-start` also refuses to start if an Ollama already answers on `LMSTUDIO_PORT`.
- **One set of commands.** LM Studio models are managed by the same targets as the others. Only the server (`lms-start`, `lms-stop`) has its own, because LM Studio runs on the host and not in a container. Where LM Studio can't do the same thing as Ollama, the command says so:

  | Command | LM Studio models |
  | ------- | ---------------- |
  | `setup-models` | downloads each `LMSTUDIO_MODELS` entry with `lms get -y`; skips ones already in `lms ls` (matched by name) |
  | `verify-models` | checks the names against `lms ls` |
  | `list-models` | what the running server reports; when the server is off, `lms ls` (what is on disk) |
  | `remove-models` | LM Studio has no remove command, so it deletes the model's folder under `~/.lmstudio/models` (or `LMSTUDIO_MODELS_DIR`), after the usual confirmation, **only if exactly one folder matches the name**. If several match it lists them and skips; delete the right one in LM Studio (My Models) |
  | `check-updates` / `update-models` | not covered (`lms` has no update check); `make setup-models FORCE=1` downloads again |
  | `find-models` | not covered (searches Ollama only); run `lms get` with no name to browse LM Studio's catalog |
- **Tested:** the shell syntax of every changed target, and the `remove-models` folder matching on fake folders (one match is offered for deletion, two matches are skipped, answering `n` deletes nothing). **Not tested:** the real `lms` commands (`server start|stop`, `ls`, `get -y`), which I wrote from LM Studio's documentation. Options can differ between LM Studio versions; check `lms --help`.

## ⚡ Faster on a Mac

Containers on macOS run on the CPU only. For much faster chat and embeddings, use the native Ollama app (it uses the Apple GPU) and keep only the speech-to-text container. You don't have to configure anything:

```bash
make start           # sees an Ollama already answering on :11434, uses it, starts only speech2text
make setup-models    # downloads the models into that native Ollama (needs the `ollama` command)
make list-models     # says which Ollama it is talking to (container or native)
```

`make start` does not launch the native Ollama for you. If none is running, it starts the Ollama container (CPU only on a Mac) and prints a note; to use the native one, run `make stop`, start it yourself (open the Ollama app, or run `ollama serve`), then `make start` again.

`make start` only uses a running Ollama when nothing else was requested and the process on the port answers like Ollama. Otherwise it stops with a message that explains the options. You can also ask for it explicitly with `make start SERVICES=speech2text`.

Clients keep using `http://localhost:11434/v1` unchanged. From a container, use `http://host.docker.internal:11434/v1` (the `zerocloud-ollama` name does not exist in this mode). Models then live in the native Ollama's own folder (normally `~/.ollama`), not in `DATA_DIR/ollama`; only the speech-to-text models are stored under `DATA_DIR`. The full comparison and a Compose example for clients are in [Which Ollama is serving](#which-ollama-is-serving-the-container-or-a-native-one).

## 🔒 Security

- Ports are published on `127.0.0.1` only. There is no authentication, so don't expose them beyond the machine.
- The infra services use simple default passwords (`zerocloud`) for local testing only, and bind to `127.0.0.1`. Never reuse them anywhere real, and change them in `.env` if the machine is shared.
- Never commit `.env`; only `.env.sample` is tracked.
- Model data lives in `DATA_DIR`, outside the repository.

## 📁 Project Layout

```
ZeroCloud/
├── docker-compose.yml   # ollama, speech2text, infra services (profile "infra" and groups), and the shared "zerocloud" network
├── Makefile             # setup, start, stop, start-infra, clear-infra, db-*, status, logs, setup-models, …
├── .env.sample          # DATA_DIR, images, ports, credentials, model lists (general and coding)
├── models.info          # one "name|what it is good for|role" line per model, shown by list-models / check-updates / update-models
├── .gitignore           # ignores .env
└── README.md            ← you are here
```

## 🛠️ Troubleshooting

| Issue | Fix |
| ----- | --- |
| `Error: … .env not found` | `make setup` |
| `make start`: "port 11434 (or 8000) is already in use" | Something else holds the port: the native Ollama app, or the `iws` stack (`syntix-ollama`, `syntix-speech2text`). If it is an Ollama, `make start` uses it automatically (or run `make start SERVICES=speech2text`); otherwise stop it, or change `OLLAMA_PORT` / `STT_PORT` in `.env` |
| `the ollama container is not running` / `Skipped … the speech2text container is not running` | `make start`, then retry. `make list-models` only reports it (`not reachable on port …`); `make setup-models` and `make remove-models` skip that part and exit with an error |
| `the Docker daemon is not running` | Start Docker Desktop, then retry |
| `make start-infra`: "port … is already in use" | A local Postgres, MySQL, Redis… already holds the port (Postgres.app uses 5432). Stop it, or change that service's `*_PORT` in `.env`, for example `POSTGRES_PORT=5433` |
| Postgres / MySQL / Mongo ignores a new password or database name | They are applied only on the first start with an empty `data/` folder. Stop the service and delete its `data/` folder under `DATA_DIR` (for example `postgres/data`; keep `backups/`), then start again (this deletes its databases) |
| `docker push localhost:5050/...` fails | Check `make check-infra` and that the image is tagged with the `localhost:5050/` prefix |
| `localstack` shows "not running" and its log says "License activation failed" | Newer LocalStack images (tags from `2026.3`, including `latest`) need `LOCALSTACK_AUTH_TOKEN`. Use the pinned `localstack/localstack:4.14`, or set a token from <https://app.localstack.cloud> |
| `pull access denied` / `No such image` on `make start-infra` | An image name no longer exists (this happened to `minio/minio`). Fix or pin the matching `*_IMAGE` variable in `.env`, then run `make start-infra` again |
| An infra service shows "not running" in `make check-infra` | `make status` and `make logs SERVICES=<name>` show why; a container that keeps restarting is usually a bad image setting or a port clash |
| `network zerocloud … could not be found` (other project) | Run `make start` here first |
| Client says "LM Studio (local): No models found" | The client's LM Studio provider talks to LM Studio on port `1234`, not Ollama. Use its **Ollama** provider (`http://localhost:11434`), or set up LM Studio: [LM Studio (optional)](#-lm-studio-optional) |
| `… and … are both set to port …` | Two port variables in `.env` have the same value (for example `LMSTUDIO_PORT` and `OLLAMA_PORT`). Give one of them another port |
| `the LM Studio command line tool (lms) was not found` | LM Studio isn't installed yet, or was never opened. Install it from <https://lmstudio.ai> (or `brew install --cask lm-studio`), open the app once so it creates `~/.lmstudio/bin`, then run `~/.lmstudio/bin/lms bootstrap` and `make lms-start` again |
| `model … not found` from a client | `make setup-models`, and make sure the client uses a name from `make list-models` |
| Very slow answers | CPU-only Docker: use a smaller model (`llama3.2:3b`) or the native Ollama app ([Faster on a Mac](#faster-on-a-mac)) |
| Container is killed / out of memory | Raise Docker Desktop memory or use a smaller model |
| Transcription hangs or fails while offline | Set `HF_HUB_OFFLINE=1` on the `speech2text` service so it uses only the cached model (untested here) |
| `make setup-models` re-downloads nothing | Expected: installed models are skipped; `FORCE=1` pulls again, or use `make update-models` to pull only what changed |
| `make check-updates` says `cannot check` | No internet, or the registry has no such model name (a typo in `.env`, or a model that was removed) |
| `make find-models` prints nothing or `could not reach ollama.com` | Offline, or ollama.com changed its page layout; browse <https://ollama.com/library> instead |
| Code assistant ignores files or cuts answers short | The context window is too small; see [Coding models → Tips](#tips) |
| Autocomplete is laggy | Use a smaller `CODE_COMPLETION_MODELS` entry and native Ollama instead of Docker on a Mac |

## 📚 References

| Link | Description |
| ---- | ----------- |
| [Ollama](https://github.com/ollama/ollama) | Local LLM runtime |
| [Ollama OpenAI compatibility](https://github.com/ollama/ollama/blob/main/docs/openai.md) | `/v1` chat and embeddings API |
| [Ollama model library](https://ollama.com/library) | Model names and sizes |
| [LM Studio](https://lmstudio.ai/docs/cli) | Desktop LLM app and its `lms` CLI (optional backend) |
| [Speaches](https://github.com/speaches-ai/speaches) | OpenAI-compatible faster-whisper server |
| [LocalStack](https://github.com/localstack/localstack) | AWS emulator (pinned to 4.14; see [Notes and limits](#notes-and-limits)) |
| [Distribution registry](https://distribution.github.io/distribution/) | The `registry:2` image registry |
| [docker-registry-ui](https://github.com/Joxit/docker-registry-ui) | Web UI for the registry |
| [Mailpit](https://github.com/axllent/mailpit) | Local SMTP server with a web inbox |
| [Adminer](https://www.adminer.org/) | Web UI for Postgres and MySQL |

## 👤 Author

- **Rohtash Lakra** — [@rslakra](https://github.com/rslakra)
