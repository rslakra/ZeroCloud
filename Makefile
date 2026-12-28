.PHONY: help setup start stop status logs setup-models verify-models check-updates update-models find-models \
	list-models remove-models \
	lms-start lms-stop \
	disk-usage check show-config start-infra stop-infra clear-infra show-infra check-infra \
	db-create db-list db-backup db-restore

# =============================================================================
# ZeroCloud — shared local containers that any project can reuse:
#   AI:   Ollama + speech-to-text            (make start)
#   Dev:  Postgres, MySQL, MongoDB, Redis, image registry, LocalStack (AWS), Mailpit,
#         Adminer                            (make start-infra)
# Models and data are kept on disk under DATA_DIR.
# =============================================================================

# Root of the project = the folder that contains this Makefile, no matter where make is
# started from (`make -C path/to/ZeroCloud`, a subfolder, ...).
ROOT_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
ENV_FILE := $(ROOT_DIR)/.env

PROJECT_TITLE ?= ZeroCloud
COMPOSE ?= docker compose --project-directory "$(ROOT_DIR)" --env-file "$(ENV_FILE)" -f "$(ROOT_DIR)/docker-compose.yml"

.DEFAULT_GOAL := help

help:
	@echo ""
	@echo "$(PROJECT_TITLE)"
	@echo "=============================="
	@echo "Project root: $(ROOT_DIR)"
	@echo ""
	@echo "  make setup           Create .env from .env.sample"
	@echo "  make start           Start the containers; uses an Ollama already running on the port (optional: SERVICES=...)"
	@echo "  make setup-models    Download all models listed in .env: Ollama, speech-to-text and LM Studio (skips installed; FORCE=1 to re-pull)"
	@echo "  make check           Test that the endpoints answer"
	@echo "  make status          Show container status"
	@echo "  make logs            Follow container logs (optional: SERVICES=ollama)"
	@echo "  make stop            Stop ALL containers, AI and dev (data on disk is kept)"
	@echo ""
	@echo "  make start-infra     Start databases, registry, LocalStack, Mailpit, Adminer"
	@echo "                       Optional: GROUP=db|registry|aws|tools or SERVICES=\"postgres redis\""
	@echo "  make stop-infra      Stop only the infra services (same GROUP / SERVICES options)"
	@echo "  make clear-infra     Stop and delete the infra containers AND their images (asks first; YES=1 skips)"
	@echo "                       Data on disk and the AI containers are kept. Same GROUP / SERVICES options"
	@echo "  make show-infra      Print URLs and connection strings for the infra services"
	@echo "  make check-infra     Table of the infra services: state, port, endpoint, uptime, what each is for (same GROUP / SERVICES options)"
	@echo ""
	@echo "  make db-create       Create a database:  ENGINE=postgres|mysql|mongo DB=name"
	@echo "  make db-list         Table of databases: size, backups, latest backup, connection URL (optional: ENGINE=..., DB=...)"
	@echo "  make db-backup       Dump databases into DATA_DIR/<engine>/backups/<database>/ (optional: ENGINE=..., DB=...)"
	@echo "  make db-restore      Restore a database:  ENGINE=... DB=name (optional: FILE=path, default: the newest backup)"
	@echo ""
	@echo "  make lms-start       Start the LM Studio server (optional; needs LM Studio and its lms tool)"
	@echo "  make lms-stop        Stop the LM Studio server"
	@echo ""
	@echo "  make verify-models   Check, without the network, that every model listed in .env is on disk (exit 1 if not)"
	@echo "  make check-updates   Online: which listed Ollama models have a newer version in the registry (MODELS=\"a b\" limits)"
	@echo "  make update-models   Online: pull only the listed models that have a newer version (MODELS=\"a b\" limits)"
	@echo "  make find-models     Online: list newest official Ollama models (optional: QUERY=qwen LIMIT=20)"
	@echo "  make list-models     Per server and port: which models are installed / loaded, their role and what each is for"
	@echo "  make remove-models   Remove the models listed in .env, only those (asks first; YES=1 skips; MODELS=\"a b\" limits)"
	@echo "  make disk-usage      Show how much disk the models use"
	@echo "  make show-config     Print Makefile variables"
	@echo ""
	@echo "First time: make setup && make start && make setup-models"
	@echo ""

# Creates .env from .env.sample and explains what to do next. Safe to re-run: an existing
# .env is never overwritten.
setup:
	@if [ -f "$(ENV_FILE)" ]; then \
		echo "Your .env already exists, so it was left unchanged:"; \
		echo "  $(ENV_FILE)"; \
		echo "(To start over from the defaults, delete it and run: make setup)"; \
		missing=""; \
		for key in $$(grep -oE '^[A-Z_]+=' "$(ROOT_DIR)/.env.sample" | tr -d '='); do \
			grep -q "^$$key=" "$(ENV_FILE)" || missing="$$missing $$key"; \
		done; \
		if [ -n "$$missing" ]; then \
			echo ""; \
			echo "Settings in .env.sample that your .env does not have yet:$$missing"; \
			echo "  Copy the ones you want from .env.sample. A missing model list"; \
			echo "  (LLM_MODELS, CODE_MODELS, ...) means those models are not downloaded."; \
		fi; \
	else \
		cp "$(ROOT_DIR)/.env.sample" "$(ENV_FILE)"; \
		echo "Created your .env from .env.sample:"; \
		echo "  $(ENV_FILE)"; \
		echo "Open it and review DATA_DIR (where models are stored) and the model lists."; \
	fi
	@echo ""
	@echo "Models will be stored in: $$(grep -E '^DATA_DIR=' "$(ENV_FILE)" | head -1 | cut -d= -f2-)   (DATA_DIR in .env)"
	@echo ""
	@echo "Next steps:"
	@echo "  1. make start          start the containers"
	@echo "  2. make setup-models   download the models listed in .env"
	@echo "  3. make check          confirm both endpoints answer"

show-config:
	@echo "ROOT_DIR=$(ROOT_DIR)"
	@echo "ENV_FILE=$(ENV_FILE)"
	@echo "PROJECT_TITLE=$(PROJECT_TITLE)"
	@echo "COMPOSE=$(COMPOSE)"

define require_docker
@if ! command -v docker >/dev/null 2>&1; then echo "Error: docker not found." >&2; exit 1; fi
@if ! docker info >/dev/null 2>&1; then echo "Error: the Docker daemon is not running. Start Docker Desktop and try again." >&2; exit 1; fi
@if [ ! -f "$(ENV_FILE)" ]; then echo "Error: $(ENV_FILE) not found. Run: make setup" >&2; exit 1; fi
endef

# Loads .env, requires DATA_DIR and makes it absolute ("~" expanded) so docker compose gets
# a real path. COMPOSE passes --project-directory, so every path resolves against ROOT_DIR.
LOAD_ENV = set -a; . "$(ENV_FILE)"; set +a; \
	: "$${DATA_DIR:?DATA_DIR is not set in $(ENV_FILE)}"; \
	case "$$DATA_DIR" in "~"|"~/"*) DATA_DIR="$$HOME$${DATA_DIR\#"~"}";; esac; \
	export DATA_DIR

DATA_SUBDIRS = ollama hf-cache

# Shell snippet: exits with an error when two ports configured in .env are the same (Ollama, speech-to-text,
# LM Studio and every infra service), so a typo can't make two services fight for one port.
# Needs the .env values in the environment (see LOAD_ENV).
define port_clash_check
clash=""; seen=""; \
for pair in "OLLAMA_PORT:$${OLLAMA_PORT:-11434}" "STT_PORT:$${STT_PORT:-8000}" "LMSTUDIO_PORT:$${LMSTUDIO_PORT:-1234}" \
	"POSTGRES_PORT:$${POSTGRES_PORT:-5432}" "MYSQL_PORT:$${MYSQL_PORT:-3306}" "MONGO_PORT:$${MONGO_PORT:-27017}" \
	"REDIS_PORT:$${REDIS_PORT:-6379}" "REGISTRY_PORT:$${REGISTRY_PORT:-5050}" "REGISTRY_UI_PORT:$${REGISTRY_UI_PORT:-5051}" \
	"LOCALSTACK_PORT:$${LOCALSTACK_PORT:-4566}" "MAILPIT_SMTP_PORT:$${MAILPIT_SMTP_PORT:-1025}" \
	"MAILPIT_UI_PORT:$${MAILPIT_UI_PORT:-8025}" "ADMINER_PORT:$${ADMINER_PORT:-8088}"; do \
	pc_var="$${pair%%:*}"; pc_port="$${pair#*:}"; \
	for s in $$seen; do \
		if [ "$${s#*:}" = "$$pc_port" ]; then \
			echo "Error: $$pc_var and $${s%%:*} are both set to port $$pc_port. Give one of them another port in $(ENV_FILE)." >&2; clash=1; \
		fi; \
	done; \
	seen="$$seen $$pc_var:$$pc_port"; \
done; \
if [ -n "$$clash" ]; then exit 1; fi
endef

