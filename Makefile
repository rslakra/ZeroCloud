.PHONY: help setup start stop status logs setup-models list-models remove-models \
	disk-usage check show-config

# =============================================================================
# ZeroCloud — shared local AI containers (Ollama + speech-to-text) that any
# project can reuse. Models are downloaded once and kept on disk under DATA_DIR.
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
	@echo "  make setup-models    Download all models listed in .env, coding ones included (skips installed; FORCE=1 to re-pull)"
	@echo "  make check           Test that the endpoints answer"
	@echo "  make status          Show container status"
	@echo "  make logs            Follow container logs (optional: SERVICES=ollama)"
	@echo "  make stop            Stop the containers (models on disk are kept)"
	@echo ""
	@echo "  make list-models     List installed models"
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

# Starts the containers (all of them, or only SERVICES=...). Creates the data folders first.
# Checks the ports before starting. If an Ollama (for example the native macOS app, which can use
# the GPU) already answers on OLLAMA_PORT, it is used and only speech2text is started.
start:
	$(require_docker)
	@$(LOAD_ENV); \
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

# Stops and removes the containers; the models stay on disk in DATA_DIR.
stop:
	$(require_docker)
	@$(LOAD_ENV); $(COMPOSE) down

status:
	$(require_docker)
	@$(LOAD_ENV); $(COMPOSE) ps

logs:
	$(require_docker)
	@$(LOAD_ENV); $(COMPOSE) logs -f --tail=100 $(SERVICES)

# Succeeds when the compose service $(1) (ollama or speech2text) is running.
is_running = $(COMPOSE) ps --status running --services 2>/dev/null | grep -qx "$(1)"

# Shell snippet that decides where Ollama runs and defines `ollama_cli` (how to call the ollama
# command) plus `ollama_where` (a label for messages): the zerocloud-ollama container when it is
# running, otherwise a native Ollama (for example the macOS app) answering on OLLAMA_PORT.
# `ollama_where` stays empty when neither is available.
define ollama_pick
ollama_where=""; \
if $(call is_running,ollama); then \
	ollama_where="the ollama container"; \
	ollama_cli() { $(COMPOSE) exec -T ollama ollama "$$@"; }; \
elif command -v ollama >/dev/null 2>&1 && curl -fsS "http://localhost:$${OLLAMA_PORT:-11434}/api/version" >/dev/null 2>&1; then \
	ollama_where="the native Ollama on port $${OLLAMA_PORT:-11434}"; \
	ollama_cli() { OLLAMA_HOST="127.0.0.1:$${OLLAMA_PORT:-11434}" ollama "$$@"; }; \
fi
endef

# Message printed when no Ollama can be reached.
OLLAMA_MISSING = no Ollama is reachable on port $${OLLAMA_PORT:-11434}. Run: make start (container), or start the native Ollama app.

# Pulls every Ollama model named in $(1), a shell word list such as "$$LLM_MODELS".
# Models that are already installed are skipped unless FORCE=1. Needs `ollama_cli` (see ollama_pick).
define pull_ollama
for model in $(1); do \
	if [ -z "$(FORCE)" ] && ollama_cli show "$$model" >/dev/null 2>&1; then \
		echo "Already installed, skipping: $$model (FORCE=1 to pull again)"; \
	else \
		echo "Pulling: $$model"; \
		ollama_cli pull "$$model" || exit 1; \
	fi; \
done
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
	exit $$status

# Shows what is installed. Informational: a container that is not running is reported, not an error.
list-models:
	$(require_docker)
	@$(LOAD_ENV); \
	$(ollama_pick); \
	echo "Ollama models:"; \
	if [ -n "$$ollama_where" ]; then \
		echo "  (from $$ollama_where)"; \
		ollama_cli list; \
	else \
		echo "  ($(OLLAMA_MISSING))"; \
	fi; \
	echo ""; \
	echo "Speech-to-text models:"; \
	if $(call is_running,speech2text); then \
		curl -fsS "http://localhost:$${STT_PORT:-8000}/v1/models" || echo "  (could not read the model list)"; \
		echo ""; \
	else \
		echo "  (the speech2text container is not running — run: make start)"; \
	fi

# The reverse of setup-models: removes the models listed in .env (LLM_MODELS, EMBEDDING_MODELS,
# CODE_MODELS, CODE_COMPLETION_MODELS, STT_MODELS) that are installed, and nothing else, so
# models you added yourself are never touched. MODELS="a b" limits it to those names, which must
# be in the .env lists. It shows what it will remove and asks first; YES=1 skips the question.
remove-models:
	$(require_docker)
	@$(LOAD_ENV); status=0; \
	ollama_set="$$LLM_MODELS $$EMBEDDING_MODELS $$CODE_MODELS $$CODE_COMPLETION_MODELS"; \
	stt_set="$$STT_MODELS"; \
	requested="$(strip $(MODELS) $(MODEL))"; \
	in_list() { case " $$2 " in *" $$1 "*) return 0;; esac; return 1; }; \
	$(ollama_pick); \
	stt_up=""; if $(call is_running,speech2text); then stt_up=1; fi; \
	want_ollama=""; want_stt=""; \
	if [ -z "$$requested" ]; then \
		want_ollama="$$ollama_set"; want_stt="$$stt_set"; \
	else \
		for m in $$requested; do \
			if in_list "$$m" "$$ollama_set"; then want_ollama="$$want_ollama $$m"; \
			elif in_list "$$m" "$$stt_set"; then want_stt="$$want_stt $$m"; \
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
	if [ -z "$$remove_ollama$$remove_stt" ]; then \
		echo "Nothing to remove: none of the models listed in $(ENV_FILE) are installed."; \
		exit $$status; \
	fi; \
	echo "These models are listed in your .env and installed, so they will be removed:"; \
	for m in $$remove_ollama $$remove_stt; do echo "  - $$m"; done; \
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
	exit $$status

disk-usage:
	$(require_docker)
	@$(LOAD_ENV); echo "Data folder: $$DATA_DIR"; du -sh "$$DATA_DIR"/* 2>/dev/null || echo "(empty)"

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
	done
