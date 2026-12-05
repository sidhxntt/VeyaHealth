# Veya Health server — local development in Docker.
# Run these from the repo root (`make up`, `make test`, ...); `make help` there lists them with the app's.
# Names must not clash with client/Makefile's: the root sends each name to one of the two.

COMPOSE := docker compose
RUN := $(COMPOSE) run --rm --no-deps api

.DEFAULT_GOAL := help
.PHONY: help env up observe down stop logs ps deps migrate revision migration test lint fmt shell sh psql redis tools reset wipe keys keys-check seed seed-fitness seed-export image

help: ## List the targets
	@grep -E '^[a-z-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

env: ## Create .env from .env.example (keeps an existing one)
	@test -f .env && echo "server/.env already exists" || (cp .env.example .env && echo "Created server/.env")

up: env ## Build and start db, redis, api and worker, and seed the demo account
	$(COMPOSE) up --build -d --wait
	$(COMPOSE) exec api python -m app.seed
	@echo "API: http://localhost:8000  docs: http://localhost:8000/docs"

observe: env ## Start everything plus Grafana, Prometheus, Loki and Alloy (the Veya Health dashboard on :3001)
	LOG_JSON=true $(COMPOSE) --profile observability up --build -d --wait
	$(COMPOSE) exec api python -m app.seed
	@printf "\nGrafana     http://localhost:3001  (the Veya Health dashboard)\nPrometheus  http://localhost:9090\nAlloy       http://localhost:12345\n"
	@open http://localhost:3001 2>/dev/null || true

down: ## Stop everything (data is kept)
	$(COMPOSE) --profile observability down

stop: down ## Same as down

logs: ## Follow api and worker logs
	$(COMPOSE) logs -f api worker

ps: ## Show service status
	$(COMPOSE) ps

deps: ## Rebuild the image after pyproject.toml or uv.lock changes, and restart api and worker
	$(COMPOSE) build api
	$(COMPOSE) up -d --wait api worker

migrate: ## Apply migrations
	$(COMPOSE) run --rm migrate

revision: ## New migration from model changes: make revision m="add thing"
	@test -n "$(m)" || (echo 'Usage: make revision m="what changed"' && exit 1)
	$(COMPOSE) run --rm api alembic revision --autogenerate -m "$(m)"

migration: ## Same as revision: make migration name=add_thing
	@$(MAKE) --no-print-directory revision m="$(or $(m),$(name))"

test: ## Run the tests against the compose db and redis
	$(COMPOSE) up -d db redis storage
	$(COMPOSE) run --rm api pytest -q $(args)

lint: ## Ruff lint and format check
	$(RUN) sh -c "ruff check . && ruff format --check ."

fmt: ## Ruff fix and format
	$(RUN) sh -c "ruff check --fix . && ruff format ."

shell: ## Python shell inside the api container
	$(COMPOSE) run --rm api python

sh: ## Shell in the running api container
	$(COMPOSE) exec api sh

psql: ## psql into the dev database
	$(COMPOSE) exec db psql -U veyahealth veyahealth

redis: ## redis-cli
	$(COMPOSE) exec redis redis-cli

tools: ## Start Adminer on http://localhost:8080 (server db, user and password veyahealth)
	$(COMPOSE) --profile tools up -d adminer

seed: ## Put the demo account back exactly as app/seed/demo.json has it (undoes changes made in the app)
	$(COMPOSE) exec api python -m app.seed --reset

seed-fitness: ## Fill the demo account's My Fitness (food, weigh-ins, workouts, goals, challenges), keeping everything else
	$(COMPOSE) exec api python -m app.seed fitness

seed-export: ## Save the demo account as it is now into app/seed/demo.json
	$(COMPOSE) exec api python -m app.seed export

wipe: ## Empty the demo account but keep the user (make seed brings it back)
	$(COMPOSE) exec api python -m app.seed wipe

reset: ## Delete all local data (database, redis, stored documents) and start fresh
	$(COMPOSE) down -v
	$(MAKE) --no-print-directory up

keys: ## Print a new JWT secret and encryption key for .env
	@$(RUN) python -c "import secrets; from cryptography.fernet import Fernet; print('JWT_SECRET=' + secrets.token_urlsafe(48)); print('ENCRYPTION_KEYS=' + Fernet.generate_key().decode())"

keys-check: ## Check ENCRYPTION_KEYS can read what's stored (never prints a key); ROTATE=1 re-encrypts with the first key
	$(COMPOSE) run --rm api python -m app.keycheck $(if $(ROTATE),--rotate)

image: ## Build the production image (no dev dependencies)
	docker build -t veyahealth-server .