# Starts the containers (all of them, or only SERVICES=...). Creates the data folders first.
# Checks the ports before starting. If an Ollama (for example the native macOS app, which can use
# the GPU) already answers on OLLAMA_PORT, it is used and only speech2text is started.
start:
	$(require_docker)
	@$(LOAD_ENV); \
	$(port_clash_check); \
	for d in $(DATA_SUBDIRS); do mkdir -p "$$DATA_DIR/$$d"; done; \
	echo "Data folder: $$DATA_DIR"; \
	explicit="$(SERVICES)"; services="$$explicit"; \
	ollama_port="$${OLLAMA_PORT:-11434}"; stt_port="$${STT_PORT:-8000}"; \
	wants() { if [ -z "$$services" ]; then return 0; fi; case " $$services " in *" $$1 "*) return 0;; esac; return 1; }; \
	port_busy() { if command -v lsof >/dev/null 2>&1; then lsof -nP -iTCP:"$$1" -sTCP:LISTEN >/dev/null 2>&1; else nc -z 127.0.0.1 "$$1" >/dev/null 2>&1; fi; }; \
	port_owner() { lsof -nP -iTCP:"$$1" -sTCP:LISTEN 2>/dev/null | awk 'NR==2 {print $$1 " (PID " $$2 ")"}'; }; \
	if wants ollama && ! $(call is_running,ollama) && port_busy "$$ollama_port"; then \
		owner="$$(port_owner "$$ollama_port")"; \
		is_ollama=""; \
		curl -fsS "http://localhost:$$ollama_port/api/version" >/dev/null 2>&1 && is_ollama=1; \
		if [ -z "$$explicit" ] && [ -n "$$is_ollama" ]; then \
			echo ""; \
			echo "An Ollama is already running on port $$ollama_port$${owner:+ ($$owner)}."; \
			echo "Using it instead of the container (the native app is faster on a Mac)."; \
			echo "Starting only speech2text. Models are managed with: make setup-models"; \
			echo ""; \
			services="speech2text"; \
		else \
			echo "" >&2; \
			echo "Error: port $$ollama_port is already in use$${owner:+ by $$owner}, so the Ollama container cannot start." >&2; \
			echo "" >&2; \
			echo "What you can do:" >&2; \
			if [ -n "$$is_ollama" ]; then \
				echo "  - Use that Ollama instead:   make start SERVICES=speech2text" >&2; \
			fi; \
			echo "  - Stop whatever uses the port, then run: make start" >&2; \
			echo "  - Or run the container on another port: set OLLAMA_PORT=11435 in $(ENV_FILE)" >&2; \
			exit 1; \
		fi; \
	fi; \
	if wants speech2text && ! $(call is_running,speech2text) && port_busy "$$stt_port"; then \
		owner="$$(port_owner "$$stt_port")"; \
		echo "" >&2; \
		echo "Error: port $$stt_port is already in use$${owner:+ by $$owner}, so the speech2text container cannot start." >&2; \
		echo "" >&2; \
		echo "What you can do:" >&2; \
		echo "  - Stop whatever uses the port, then run: make start" >&2; \
		echo "  - Or run the container on another port: set STT_PORT=8001 in $(ENV_FILE)" >&2; \
		exit 1; \
	fi; \
	if wants ollama && ! $(call is_running,ollama) && [ "$$(uname -s)" = "Darwin" ] && command -v ollama >/dev/null 2>&1; then \
		echo ""; \
		echo "Note: no Ollama is running on port $$ollama_port, so the Ollama container will be started."; \
		echo "  Docker on a Mac has no GPU, so it is slow. To use the faster native Ollama instead:"; \
		echo "  run 'make stop', start it (open the Ollama app, or run: ollama serve), then 'make start' again."; \
		echo ""; \
	fi; \
	$(COMPOSE) up -d $$services
	@echo "Next (first run): make setup-models"

# Stops and removes ALL containers (AI and dev: --profile '*' includes the profile-only services);
# the models and data stay on disk in DATA_DIR.
stop:
	$(require_docker)
	@$(LOAD_ENV); $(COMPOSE) --profile '*' down

status:
	$(require_docker)
	@$(LOAD_ENV); $(COMPOSE) --profile '*' ps

logs:
	$(require_docker)
	@$(LOAD_ENV); $(COMPOSE) --profile '*' logs -f --tail=100 $(SERVICES)

# Succeeds when the compose service $(1) (ollama or speech2text) is running.
is_running = $(COMPOSE) ps --status running --services 2>/dev/null | grep -qx "$(1)"

# Shell snippet that decides where Ollama runs and defines `ollama_cli` (how to call the ollama
# command) plus `ollama_where` (a label for messages): the zerocloud-ollama container when it is
# running, otherwise a native Ollama (for example the macOS app) answering on OLLAMA_PORT.
# `ollama_where` stays empty when neither is available.
define ollama_pick
ollama_where=""; ollama_kind=""; \
if $(call is_running,ollama); then \
	ollama_where="the ollama container"; ollama_kind="container"; \
	ollama_cli() { $(COMPOSE) exec -T ollama ollama "$$@"; }; \
elif command -v ollama >/dev/null 2>&1 && curl -fsS "http://localhost:$${OLLAMA_PORT:-11434}/api/version" >/dev/null 2>&1; then \
	ollama_where="the native Ollama on port $${OLLAMA_PORT:-11434}"; ollama_kind="native"; \
	ollama_cli() { OLLAMA_HOST="127.0.0.1:$${OLLAMA_PORT:-11434}" ollama "$$@"; }; \
fi
endef

# Message printed when no Ollama can be reached.
OLLAMA_MISSING = no Ollama is reachable on port $${OLLAMA_PORT:-11434}. Run: make start (container), or start the native Ollama app.

# Pulls every Ollama model named in $(1), a shell word list such as "$$LLM_MODELS".
# Models that are already installed are skipped unless FORCE=1. Needs `ollama_cli` and `ollama_kind`
# (see ollama_pick).
# A new model can need a newer Ollama than the one running ("model requires ollama version vX or newer").
# When Ollama is the container, that is fixed automatically, once per run: the newest OLLAMA_IMAGE is
# pulled, the container is recreated (models live in DATA_DIR, so nothing is lost) and the pull is retried.
# A native Ollama is never touched: the models that need it are listed with the command to update it.
define pull_ollama
pull_failed=""; version_failed=""; ollama_upgraded=""; last_need=""; last_have=""; \
pull_log="$$(mktemp)"; \
pull_one() { \
	: > "$$pull_log"; po_rc="$$(mktemp)"; \
	{ ollama_cli pull "$$1" 2>&1; echo $$? > "$$po_rc"; } | tee "$$pull_log"; \
	po_code="$$(cat "$$po_rc")"; rm -f "$$po_rc"; return "$$po_code"; \
}; \
version_error() { grep -qi 'requires ollama version' "$$pull_log"; }; \
upgrade_ollama_container() { \
	echo "Updating the Ollama container: pulling the newest image, then recreating the container (models stay on disk)."; \
	$(COMPOSE) pull ollama || return 1; \
	$(COMPOSE) up -d ollama || return 1; \
	uo_ready=""; \
	for uo_i in $$(seq 1 30); do \
		if ollama_cli list >/dev/null 2>&1; then uo_ready=1; break; fi; \
		sleep 2; \
	done; \
	if [ -z "$$uo_ready" ]; then echo "The Ollama container did not become ready after the update." >&2; return 1; fi; \
	uo_ver="$$(curl -fsS -m 5 "http://localhost:$${OLLAMA_PORT:-11434}/api/version" 2>/dev/null | sed -n 's/.*"version" *: *"\([^"]*\)".*/\1/p')"; \
	echo "The Ollama container now runs version $${uo_ver:-unknown}."; \
}; \
for model in $(1); do \
	if [ -z "$(FORCE)" ] && ollama_cli show "$$model" >/dev/null 2>&1; then \
		echo "Already installed, skipping: $$model (FORCE=1 to pull again)"; \
	else \
		echo "Pulling: $$model"; \
		pull_ok=""; \
		if pull_one "$$model"; then pull_ok=1; fi; \
		if [ -z "$$pull_ok" ] && version_error && [ "$$ollama_kind" = "container" ] && [ -z "$$ollama_upgraded" ]; then \
			need="$$(sed -n 's/.*requires ollama version v\{0,1\}\([0-9][0-9.]*\).*/\1/p' "$$pull_log" | head -1)"; \
			have="$$(sed -n 's/.*current version is v\{0,1\}\([0-9][0-9.]*\).*/\1/p' "$$pull_log" | head -1)"; \
			echo ""; \
			echo "$$model needs Ollama $${need:+v$$need }or newer, but the container runs $${have:+v}$${have:-an older version}."; \
			ollama_upgraded=1; \
			if upgrade_ollama_container; then \
				echo "Retrying: $$model"; \
				if pull_one "$$model"; then pull_ok=1; fi; \
			fi; \
		fi; \
		if [ -z "$$pull_ok" ]; then \
			echo "Failed to pull: $$model" >&2; \
			if version_error; then \
				version_failed="$$version_failed $$model"; \
				last_need="$$(sed -n 's/.*requires ollama version v\{0,1\}\([0-9][0-9.]*\).*/\1/p' "$$pull_log" | head -1)"; \
				last_have="$$(sed -n 's/.*current version is v\{0,1\}\([0-9][0-9.]*\).*/\1/p' "$$pull_log" | head -1)"; \
			else \
				pull_failed="$$pull_failed $$model"; \
			fi; \
		fi; \
	fi; \
done; \
rm -f "$$pull_log"; \
if [ -n "$$version_failed" ]; then \
	echo "" >&2; \
	echo "These models need a newer Ollama (at least $${last_need:+v$$last_need}, running $${last_have:+v$$last_have}):$$version_failed" >&2; \
	if [ "$$ollama_kind" = "container" ]; then \
		echo "  The container image was already updated and is still too old. Check OLLAMA_IMAGE in $(ENV_FILE):" >&2; \
		echo "  a pinned tag never updates. Use ollama/ollama:latest or a newer tag, then: make stop && make start && make setup-models" >&2; \
	else \
		echo "  This is the native Ollama, which ZeroCloud does not update for you. Update it:" >&2; \
		if command -v brew >/dev/null 2>&1 && brew list --formula ollama >/dev/null 2>&1; then \
			echo "    brew upgrade ollama && brew services restart ollama" >&2; \
		else \
			echo "    download the latest from https://ollama.com/download (or: brew upgrade ollama), then restart Ollama" >&2; \
		fi; \
		echo "  Or let ZeroCloud run its own container, which it updates by itself: quit the native Ollama, then make start" >&2; \
	fi; \
	echo "  Then run make setup-models again; installed models are skipped." >&2; \
	status=1; \
