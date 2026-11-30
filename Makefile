.DEFAULT_GOAL := help
SHELL         := /usr/bin/env bash
COMPOSE       := docker compose --env-file .env
COMPOSE_FILE  := docker-compose.yml

# Detect xdg-open / open for browser targets
OPEN_CMD := $(shell command -v xdg-open 2>/dev/null || command -v open 2>/dev/null || echo echo)

.PHONY: help setup up down status clean logs grafana prometheus loki tempo validate check pull

##@ General

help: ## Show this help message
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage:\n  make \033[36m<target>\033[0m\n"} \
	/^[a-zA-Z_0-9-]+:.*?##/ { printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2 } \
	/^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } ' $(MAKEFILE_LIST)

##@ Setup & Lifecycle

setup: ## First-time setup: copy .env, pull images, validate config
	@if [ ! -f .env ]; then \
	  echo "  Copying .env.example → .env ..."; \
	  cp .env.example .env; \
	  echo "  Edit .env if you need custom ports, then run: make up"; \
	else \
	  echo "  .env already exists — skipping copy"; \
	fi
	@if ! grep -Eq '^GRAFANA_ADMIN_PASSWORD=.+' .env; then \
	  pw=$$(openssl rand -hex 16); \
	  if grep -q '^GRAFANA_ADMIN_PASSWORD=' .env; then \
	    sed -i.bak "s|^GRAFANA_ADMIN_PASSWORD=.*|GRAFANA_ADMIN_PASSWORD=$$pw|" .env && rm -f .env.bak; \
	  else \
	    echo "GRAFANA_ADMIN_PASSWORD=$$pw" >> .env; \
	  fi; \
	  echo "  Generated a random Grafana admin password in .env ('make status' shows it)."; \
	fi
	@echo ""
	@echo "  Pulling images (this may take a few minutes on first run)..."
	@$(COMPOSE) pull --quiet
	@echo ""
	@$(MAKE) --no-print-directory validate
	@echo ""
	@echo "  Setup complete. Run: make up"

up: ## Start all services in the background
	@echo "  Starting observability stack..."
	@$(COMPOSE) up -d
	@echo ""
	@echo "  Stack is up. Run 'make status' to check health."

down: ## Stop all services (volumes are preserved)
	@$(COMPOSE) down

status: ## Show health + access URLs for all services
	@echo ""
	@echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
	@echo "   Observability Stack — Service Status"
	@echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
	@$(COMPOSE) ps --format "table {{.Name}}\t{{.Status}}\t{{.Ports}}" 2>/dev/null || \
	  $(COMPOSE) ps
	@echo ""
	@echo "  Access URLs:"
	@echo "    Grafana       http://localhost:$$(grep GRAFANA_PORT .env | cut -d= -f2)  (admin / $$(grep GRAFANA_ADMIN_PASSWORD .env | cut -d= -f2))"
	@echo "    Prometheus    http://localhost:$$(grep PROMETHEUS_PORT .env | cut -d= -f2)"
	@echo "    Loki          http://localhost:$$(grep LOKI_PORT .env | cut -d= -f2)"
	@echo "    Tempo         http://localhost:$$(grep TEMPO_PORT .env | cut -d= -f2)"
	@echo "    OTLP gRPC     localhost:$$(grep ^OTEL_GRPC_PORT .env | cut -d= -f2)"
	@echo "    OTLP HTTP     http://localhost:$$(grep ^OTEL_HTTP_PORT .env | cut -d= -f2)"
	@echo "    Promtail      http://localhost:$$(grep PROMTAIL_PORT .env | cut -d= -f2)"
	@echo ""

clean: ## Stop all services AND remove volumes (data loss!)
	@echo "  WARNING: This will remove all persistent data (Prometheus metrics, Grafana settings, Loki logs, Tempo traces)."
	@echo "  Press Ctrl-C to cancel, or wait 5 seconds to continue..."
	@sleep 5
	@$(COMPOSE) down -v
	@echo "  Volumes removed."

logs: ## Follow logs from all services
	@$(COMPOSE) logs -f

validate: ## Validate docker-compose config
	@echo "  Validating docker-compose configuration..."
	@$(COMPOSE) config --quiet && echo "  Config is valid." || (echo "  ERROR: config validation failed"; exit 1)

check: ## Prove the exposure rules: localhost-only ports, required Grafana password
	@bash tests/check-exposure.sh

pull: ## Pull latest images for all services
	@$(COMPOSE) pull

##@ Service shortcuts

grafana: ## Open Grafana in browser
	@echo "  Opening Grafana at http://localhost:$$(grep GRAFANA_PORT .env | cut -d= -f2)"
	@$(OPEN_CMD) "http://localhost:$$(grep GRAFANA_PORT .env | cut -d= -f2)" 2>/dev/null || \
	  echo "  URL: http://localhost:$$(grep GRAFANA_PORT .env | cut -d= -f2)"

prometheus: ## Open Prometheus in browser
	@$(OPEN_CMD) "http://localhost:$$(grep PROMETHEUS_PORT .env | cut -d= -f2)" 2>/dev/null || \
	  echo "  URL: http://localhost:$$(grep PROMETHEUS_PORT .env | cut -d= -f2)"

loki: ## Open Loki status page in browser
	@$(OPEN_CMD) "http://localhost:$$(grep LOKI_PORT .env | cut -d= -f2)/ready" 2>/dev/null || \
	  echo "  URL: http://localhost:$$(grep LOKI_PORT .env | cut -d= -f2)/ready"

tempo: ## Open Tempo status page in browser
	@$(OPEN_CMD) "http://localhost:$$(grep TEMPO_PORT .env | cut -d= -f2)/ready" 2>/dev/null || \
	  echo "  URL: http://localhost:$$(grep TEMPO_PORT .env | cut -d= -f2)/ready"
