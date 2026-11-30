# Contributing to observability-stack

## Prerequisites

- Docker Engine 24+ with Docker Compose v2
- 4 GB RAM available for the containers
- Ports 3000, 3100, 4317, 9090, 9411 free

## Getting started

```bash
git clone https://github.com/tmessaoudi-official/observability-stack
cd observability-stack
docker compose up -d
```

Dashboards are available at http://localhost:3000 (Grafana, user `admin`, password from `.env`: `make status` prints it).

## Stack components

| Service | Port | Role |
|---------|------|------|
| Prometheus | 9090 | Metrics scraping and storage |
| Grafana | 3000 | Dashboards and alerting |
| Loki | 3100 | Log aggregation |
| Tempo | 4317 | Distributed trace storage |
| OpenTelemetry Collector | — | Receives OTLP, routes to backends |

## Adding a new dashboard

1. Design the dashboard in Grafana UI
2. Export as JSON: Dashboard → Share → Export → Save to file
3. Place the JSON in `grafana/provisioning/dashboards/`
4. It auto-loads on the next container restart

## Adding a new scrape target

Edit `prometheus/prometheus.yml` and add a `scrape_configs` entry. Restart Prometheus:
```bash
docker compose restart prometheus
```

## Pull requests

1. Fork and create a branch
2. Run `docker compose up -d` and verify your changes work end-to-end
3. Open a PR describing the added/modified component and the use case it covers