fi; \
if [ -n "$$pull_failed" ]; then \
	echo "" >&2; \
	echo "These models could not be pulled:$$pull_failed" >&2; \
	echo "  - Check the model name and tag, or remove it from the lists in $(ENV_FILE)." >&2; \
	echo "  Then run make setup-models again; installed models are skipped." >&2; \
	status=1; \
fi
endef

# Downloads every model listed in .env: chat (LLM_MODELS), embeddings (EMBEDDING_MODELS),
# coding (CODE_MODELS, CODE_COMPLETION_MODELS) and speech-to-text (STT_MODELS). An empty list
# is skipped. Models that are already installed are skipped, so re-running changes nothing;
# use FORCE=1 to pull again (e.g. to update a moving tag).
setup-models:
	$(require_docker)
	@$(LOAD_ENV); status=0; \
	$(ollama_pick); \
	if [ -n "$$ollama_where" ]; then \
		echo "Using $$ollama_where for the Ollama models."; \
		$(call pull_ollama,$$LLM_MODELS $$EMBEDDING_MODELS $$CODE_MODELS $$CODE_COMPLETION_MODELS); \
	else \
		echo "Skipped the Ollama models: $(OLLAMA_MISSING)" >&2; status=1; \
	fi; \
	if $(call is_running,speech2text); then \
		for model in $$STT_MODELS; do \
			url="http://localhost:$${STT_PORT:-8000}/v1/models/$$model"; \
			if [ -z "$(FORCE)" ] && curl -fsS "$$url" >/dev/null 2>&1; then \
				echo "Already installed, skipping: $$model (FORCE=1 to fetch again)"; \
			else \
				echo "Fetching speech-to-text model: $$model"; \
				curl -fsS -X POST "$$url" >/dev/null \
					|| echo "Warning: could not pre-fetch $$model (the STT server may download it on first use)."; \
			fi; \
		done; \
	else \
		echo "Skipped the speech-to-text models: the speech2text container is not running. Run: make start" >&2; status=1; \
	fi; \
	if [ -n "$$LMSTUDIO_MODELS" ]; then \
		$(lms_pick); \
		if [ -z "$$lms_bin" ]; then \
			echo "Skipped the LM Studio models: $(LMS_MISSING)" >&2; status=1; \
		else \
			$(pull_lms); \
		fi; \
	fi; \
	exit $$status

# Offline check: confirms that every model listed in .env is already on disk, so it can be used
# with no internet. Uses only local data (`ollama show` reads the local model store; the speech-to-text
# models are looked up in DATA_DIR/hf-cache). Exits 1 when something is missing: run make setup-models
# once while online to fix that.
verify-models:
	$(require_docker)
	@$(LOAD_ENV); status=0; \
	$(ollama_pick); \
	if [ -n "$$ollama_where" ]; then \
		echo "Ollama models in $$ollama_where (local check, no download):"; \
		for model in $$LLM_MODELS $$EMBEDDING_MODELS $$CODE_MODELS $$CODE_COMPLETION_MODELS; do \
			if ollama_cli show "$$model" >/dev/null 2>&1; then \
				echo "  ok       $$model"; \
			else \
				echo "  MISSING  $$model"; status=1; \
			fi; \
		done; \
	else \
		echo "Cannot check the Ollama models: $(OLLAMA_MISSING)" >&2; status=1; \
	fi; \
	echo "Speech-to-text models in $$DATA_DIR/hf-cache:"; \
	for model in $$STT_MODELS; do \
		dir="$$DATA_DIR/hf-cache/models--$$(echo "$$model" | sed 's|/|--|g')"; \
		if [ -d "$$dir/snapshots" ] && [ -n "$$(ls -A "$$dir/snapshots" 2>/dev/null)" ]; then \
			echo "  ok       $$model"; \
		else \
			echo "  MISSING  $$model"; status=1; \
		fi; \
	done; \
	if [ -n "$$LMSTUDIO_MODELS" ]; then \
		$(lms_pick); \
		echo "LM Studio models (local check, no download):"; \
		if [ -z "$$lms_bin" ]; then \
			echo "  Cannot check: $(LMS_MISSING)" >&2; status=1; \
		else \
			lms_installed="$$("$$lms_bin" ls 2>/dev/null)"; \
			for model in $$LMSTUDIO_MODELS; do \
				base="$${model##*/}"; base="$${base%%@*}"; \
				if echo "$$lms_installed" | grep -qiF -- "$$base"; then \
					echo "  ok       $$model"; \
				else \
					echo "  MISSING  $$model"; status=1; \
				fi; \
			done; \
		fi; \
	fi; \
	if [ $$status -eq 0 ]; then echo "All listed models are available offline."; \
	else echo "Some models are missing. While online, run: make setup-models" >&2; fi; \
	exit $$status

# -----------------------------------------------------------------------------
# Keeping models current (needs internet; everything else works offline).
#
# A model tag such as qwen3-coder:30b can be re-published with new weights. Ollama's local model ID
# is the SHA-256 of the model's manifest, and the registry serves that same manifest, so hashing the
# registry's manifest and comparing it with the local ID shows whether a newer build exists without
# downloading anything. Speech-to-text models are not covered: re-fetch one with
# `make setup-models FORCE=1`.
# -----------------------------------------------------------------------------
# Shell functions: reg_digest NAME prints the first 12 hex digits of the registry manifest digest
# (returns 1 when the registry can't be reached or has no such model); local_id NAME prints the ID that
# `ollama list` shows for it (nothing when it is not installed). Needs `ollama_cli` (see ollama_pick).
define update_funcs
reg_digest() { \
	rd_name="$$1"; rd_tag=latest; \
	case "$$rd_name" in *:*) rd_tag="$${rd_name#*:}"; rd_name="$${rd_name%%:*}";; esac; \
	case "$$rd_name" in */*) ;; *) rd_name="library/$$rd_name";; esac; \
	rd_tmp="$$(mktemp)"; \
	if curl -fsS -m 30 -H "Accept: application/vnd.docker.distribution.manifest.v2+json" -o "$$rd_tmp" "https://registry.ollama.ai/v2/$$rd_name/manifests/$$rd_tag" 2>/dev/null; then \
		rd_sum="$$(if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$$rd_tmp"; else sha256sum "$$rd_tmp"; fi)"; \
		echo "$${rd_sum%% *}" | cut -c1-12; rd_rc=0; \
	else \
		rd_rc=1; \
	fi; \
	rm -f "$$rd_tmp"; return $$rd_rc; \
}; \
local_id() { \
	li_name="$$1"; \
	case "$$li_name" in *:*) ;; *) li_name="$$li_name:latest";; esac; \
	ollama_cli list 2>/dev/null | awk -v n="$$li_name" '$$1 == n {print $$2}'; \
}; \
model_role() { \
	case " $$LLM_MODELS " in *" $$1 "*) echo "chat"; return;; esac; \
	case " $$EMBEDDING_MODELS " in *" $$1 "*) echo "embeddings"; return;; esac; \
	case " $$CODE_MODELS " in *" $$1 "*) echo "code chat/agent"; return;; esac; \
	case " $$CODE_COMPLETION_MODELS " in *" $$1 "*) echo "autocomplete"; return;; esac; \
	case " $$LMSTUDIO_MODELS " in *" $$1 "*) echo "LM Studio"; return;; esac; \
	if [ -f "$(ROOT_DIR)/models.info" ]; then \
		mr_role="$$(awk -F'|' -v n="$$1" '$$1 == n {print $$3; exit}' "$(ROOT_DIR)/models.info")"; \
		if [ -n "$$mr_role" ]; then echo "$$mr_role"; return; fi; \
	fi; \
	echo "-"; \
}; \
model_note() { \
	if [ -f "$(ROOT_DIR)/models.info" ]; then \
		awk -F'|' -v n="$$1" '$$1 == n {print $$2; exit}' "$(ROOT_DIR)/models.info"; \
	fi; \
}
endef

# Compares every model in $$scan_models with the registry and prints one line each. Leaves the names
# that have a newer version in $$outdated, and counts the ones it could not check in $$unknown.
define scan_updates
outdated=""; unknown=0; \
printf "  %-14s %-22s %-16s %s\n" "STATUS" "MODEL" "ROLE" "BEST FOR"; \
for model in $$scan_models; do \
	lid="$$(local_id "$$model")"; \
	if [ -z "$$lid" ]; then state="not installed"; \
	elif ! rid="$$(reg_digest "$$model")"; then state="cannot check"; unknown=$$((unknown + 1)); \
	elif [ "$$lid" = "$$rid" ]; then state="up to date"; \
	else state="UPDATE"; outdated="$$outdated $$model"; fi; \
	printf "  %-14s %-22s %-16s %s\n" "$$state" "$$model" "$$(model_role "$$model")" "$$(model_note "$$model")"; \
done
endef

# Reports which listed Ollama models have a newer version in the registry. Downloads nothing.
# MODELS="a b" checks only those names; the default is every Ollama list in .env.
check-updates:
	$(require_docker)
	@$(LOAD_ENV); $(update_funcs); $(ollama_pick); \
	if [ -z "$$ollama_where" ]; then echo "Error: $(OLLAMA_MISSING)" >&2; exit 1; fi; \
	scan_models="$(strip $(MODELS))"; \
	if [ -z "$$scan_models" ]; then scan_models="$$LLM_MODELS $$EMBEDDING_MODELS $$CODE_MODELS $$CODE_COMPLETION_MODELS"; fi; \
	echo "Checking against registry.ollama.ai ($$ollama_where):"; \
	$(scan_updates); \
	echo ""; \
	if [ -n "$$outdated" ]; then echo "Newer versions exist for:$$outdated"; echo "Run: make update-models"; \
	elif [ "$$unknown" -gt 0 ]; then echo "$$unknown model(s) could not be checked (no network, or the registry has no such model)."; \
	else echo "Everything installed is up to date."; fi; \
	if [ -n "$$LMSTUDIO_MODELS" ]; then \
		echo "LM Studio models are not covered: lms has no update check. To download them again: make setup-models FORCE=1"; \
	fi

# Pulls only the installed models that have a newer version (a pull downloads just the changed
# layers). Models that are not installed are left alone: make setup-models installs them.
update-models:
	$(require_docker)
	@$(LOAD_ENV); $(update_funcs); $(ollama_pick); status=0; \
	if [ -z "$$ollama_where" ]; then echo "Error: $(OLLAMA_MISSING)" >&2; exit 1; fi; \
	scan_models="$(strip $(MODELS))"; \
	if [ -z "$$scan_models" ]; then scan_models="$$LLM_MODELS $$EMBEDDING_MODELS $$CODE_MODELS $$CODE_COMPLETION_MODELS"; fi; \
	echo "Checking against registry.ollama.ai ($$ollama_where):"; \
	$(scan_updates); \
	echo ""; \
	if [ -z "$$outdated" ]; then echo "Nothing to update."; exit 0; fi; \
	for model in $$outdated; do \
		echo "Updating: $$model"; \
		ollama_cli pull "$$model" || status=1; \
	done; \
	exit $$status

# Lists official models from the Ollama library: the most recently added or updated ones, or the
# ones matching QUERY (library order). LIMIT caps the list (default 20). "Newest" is not "best": read the
# model page for sizes, licence and benchmarks, then add a name to the right list in .env and run
# make setup-models. Community uploads (user/model) are left out on purpose.
find-models:
	@if ! command -v curl >/dev/null 2>&1; then echo "Error: curl not found." >&2; exit 1; fi
	@query="$(QUERY)"; limit="$(or $(LIMIT),20)"; \
	case "$$query" in *[!A-Za-z0-9._-]*) echo "Error: QUERY may contain only letters, digits, . _ and -." >&2; exit 1;; esac; \
	case "$$limit" in ""|*[!0-9]*) echo "Error: LIMIT must be a number." >&2; exit 1;; esac; \
	if [ -f "$(ENV_FILE)" ]; then set -a; . "$(ENV_FILE)"; set +a; fi; \
	known="$$LLM_MODELS $$EMBEDDING_MODELS $$CODE_MODELS $$CODE_COMPLETION_MODELS"; \
	if [ -n "$$query" ]; then url="https://ollama.com/search?q=$$query"; echo "Official Ollama models matching '$$query':"; \
	else url="https://ollama.com/search?o=newest"; echo "Newest official Ollama models:"; fi; \
	page="$$(curl -fsS -m 30 "$$url")" || { echo "Error: could not reach ollama.com (are you offline?)." >&2; exit 1; }; \
	names="$$(echo "$$page" | grep -oE 'href="/library/[^"/]+"' | sed 's|href="/library/||; s|"||' | awk '!seen[$$0]++' | head -n "$$limit")"; \
	if [ -z "$$names" ]; then echo "  (nothing found)"; exit 0; fi; \
	for n in $$names; do \
		mark=""; \
		case " $$known " in *" $$n "*|*" $$n:"*) mark="   <- already in .env";; esac; \
		echo "  $$n$$mark"; \
		echo "      https://ollama.com/library/$$n"; \
	done; \
	echo ""; \
	echo "To use one: add name:tag to LLM_MODELS, CODE_MODELS or CODE_COMPLETION_MODELS in $(ENV_FILE), then:"; \
	echo "  make setup-models && make verify-models"; \
	echo ""; \
	echo "LM Studio models: this search covers Ollama only. Run 'lms get' (no name) to browse LM Studio's catalog,"; \
	echo "then add the name to LMSTUDIO_MODELS in $(ENV_FILE) and run: make setup-models"

# Shows, for each server (Ollama, speech-to-text, LM Studio), its URL and port, the models it has, and
# what each model is for. Informational: a server that is not running is reported, not an error.
# It asks the running servers over HTTP, so it needs neither the ollama nor the lms command; Docker is
# only used to say whether Ollama is the container or a native one.
# ROLE comes from the .env list the model is in; BEST FOR comes from models.info; a model you added
# by hand and never listed shows "-".
# Ollama loads a model into memory on first use and unloads it when idle: "loaded" means in memory
# now, "installed" means on disk. Speech-to-text and LM Studio list what they can serve.
list-models:
	@if [ ! -f "$(ENV_FILE)" ]; then echo "Error: $(ENV_FILE) not found. Run: make setup" >&2; exit 1; fi
	@$(LOAD_ENV); \
	$(update_funcs); $(lms_pick); \
	json_values() { grep -oE "\"$$1\" *: *\"[^\"]*\"" | sed 's/^[^:]*: *"//; s/"$$//'; }; \
	plain_name() { case "$$1" in *:latest) echo "$${1%:latest}";; *) echo "$$1";; esac; }; \
	print_row() { printf "  %-34s %-12s %-10s %-8s %-16s %s\n" "$$2" "$$3" "$$1" "$$4" "$$5" "$$6"; }; \
	note_or_hint() { nh_note="$$(model_note "$$1")"; if [ -n "$$nh_note" ]; then echo "$$nh_note"; else echo "(no description: add a line to models.info)"; fi; }; \
	port="$${OLLAMA_PORT:-11434}"; \
	where=""; \
	if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then \
		if $(call is_running,ollama); then where=" (the ollama container)"; \
		elif curl -fsS -m 5 "http://localhost:$$port/api/version" >/dev/null 2>&1; then where=" (a native Ollama)"; fi; \
	fi; \
	echo ""; echo "Ollama$$where - http://localhost:$$port/v1 (chat, embeddings, coding)"; \
	if tags="$$(curl -fsS -m 5 "http://localhost:$$port/api/tags" 2>/dev/null)"; then \
		loaded="$$(curl -fsS -m 5 "http://localhost:$$port/api/ps" 2>/dev/null | json_values name)"; \
		rows="$$(mktemp)"; \
		echo "$$tags" | json_values name > "$$rows.n"; \
		echo "$$tags" | json_values digest | cut -c1-12 > "$$rows.d"; \
		echo "$$tags" | grep -oE '"size" *: *[0-9]+' | sed 's/[^0-9]//g' | awk '{ if ($$1 >= 1e9) printf "%.1f GB\n", $$1/1e9; else printf "%.0f MB\n", $$1/1e6 }' > "$$rows.s"; \
		paste -d'|' "$$rows.n" "$$rows.d" "$$rows.s" > "$$rows"; rm -f "$$rows.n" "$$rows.d" "$$rows.s"; \
		ollama_row() { \
			or_line="$$(awk -F'|' -v n="$$2" '$$1 == n {print $$2 "|" $$3; exit}' "$$rows")"; or_p="$$(plain_name "$$2")"; \
			print_row "$$1" "$$2" "$${or_line%%|*}" "$${or_line#*|}" "$$(model_role "$$or_p")" "$$(note_or_hint "$$or_p")"; \
		}; \
		print_row "STATE" "MODEL" "ID" "SIZE" "ROLE" "BEST FOR"; \
		for m in $$loaded; do ollama_row "loaded" "$$m"; done; \
		for m in $$(cut -d'|' -f1 "$$rows"); do \
			case " $$loaded " in *" $$m "*) continue;; esac; \
			ollama_row "installed" "$$m"; \
		done; \
		rm -f "$$rows"; \
		if [ -z "$$loaded" ]; then echo "  (nothing is loaded in memory right now; Ollama loads a model on first use)"; fi; \
	else \
		echo "  not reachable on port $$port (run: make start)"; \
	fi; \
	port="$${STT_PORT:-8000}"; \
	echo ""; echo "Speech-to-text - http://localhost:$$port/v1"; \
	if out="$$(curl -fsS -m 5 "http://localhost:$$port/v1/models" 2>/dev/null)"; then \
		ids="$$(echo "$$out" | json_values id)"; \
		if [ -z "$$ids" ]; then echo "  (no models yet; run: make setup-models)"; else \
			print_row "STATE" "MODEL" "ID" "SIZE" "ROLE" "BEST FOR"; \
			for m in $$ids; do print_row "installed" "$$m" "-" "-" "speech-to-text" "$$(note_or_hint "$$m")"; done; \
		fi; \
	else \
		echo "  not reachable on port $$port (run: make start)"; \
	fi; \
	port="$${LMSTUDIO_PORT:-1234}"; \
	echo ""; echo "LM Studio (optional) - http://localhost:$$port/v1"; \
	if out="$$(curl -fsS -m 5 "http://localhost:$$port/v1/models" 2>/dev/null)"; then \
		ids="$$(echo "$$out" | json_values id)"; \
		if [ -z "$$ids" ]; then echo "  (the server has no models; run: make setup-models)"; else \
			print_row "STATE" "MODEL" "ID" "SIZE" "ROLE" "BEST FOR"; \
			for m in $$ids; do print_row "available" "$$m" "-" "-" "LM Studio" "$$(note_or_hint "$$m")"; done; \
		fi; \
		if [ -n "$$lms_bin" ]; then echo "  Loaded in memory now (lms ps):"; "$$lms_bin" ps 2>/dev/null | sed 's/^/    /'; fi; \
	else \
		echo "  server not running on port $$port (run: make lms-start)"; \
		if [ -n "$$lms_bin" ]; then echo "  On disk (lms ls):"; "$$lms_bin" ls 2>/dev/null | sed 's/^/    /'; fi; \
	fi; \
	echo ""

# The reverse of setup-models: removes the models listed in .env (LLM_MODELS, EMBEDDING_MODELS,
# CODE_MODELS, CODE_COMPLETION_MODELS, STT_MODELS, LMSTUDIO_MODELS) that are installed, and nothing
# else, so models you added yourself are never touched. LM Studio has no remove command, so its model
# folder under ~/.lmstudio/models is deleted, but only when exactly one folder matches the name. MODELS="a b" limits it to those names, which must
# be in the .env lists. It shows what it will remove and asks first; YES=1 skips the question.
remove-models:
	$(require_docker)
	@$(LOAD_ENV); status=0; \
	ollama_set="$$LLM_MODELS $$EMBEDDING_MODELS $$CODE_MODELS $$CODE_COMPLETION_MODELS"; \
	stt_set="$$STT_MODELS"; \
	lms_set="$$LMSTUDIO_MODELS"; \
	requested="$(strip $(MODELS) $(MODEL))"; \
	in_list() { case " $$2 " in *" $$1 "*) return 0;; esac; return 1; }; \
	$(ollama_pick); \
	stt_up=""; if $(call is_running,speech2text); then stt_up=1; fi; \
	want_ollama=""; want_stt=""; want_lms=""; \
	if [ -z "$$requested" ]; then \
		want_ollama="$$ollama_set"; want_stt="$$stt_set"; want_lms="$$lms_set"; \
	else \
		for m in $$requested; do \
			if in_list "$$m" "$$ollama_set"; then want_ollama="$$want_ollama $$m"; \
			elif in_list "$$m" "$$stt_set"; then want_stt="$$want_stt $$m"; \
			elif in_list "$$m" "$$lms_set"; then want_lms="$$want_lms $$m"; \
			else echo "Skipping $$m: it is not in the model lists in $(ENV_FILE), so ZeroCloud did not install it."; \
			fi; \
		done; \
	fi; \
	remove_ollama=""; remove_stt=""; \
	if [ -n "$$want_ollama" ]; then \
		if [ -n "$$ollama_where" ]; then \
			for m in $$want_ollama; do \
				if ollama_cli show "$$m" >/dev/null 2>&1; then remove_ollama="$$remove_ollama $$m"; fi; \
			done; \
		else \
			echo "Skipped the Ollama models: $(OLLAMA_MISSING)" >&2; status=1; \
		fi; \
	fi; \
	if [ -n "$$want_stt" ]; then \
		if [ -n "$$stt_up" ]; then \
			for m in $$want_stt; do \
				if curl -fsS "http://localhost:$${STT_PORT:-8000}/v1/models/$$m" >/dev/null 2>&1; then remove_stt="$$remove_stt $$m"; fi; \
			done; \
		else \
			echo "Skipped the speech-to-text models: the speech2text container is not running. Run: make start" >&2; status=1; \
		fi; \
	fi; \
	lms_list="$$(mktemp)"; trap 'rm -f "$$lms_list"' EXIT; \
	if [ -n "$$want_lms" ]; then \
		lms_dir="$${LMSTUDIO_MODELS_DIR:-$$HOME/.lmstudio/models}"; \
		for m in $$want_lms; do \
			base="$${m##*/}"; base="$${base%%@*}"; \
			matches=""; \
			if [ -n "$$base" ]; then matches="$$(find "$$lms_dir" -mindepth 2 -maxdepth 2 -type d -iname "*$$base*" 2>/dev/null)"; fi; \
			count="$$(printf '%s\n' "$$matches" | grep -c .)"; \
			if [ "$$count" -eq 1 ]; then \
				echo "$$matches" >> "$$lms_list"; \
			elif [ "$$count" -gt 1 ]; then \
				echo "Skipping $$m: $$count folders in $$lms_dir match it, so it is unclear which to delete. Delete the right one in LM Studio (My Models):"; \
				echo "$$matches" | sed 's/^/    /'; \
			fi; \
		done; \
	fi; \
	if [ -z "$$remove_ollama$$remove_stt" ] && [ ! -s "$$lms_list" ]; then \
		echo "Nothing to remove: none of the models listed in $(ENV_FILE) are installed."; \
		exit $$status; \
	fi; \
	echo "These models are listed in your .env and installed, so they will be removed:"; \
	for m in $$remove_ollama $$remove_stt; do echo "  - $$m"; done; \
	if [ -s "$$lms_list" ]; then sed 's/^/  - LM Studio folder: /' "$$lms_list"; fi; \
	if [ -z "$(YES)" ]; then \
		printf "Remove them? This frees their disk space; make setup-models downloads them again. [y/N] "; \
		read answer; \
		case "$$answer" in y|Y|yes|YES) ;; *) echo "Cancelled, nothing was removed. (YES=1 skips this question.)"; exit $$status;; esac; \
	fi; \
	for m in $$remove_ollama; do ollama_cli rm "$$m" || status=1; done; \
	for m in $$remove_stt; do \
		if curl -fsS -X DELETE "http://localhost:$${STT_PORT:-8000}/v1/models/$$m" >/dev/null 2>&1; then \
			echo "Removed: $$m"; \
		else \
			echo "Could not remove $$m through the speech-to-text server. Delete its folder under $$DATA_DIR/hf-cache (named models--<org>--<name>)." >&2; status=1; \
		fi; \
	done; \
	while IFS= read -r d; do \
		if rm -rf -- "$$d"; then echo "Removed: $$d"; else status=1; fi; \
	done < "$$lms_list"; \
	exit $$status

disk-usage:
	$(require_docker)
	@$(LOAD_ENV); echo "Data folder: $$DATA_DIR"; du -sh "$$DATA_DIR"/* 2>/dev/null || echo "(empty)"

# -----------------------------------------------------------------------------
# Infra services: databases, image registry, AWS emulator, tools.
# They have compose profiles, so `make start` never starts them; `make start-infra` does.
# -----------------------------------------------------------------------------
DEV_SERVICES := postgres mysql mongo redis registry registry-ui localstack mailpit adminer
DEV_GROUP_db := postgres mysql mongo redis
DEV_GROUP_registry := registry registry-ui
DEV_GROUP_aws := localstack
DEV_GROUP_tools := mailpit adminer
# Data folders created under DATA_DIR before the containers start (mailpit and adminer keep none).
# Every container owns one folder: data/ (engine files), plus init/ and backups/ for the three databases.
DEV_DATA_SUBDIRS := postgres/data postgres/init postgres/backups mysql/data mysql/init mysql/backups \
	mongo/data mongo/init mongo/backups redis/data registry/data localstack/data
# What the dev targets act on: SERVICES=... wins, then GROUP=..., otherwise every dev service.
DEV_SELECTION = $(strip $(or $(SERVICES),$(DEV_GROUP_$(GROUP)),$(DEV_SERVICES)))
# service:ENV_VAR:default-port, one entry per published port (used by the port checks).
# A service with several ports (mailpit: SMTP and web UI) has several entries.
DEV_PORTS := postgres:POSTGRES_PORT:5432 mysql:MYSQL_PORT:3306 mongo:MONGO_PORT:27017 \
	redis:REDIS_PORT:6379 registry:REGISTRY_PORT:5050 registry-ui:REGISTRY_UI_PORT:5051 \
	localstack:LOCALSTACK_PORT:4566 \
	mailpit:MAILPIT_SMTP_PORT:1025 mailpit:MAILPIT_UI_PORT:8025 adminer:ADMINER_PORT:8088

# Starts the infra services (all, one GROUP, or SERVICES=...). Creates the data folders first and
# refuses to start if one of the ports is already taken, so you never get a half-started stack.
start-infra:
	$(require_docker)
	@if [ -n "$(GROUP)" ] && [ -z "$(DEV_GROUP_$(GROUP))" ]; then \
		echo "Error: unknown GROUP '$(GROUP)'. Use one of: db registry aws tools" >&2; exit 1; \
	fi
	@$(LOAD_ENV); \
	$(port_clash_check); \
	for d in $(DEV_DATA_SUBDIRS); do mkdir -p "$$DATA_DIR/$$d"; done; \
	echo "Data folder: $$DATA_DIR"; \
	port_busy() { if command -v lsof >/dev/null 2>&1; then lsof -nP -iTCP:"$$1" -sTCP:LISTEN >/dev/null 2>&1; else nc -z 127.0.0.1 "$$1" >/dev/null 2>&1; fi; }; \
	port_owner() { lsof -nP -iTCP:"$$1" -sTCP:LISTEN 2>/dev/null | awk 'NR==2 {print $$1 " (PID " $$2 ")"}'; }; \
	busy=""; \
	for entry in $(DEV_PORTS); do \
		svc="$${entry%%:*}"; rest="$${entry#*:}"; var="$${rest%%:*}"; def="$${rest#*:}"; \
		case " $(DEV_SELECTION) " in *" $$svc "*) ;; *) continue;; esac; \
		if $(call is_running,$$svc); then continue; fi; \
		eval "port=\$${$$var:-$$def}"; \
		if port_busy "$$port"; then \
			owner="$$(port_owner "$$port")"; \
			echo "Error: port $$port ($$svc) is already in use$${owner:+ by $$owner}. Stop it, or change $$var in $(ENV_FILE)." >&2; \
			busy=1; \
		fi; \
	done; \
	if [ -n "$$busy" ]; then exit 1; fi; \
	$(COMPOSE) up -d $(DEV_SELECTION)
	@echo "Next: make show-infra (URLs and connection strings), make check-infra"

# Stops and removes only the dev services (same GROUP / SERVICES options); the AI containers keep
# running and the data stays on disk.
stop-infra:
	$(require_docker)
	@$(LOAD_ENV); $(COMPOSE) stop $(DEV_SELECTION) && $(COMPOSE) rm -f $(DEV_SELECTION)

# Stops and deletes the infra containers AND the Docker images they use (all infra services, one
# GROUP, or SERVICES=...). Shows what it will delete and asks first; YES=1 skips the question.
# The data under DATA_DIR is NOT touched, and neither are the AI containers and images. Images are
# downloaded again on the next `make start-infra`. An image that another container still uses is
# kept, never forced.
clear-infra:
	$(require_docker)
	@if [ -n "$(GROUP)" ] && [ -z "$(DEV_GROUP_$(GROUP))" ]; then \
		echo "Error: unknown GROUP '$(GROUP)'. Use one of: db registry aws tools" >&2; exit 1; \
	fi
	@$(LOAD_ENV); \
	existing="$$($(COMPOSE) ps -a --services 2>/dev/null)"; \
	containers=""; images=""; \
	for s in $(DEV_SELECTION); do \
		if echo "$$existing" | grep -qx "$$s"; then containers="$$containers $$s"; fi; \
	done; \
	for i in $$($(COMPOSE) config --images $(DEV_SELECTION) | sort -u); do \
		if docker image inspect "$$i" >/dev/null 2>&1; then images="$$images $$i"; fi; \
	done; \
	if [ -z "$$containers$$images" ]; then \
		echo "Nothing to clear: no infra containers or images found for: $(DEV_SELECTION)"; \
		exit 0; \
	fi; \
	echo "These infra containers and images will be deleted (data under $$DATA_DIR stays):"; \
	for c in $$containers; do echo "  container  $$c"; done; \
	for i in $$images; do echo "  image      $$i"; done; \
	if [ -z "$(YES)" ]; then \
		printf "Delete them? Images are downloaded again on the next make start-infra. [y/N] "; \
		read answer; \
		case "$$answer" in y|Y|yes|YES) ;; *) echo "Cancelled, nothing was deleted. (YES=1 skips this question.)"; exit 0;; esac; \
	fi; \
	if [ -n "$$containers" ]; then $(COMPOSE) rm -s -f $$containers; fi; \
	for i in $$images; do \
		docker rmi "$$i" || echo "Kept $$i: another container still uses it."; \
	done; \
	echo "Done."

# Prints where each infra service is reachable, from the host and from a container on the network.
show-infra:
	@if [ ! -f "$(ENV_FILE)" ]; then echo "Error: $(ENV_FILE) not found. Run: make setup" >&2; exit 1; fi
	@$(LOAD_ENV); \
	echo ""; \
	echo "From the host (localhost) -- from a container on the zerocloud network use the container name and the default port:"; \
	echo ""; \
	echo "  Postgres    postgresql://$${POSTGRES_USER:-zerocloud}:$${POSTGRES_PASSWORD:-zerocloud}@localhost:$${POSTGRES_PORT:-5432}/$${POSTGRES_DB:-zerocloud}"; \
	echo "              in a container: zerocloud-postgres:5432"; \
	echo "  MySQL       mysql://$${MYSQL_USER:-zerocloud}:$${MYSQL_PASSWORD:-zerocloud}@localhost:$${MYSQL_PORT:-3306}/$${MYSQL_DATABASE:-zerocloud}   (root password: $${MYSQL_ROOT_PASSWORD:-zerocloud})"; \
	echo "              in a container: zerocloud-mysql:3306"; \
	echo "  MongoDB     mongodb://$${MONGO_USER:-zerocloud}:$${MONGO_PASSWORD:-zerocloud}@localhost:$${MONGO_PORT:-27017}/?authSource=admin"; \
	echo "              in a container: zerocloud-mongo:27017"; \
	echo "  Redis       redis://localhost:$${REDIS_PORT:-6379}   (no password)"; \
	echo "              in a container: zerocloud-redis:6379"; \
	echo "  Registry    localhost:$${REGISTRY_PORT:-5050}   e.g. docker tag app localhost:$${REGISTRY_PORT:-5050}/app && docker push localhost:$${REGISTRY_PORT:-5050}/app"; \
	echo "              in a container: zerocloud-registry:5000"; \
	echo "  Registry UI http://localhost:$${REGISTRY_UI_PORT:-5051}"; \
	echo "  LocalStack  http://localhost:$${LOCALSTACK_PORT:-4566}   e.g. aws --endpoint-url http://localhost:$${LOCALSTACK_PORT:-4566} s3 ls   (any access key / secret, region us-east-1)"; \
	echo "              in a container: http://zerocloud-localstack:4566"; \
	echo "  Mailpit     SMTP localhost:$${MAILPIT_SMTP_PORT:-1025} (no login)   inbox http://localhost:$${MAILPIT_UI_PORT:-8025}"; \
	echo "              in a container: zerocloud-mailpit:1025"; \
	echo "  Adminer     http://localhost:$${ADMINER_PORT:-8088}   (Postgres / MySQL web UI)"; \
	echo ""; \
	echo "Logins (the values in your .env; every default is 'zerocloud'):"; \
	echo ""; \
	printf "  %-12s %-14s %-14s %-14s %s\n" "SERVICE" "USER" "PASSWORD" "DATABASE" "NOTES"; \
	printf "  %-12s %-14s %-14s %-14s %s\n" "Postgres" "$${POSTGRES_USER:-zerocloud}" "$${POSTGRES_PASSWORD:-zerocloud}" "$${POSTGRES_DB:-zerocloud}" "host port $${POSTGRES_PORT:-5432}"; \
	printf "  %-12s %-14s %-14s %-14s %s\n" "MySQL" "$${MYSQL_USER:-zerocloud}" "$${MYSQL_PASSWORD:-zerocloud}" "$${MYSQL_DATABASE:-zerocloud}" "host port $${MYSQL_PORT:-3306}"; \
	printf "  %-12s %-14s %-14s %-14s %s\n" "MySQL root" "root" "$${MYSQL_ROOT_PASSWORD:-zerocloud}" "(all)" "admin account"; \
	printf "  %-12s %-14s %-14s %-14s %s\n" "MongoDB" "$${MONGO_USER:-zerocloud}" "$${MONGO_PASSWORD:-zerocloud}" "(any)" "authSource=admin, host port $${MONGO_PORT:-27017}"; \
	printf "  %-12s %-14s %-14s %-14s %s\n" "Redis" "-" "-" "0-15" "no login, host port $${REDIS_PORT:-6379}"; \
	printf "  %-12s %-14s %-14s %-14s %s\n" "LocalStack" "any" "any" "-" "any non-empty access key / secret, region us-east-1"; \
	printf "  %-12s %-14s %-14s %-14s %s\n" "Registry" "-" "-" "-" "no login (UI: http://localhost:$${REGISTRY_UI_PORT:-5051})"; \
	printf "  %-12s %-14s %-14s %-14s %s\n" "Mailpit" "-" "-" "-" "no login (SMTP $${MAILPIT_SMTP_PORT:-1025}, inbox $${MAILPIT_UI_PORT:-8025})"; \
	echo ""; \
	echo "Adminer login form: System = PostgreSQL or MySQL, Server = zerocloud-postgres or zerocloud-mysql"; \
	echo "(container names, because Adminer runs inside the Docker network), then the user, password and database above."; \
	echo ""

# Tests that each infra service answers on its published ports and prints one table row per port
# (a service with several ports, like mailpit: SMTP and web UI, gets one row each): STATE, service,
# host port, endpoint, how long the container has been up (with its health, if it has one) and
# what the service is for. Web services get a real HTTP request, the others a TCP connect.
# Same GROUP / SERVICES options as start-infra. A service that is not running is reported, not an
# error; exit 1 only when a running service does not answer.
check-infra:
	$(require_docker)
	@if [ -n "$(GROUP)" ] && [ -z "$(DEV_GROUP_$(GROUP))" ]; then \
		echo "Error: unknown GROUP '$(GROUP)'. Use one of: db registry aws tools" >&2; exit 1; \
	fi
	@$(LOAD_ENV); status=0; n_ok=0; n_bad=0; n_down=0; \
	ps_info="$$($(COMPOSE) ps --status running --format '{{.Service}}|{{.Status}}' 2>/dev/null)"; \
	svc_info() { \
		case "$$1:$$2" in \
		postgres:*) kind=tcp; path=""; endpoint="postgresql://localhost:$$port"; purpose="SQL database (Postgres)";; \
		mysql:*) kind=tcp; path=""; endpoint="mysql://localhost:$$port"; purpose="SQL database (MySQL)";; \
		mongo:*) kind=tcp; path=""; endpoint="mongodb://localhost:$$port"; purpose="document database (MongoDB)";; \
		redis:*) kind=tcp; path=""; endpoint="redis://localhost:$$port"; purpose="cache / key-value store";; \
		registry:*) kind=http; path="/v2/"; endpoint="localhost:$$port"; purpose="Docker image registry (docker push / pull)";; \
		registry-ui:*) kind=http; path="/"; endpoint="http://localhost:$$port"; purpose="web UI for the image registry";; \
		localstack:*) kind=http; path="/_localstack/health"; endpoint="http://localhost:$$port"; purpose="AWS emulator (S3, SQS, ...)";; \
		mailpit:MAILPIT_SMTP_PORT) kind=tcp; path=""; endpoint="smtp://localhost:$$port"; purpose="catches outgoing mail (SMTP, no login)";; \
		mailpit:*) kind=http; path="/"; endpoint="http://localhost:$$port"; purpose="Mailpit inbox (web UI)";; \
		adminer:*) kind=http; path="/"; endpoint="http://localhost:$$port"; purpose="Postgres / MySQL web UI";; \
		*) kind=tcp; path=""; endpoint="localhost:$$port"; purpose="-";; \
		esac; \
	}; \
	print_row() { printf "  %-14s %-12s %-6s %-36s %-24s %s\n" "$$1" "$$2" "$$3" "$$4" "$$5" "$$6"; }; \
	echo ""; \
	echo "Infra services: $(DEV_SELECTION)"; \
	print_row "STATE" "SERVICE" "PORT" "ENDPOINT" "UP FOR" "USED FOR"; \
	for entry in $(DEV_PORTS); do \
		svc="$${entry%%:*}"; rest="$${entry#*:}"; var="$${rest%%:*}"; def="$${rest#*:}"; \
		case " $(DEV_SELECTION) " in *" $$svc "*) ;; *) continue;; esac; \
		eval "port=\$${$$var:-$$def}"; \
		svc_info "$$svc" "$$var"; \
		if $(call is_running,$$svc); then \
			up="$$(printf '%s\n' "$$ps_info" | awk -F'|' -v s="$$svc" '$$1 == s {print $$2; exit}')"; \
			up="$${up#Up }"; \
			if [ "$$kind" = "http" ]; then \
				curl -fsS -m 5 -o /dev/null "http://localhost:$$port$$path" >/dev/null 2>&1 && answered=1 || answered=""; \
			else \
				nc -z 127.0.0.1 "$$port" >/dev/null 2>&1 && answered=1 || answered=""; \
			fi; \
			if [ -n "$$answered" ]; then \
				print_row "ok" "$$svc" "$$port" "$$endpoint" "$${up:--}" "$$purpose"; n_ok=$$((n_ok + 1)); \
			else \
				print_row "NOT ANSWERING" "$$svc" "$$port" "$$endpoint" "$${up:--}" "$$purpose"; n_bad=$$((n_bad + 1)); status=1; \
			fi; \
		else \
			print_row "not running" "$$svc" "$$port" "$$endpoint" "-" "$$purpose"; n_down=$$((n_down + 1)); \
		fi; \
	done; \
	echo ""; \
	echo "$$n_ok answering, $$n_bad not answering, $$n_down not running."; \
	if [ "$$n_bad" -gt 0 ]; then echo "For a service that is not answering, see its logs: make logs SERVICES=<service>"; fi; \
	if [ "$$n_down" -gt 0 ]; then echo "To start the ones that are not running: make start-infra (GROUP=db|registry|aws|tools or SERVICES=\"...\")"; fi; \
	if [ "$$n_ok$$n_bad" = "00" ]; then :; else echo "Connection strings and logins: make show-infra"; fi; \
	echo ""; \
	exit $$status

# -----------------------------------------------------------------------------
# Per-database helpers for postgres, mysql and mongo.
#
# A database server keeps ALL its databases in one data folder in the engine's own format, so a
# folder per database inside data/ is not possible. What you get instead is one folder per container
# with a sub-folder per database for its backups:
#   DATA_DIR/<engine>/data/                       engine files (never edit by hand)
#   DATA_DIR/<engine>/init/                       scripts run once on the first start
#   DATA_DIR/<engine>/backups/<database>/         dumps from `make db-backup`
# -----------------------------------------------------------------------------
# Shell functions: db_list, db_create, db_backup, db_restore. Arguments are an engine and a database
# name. The commands run inside the container, which already has the credentials in its environment.
define db_funcs
db_list() { \
	case "$$1" in \
	postgres) $(COMPOSE) exec -T postgres sh -c 'psql -U "$$POSTGRES_USER" -d postgres -Atc "SELECT datname FROM pg_database WHERE NOT datistemplate"' | grep -vx postgres;; \
	mysql) $(COMPOSE) exec -T mysql sh -c 'MYSQL_PWD="$$MYSQL_ROOT_PASSWORD" mysql -uroot -N -e "SHOW DATABASES"' | grep -vxE 'information_schema|performance_schema|mysql|sys';; \
	mongo) $(COMPOSE) exec -T mongo sh -c 'mongosh --quiet -u "$$MONGO_INITDB_ROOT_USERNAME" -p "$$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --eval "db.adminCommand({listDatabases:1}).databases.forEach(d => print(d.name))"' | grep -vxE 'admin|config|local';; \
	esac; true; \
}; \
db_sizes() { \
	case "$$1" in \
	postgres) $(COMPOSE) exec -T postgres sh -c 'psql -U "$$POSTGRES_USER" -d postgres -Atc "SELECT datname, pg_database_size(datname) FROM pg_database WHERE NOT datistemplate"';; \
	mysql) $(COMPOSE) exec -T mysql sh -c 'MYSQL_PWD="$$MYSQL_ROOT_PASSWORD" mysql -uroot -N -e "SELECT table_schema, COALESCE(SUM(data_length + index_length), 0) FROM information_schema.tables GROUP BY table_schema"' | tr '\t' '|';; \
	mongo) $(COMPOSE) exec -T mongo sh -c 'mongosh --quiet -u "$$MONGO_INITDB_ROOT_USERNAME" -p "$$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --eval "db.adminCommand({listDatabases:1}).databases.forEach(d => print(d.name + \"|\" + d.sizeOnDisk))"';; \
	esac; true; \
}; \
db_create() { \
	case "$$1" in \
	postgres) $(COMPOSE) exec -T postgres sh -c 'psql -U "$$POSTGRES_USER" -d postgres -v ON_ERROR_STOP=1 -c "CREATE DATABASE $$1"' _ "$$2";; \
	mysql) $(COMPOSE) exec -T mysql sh -c 'MYSQL_PWD="$$MYSQL_ROOT_PASSWORD" mysql -uroot -e "CREATE DATABASE $$1; GRANT ALL ON $$1.* TO \"$$MYSQL_USER\"@\"%\";"' _ "$$2";; \
	mongo) $(COMPOSE) exec -T mongo sh -c 'mongosh --quiet -u "$$MONGO_INITDB_ROOT_USERNAME" -p "$$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --eval "db.getSiblingDB(\"$$1\").createCollection(\"_zerocloud\")"' _ "$$2" >/dev/null;; \
	esac || return 1; \
	mkdir -p "$$DATA_DIR/$$1/backups/$$2"; \
}; \
db_backup() { \
	fn_dir="$$DATA_DIR/$$1/backups/$$2"; mkdir -p "$$fn_dir"; \
	fn_file="$$fn_dir/$$2-$$(date +%Y%m%d-%H%M%S)"; \
	case "$$1" in \
	postgres) fn_file="$$fn_file.sql.gz"; \
		$(COMPOSE) exec -T postgres sh -c 'pg_dump -U "$$POSTGRES_USER" "$$1"' _ "$$2" > "$$fn_file.tmp" && gzip -c "$$fn_file.tmp" > "$$fn_file";; \
	mysql) fn_file="$$fn_file.sql.gz"; \
		$(COMPOSE) exec -T mysql sh -c 'MYSQL_PWD="$$MYSQL_ROOT_PASSWORD" mysqldump -uroot --single-transaction --routines "$$1"' _ "$$2" > "$$fn_file.tmp" && gzip -c "$$fn_file.tmp" > "$$fn_file";; \
	mongo) fn_file="$$fn_file.archive.gz"; \
		$(COMPOSE) exec -T mongo sh -c 'mongodump --quiet -u "$$MONGO_INITDB_ROOT_USERNAME" -p "$$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --db "$$1" --archive --gzip' _ "$$2" > "$$fn_file";; \
	esac; \
	fn_rc=$$?; rm -f "$$fn_file.tmp"; \
	if [ $$fn_rc -ne 0 ]; then rm -f "$$fn_file"; echo "Backup of $$1/$$2 failed." >&2; return 1; fi; \
	echo "Backed up $$1/$$2 -> $$fn_file"; \
}; \
db_restore() { \
	fn_file="$$3"; \
	if [ -z "$$fn_file" ]; then fn_file="$$(ls -1t "$$DATA_DIR/$$1/backups/$$2"/* 2>/dev/null | head -1)"; fi; \
	if [ -z "$$fn_file" ] || [ ! -f "$$fn_file" ]; then echo "Error: no backup file found for $$1/$$2 (looked in $$DATA_DIR/$$1/backups/$$2)." >&2; return 1; fi; \
	if ! db_list "$$1" | grep -qx "$$2"; then echo "Creating the missing database $$2 first."; db_create "$$1" "$$2" || return 1; fi; \
	echo "Restoring $$1/$$2 from $$fn_file"; \
	case "$$1" in \
	postgres) gunzip -c "$$fn_file" | $(COMPOSE) exec -T postgres sh -c 'psql -U "$$POSTGRES_USER" -d "$$1" -v ON_ERROR_STOP=1 -q' _ "$$2";; \
	mysql) gunzip -c "$$fn_file" | $(COMPOSE) exec -T mysql sh -c 'MYSQL_PWD="$$MYSQL_ROOT_PASSWORD" mysql -uroot "$$1"' _ "$$2";; \
	mongo) $(COMPOSE) exec -T mongo sh -c 'mongorestore --quiet -u "$$MONGO_INITDB_ROOT_USERNAME" -p "$$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --archive --gzip --nsInclude "$$1.*"' _ "$$2" < "$$fn_file";; \
	esac; \
}
endef

# Checks ENGINE and DB (both optional here; each target requires what it needs) and puts them in the
# shell variables $$engine and $$db. DB is limited to letters, digits and _ so it is safe in SQL.
define db_args
engine="$(ENGINE)"; db="$(DB)"; \
case "$$engine" in ""|postgres|mysql|mongo) ;; *) echo "Error: ENGINE must be postgres, mysql or mongo." >&2; exit 1;; esac; \
case "$$db" in *[!A-Za-z0-9_]*) echo "Error: DB may contain only letters, digits and _." >&2; exit 1;; esac
endef

# Creates a database (and its backups/<database>/ folder). MySQL also grants it to MYSQL_USER.
# MongoDB creates databases on first write, so a small "_zerocloud" collection is created in it.
db-create:
	$(require_docker)
	@$(LOAD_ENV); $(db_funcs); $(db_args); \
	if [ -z "$$engine" ] || [ -z "$$db" ]; then echo "Usage: make db-create ENGINE=postgres|mysql|mongo DB=name" >&2; exit 1; fi; \
	$(call is_running,$$engine) || { echo "Error: $$engine is not running. Run: make start-infra GROUP=db" >&2; exit 1; }; \
	db_create "$$engine" "$$db" && echo "Created $$engine database $$db (backups go to $$DATA_DIR/$$engine/backups/$$db)"

# Lists the databases you created (system databases are hidden) in every running engine, or in
# ENGINE=... (DB=name shows only that one), as a table: the engine, the database, its size, how many
# backups it has, when the newest one was made and a connection URL (no password: see make show-infra).
# An engine that is not running is reported, not an error.
db-list:
	$(require_docker)
	@$(LOAD_ENV); $(db_funcs); $(db_args); \
	print_row() { printf "  %-9s %-24s %-10s %-8s %-20s %s\n" "$$1" "$$2" "$$3" "$$4" "$$5" "$$6"; }; \
	human_size() { awk -v b="$$1" 'BEGIN { if (b >= 1e9) printf "%.1f GB", b/1e9; else if (b >= 1e6) printf "%.1f MB", b/1e6; else if (b >= 1e3) printf "%.0f KB", b/1e3; else printf "%d B", b }'; }; \
	db_url() { \
		case "$$1" in \
		postgres) echo "postgresql://$${POSTGRES_USER:-zerocloud}@localhost:$${POSTGRES_PORT:-5432}/$$2";; \
		mysql) echo "mysql://$${MYSQL_USER:-zerocloud}@localhost:$${MYSQL_PORT:-3306}/$$2";; \
		mongo) echo "mongodb://localhost:$${MONGO_PORT:-27017}/$$2?authSource=admin";; \
		esac; \
	}; \
	echo ""; \
	print_row "ENGINE" "DATABASE" "SIZE" "BACKUPS" "LATEST BACKUP" "CONNECT"; \
	total=0; \
	for e in $${engine:-postgres mysql mongo}; do \
		if ! $(call is_running,$$e); then \
			print_row "$$e" "(not running)" "-" "-" "-" "-"; continue; \
		fi; \
		names="$$(db_list "$$e")"; \
		if [ -n "$$db" ]; then names="$$(printf '%s\n' "$$names" | grep -x "$$db")"; fi; \
		if [ -z "$$names" ]; then \
			print_row "$$e" "(none yet)" "-" "-" "-" "make db-create ENGINE=$$e DB=name"; continue; \
		fi; \
		sizes="$$(db_sizes "$$e")"; \
		for d in $$names; do \
			bytes="$$(printf '%s\n' "$$sizes" | awk -F'|' -v n="$$d" '$$1 == n {print $$2; exit}')"; \
			dir="$$DATA_DIR/$$e/backups/$$d"; \
			count="$$(ls -1 "$$dir" 2>/dev/null | wc -l | tr -d ' ')"; \
			latest="$$(ls -1t "$$dir" 2>/dev/null | head -1 | sed -E 's/.*-([0-9]{4})([0-9]{2})([0-9]{2})-([0-9]{2})([0-9]{2})([0-9]{2})\..*/\1-\2-\3 \4:\5:\6/')"; \
			print_row "$$e" "$$d" "$$(human_size "$${bytes:-0}")" "$$count" "$${latest:--}" "$$(db_url "$$e" "$$d")"; \
			total=$$((total + 1)); \
		done; \
	done; \
	echo ""; \
	if [ -n "$$db" ] && [ "$$total" -eq 0 ]; then echo "No database named $$db found."; fi; \
	echo "Backups are kept in $$DATA_DIR/<engine>/backups/<database>/. Back up: make db-backup. Restore: make db-restore ENGINE=... DB=name."; \
	echo "Passwords and logins: make show-infra."; \
	echo ""

# Backs up one database (ENGINE + DB), every database of one engine (ENGINE), or every database of
# every running engine (neither). Files: DATA_DIR/<engine>/backups/<database>/<database>-<time>.sql.gz
# (.archive.gz for MongoDB).
db-backup:
	$(require_docker)
	@$(LOAD_ENV); $(db_funcs); $(db_args); status=0; \
	if [ -n "$$db" ] && [ -z "$$engine" ]; then echo "Error: DB needs ENGINE too, for example: make db-backup ENGINE=postgres DB=$$db" >&2; exit 1; fi; \
	for e in $${engine:-postgres mysql mongo}; do \
		if ! $(call is_running,$$e); then \
			if [ -n "$$engine" ]; then echo "Error: $$e is not running." >&2; status=1; else echo "$$e: not running, skipped"; fi; \
			continue; \
		fi; \
		dbs="$$db"; if [ -z "$$dbs" ]; then dbs="$$(db_list "$$e")"; fi; \
		for d in $$dbs; do db_backup "$$e" "$$d" || status=1; done; \
	done; \
	exit $$status

# Restores a backup into DB (created first if missing). FILE=path picks a file; the default is the
# newest one in backups/<database>/. Restore into an empty database: the dump is replayed as is.
db-restore:
	$(require_docker)
	@$(LOAD_ENV); $(db_funcs); $(db_args); \
	if [ -z "$$engine" ] || [ -z "$$db" ]; then echo "Usage: make db-restore ENGINE=postgres|mysql|mongo DB=name [FILE=path]" >&2; exit 1; fi; \
	$(call is_running,$$engine) || { echo "Error: $$engine is not running. Run: make start-infra GROUP=db" >&2; exit 1; }; \
	db_restore "$$engine" "$$db" "$(FILE)" && echo "Done."

# Checks that both OpenAI-compatible endpoints answer on the published ports.
check:
	$(require_docker)
	@$(LOAD_ENV); \
	for entry in "Ollama|$${OLLAMA_PORT:-11434}" "Speech-to-text|$${STT_PORT:-8000}"; do \
		name="$${entry%%|*}"; port="$${entry##*|}"; \
		if curl -fsS "http://localhost:$$port/v1/models" >/dev/null 2>&1; then \
			echo "$$name: ok (http://localhost:$$port/v1)"; \
		else \
			echo "$$name: not reachable on port $$port"; \
		fi; \
	done; \
	lms_port="$${LMSTUDIO_PORT:-1234}"; \
	if curl -fsS -m 5 "http://localhost:$$lms_port/v1/models" >/dev/null 2>&1; then \
		echo "LM Studio (optional): ok (http://localhost:$$lms_port/v1)"; \
	else \
		echo "LM Studio (optional): not running on port $$lms_port (make lms-start)"; \
	fi

# -----------------------------------------------------------------------------
# LM Studio (optional). LM Studio is a desktop app, so it runs on the host, not in Docker, and it
# keeps its models in its own folder (~/.lmstudio/models), not in DATA_DIR. These targets drive it
# through its `lms` command line tool: start/stop its OpenAI-compatible server (default port 1234)
# and download the models listed in LMSTUDIO_MODELS. Clients then use http://localhost:1234/v1
# (from a container: http://host.docker.internal:1234/v1).
# -----------------------------------------------------------------------------
# Sets $$lms_bin to the lms command: the one on PATH, else the one LM Studio installs in ~/.lmstudio/bin.
# It stays empty when neither exists.
define lms_pick
lms_bin=""; \
if command -v lms >/dev/null 2>&1; then lms_bin="$$(command -v lms)"; \
elif [ -x "$$HOME/.lmstudio/bin/lms" ]; then lms_bin="$$HOME/.lmstudio/bin/lms"; fi
endef

LMS_MISSING = the LM Studio command line tool (lms) was not found. If LM Studio is not installed: download it from https://lmstudio.ai (or: brew install --cask lm-studio), then open it once. If it is installed: open it once so it creates ~/.lmstudio/bin, then run: ~/.lmstudio/bin/lms bootstrap

# Starts the LM Studio server, unless something already answers on LMSTUDIO_PORT.
lms-start:
	@if [ -f "$(ENV_FILE)" ]; then set -a; . "$(ENV_FILE)"; set +a; fi; \
	$(port_clash_check); \
	port="$${LMSTUDIO_PORT:-1234}"; \
	if curl -fsS -m 5 "http://localhost:$$port/api/version" >/dev/null 2>&1; then \
		echo "Error: port $$port is used by an Ollama, so LM Studio cannot listen there. Set LMSTUDIO_PORT to another port in $(ENV_FILE)." >&2; exit 1; \
	fi; \
	if curl -fsS -m 5 "http://localhost:$$port/v1/models" >/dev/null 2>&1; then \
		echo "A server already answers on port $$port: http://localhost:$$port/v1"; exit 0; \
	fi; \
	$(lms_pick); \
	if [ -z "$$lms_bin" ]; then echo "Error: $(LMS_MISSING)" >&2; exit 1; fi; \
	"$$lms_bin" server start --port "$$port" || exit 1; \
	echo "LM Studio server: http://localhost:$$port/v1"; \
	echo "Models are loaded on first use. Download some with: make setup-models"

lms-stop:
	@$(lms_pick); \
	if [ -z "$$lms_bin" ]; then echo "Error: $(LMS_MISSING)" >&2; exit 1; fi; \
	"$$lms_bin" server stop

# Downloads every model named in $$LMSTUDIO_MODELS with `lms get` (a catalog name or a Hugging Face URL).
# Installed models are skipped (matched by name against `lms ls`) unless FORCE=1. Used by setup-models;
# needs $$lms_bin (see lms_pick) and the $$status variable.
define pull_lms
lms_installed="$$("$$lms_bin" ls 2>/dev/null)"; \
for model in $$LMSTUDIO_MODELS; do \
	base="$${model##*/}"; base="$${base%%@*}"; \
	if [ -z "$(FORCE)" ] && echo "$$lms_installed" | grep -qiF -- "$$base"; then \
		echo "Already installed, skipping: $$model (FORCE=1 to download again)"; \
	else \
		echo "Downloading (LM Studio): $$model"; \
		"$$lms_bin" get "$$model" -y || { echo "Failed to download: $$model" >&2; status=1; }; \
	fi; \
done
endef



