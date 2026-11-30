# Observability Stack

A complete, production-quality local observability stack in one command.
Pre-wired dashboards, zero manual configuration required after `make up`.

## What's included

| Service | Purpose | Port |
|---------|---------|------|
| **Grafana** | Dashboards, alerting, log explorer | 3000 |
| **Prometheus** | Metrics storage and scraping | 9090 |
| **Loki** | Log aggregation | 3100 |
| **Tempo** | Distributed tracing backend | 3200 |
| **OpenTelemetry Collector** | OTLP receiver, routes to all backends | 4317 (gRPC), 4318 (HTTP) |
| **Promtail** | Docker container log shipper → Loki | 9080 |
| **cAdvisor** | Container resource metrics (CPU/mem/disk/net) | internal |

## Prerequisites

- Docker Engine 24+ with Compose plugin (`docker compose version`)
- 4 GB RAM available for containers
- Linux or macOS (Windows with WSL2 also works)

## Quickstart

```bash
# 1. Clone and enter the directory
git clone <repo-url> observability-stack
cd observability-stack

# 2. First-time setup: copies .env, pulls images, validates config
make setup

# 3. Start everything
make up

# 4. Check status and get access URLs
make status
```

Grafana is available at **http://localhost:3000**: user `admin`, with the random password `make setup`
wrote to `.env` (`make status` prints it). The stack refuses to start without one.

All datasources (Prometheus, Loki, Tempo) and dashboards are pre-provisioned —
no clicks required.

## Pre-built dashboards

Three dashboards are auto-loaded on first start:

| Dashboard | What it shows |
|-----------|--------------|
| **Symfony — Application Overview** | HTTP rate/latency/errors by route, Doctrine slow queries, Messenger queue |
| **Node.js — Application Overview** | Request rate, latency percentiles, event loop lag, heap usage, GC |
| **Infrastructure — Container Overview** | CPU, memory, disk I/O, network per container |

## Sending telemetry from your app

Your application sends OTLP telemetry to the **OpenTelemetry Collector**:

| Protocol | Endpoint |
|----------|---------|
| OTLP HTTP | `http://localhost:4318` |
| OTLP gRPC | `localhost:4317` |

Set these environment variables in your app:

```bash
OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318
OTEL_SERVICE_NAME=my-app
OTEL_SERVICE_VERSION=1.0.0
```

See the `examples/` directory for language-specific guides:

- [`examples/symfony/`](examples/symfony/README.md) — PHP / Symfony
- [`examples/nestjs/`](examples/nestjs/README.md) — Node.js / NestJS
- [`examples/spring-boot/`](examples/spring-boot/README.md) — Java / Spring Boot
- [`examples/angular/`](examples/angular/README.md) — Angular (browser)

## Makefile reference

```
make setup       First-time setup: copy .env, pull images, validate
make up          Start all services in the background
make down        Stop all services (data volumes preserved)
make status      Show health + access URLs for all services
make clean       Stop + remove all volumes (data loss — with 5s warning)
make logs        Follow logs from all services
make validate    Validate docker-compose config syntax
make pull        Pull latest images
make grafana     Open Grafana in browser
make prometheus  Open Prometheus in browser
make loki        Open Loki /ready page
make tempo       Open Tempo /ready page
```

## Architecture

```
Your App
  │
  ├─ OTLP HTTP :4318 ──→ OTel Collector ──→ Loki   (logs)
  │                              │         ──→ Tempo  (traces)
  │                              └─────────→ Prometheus (metrics, scraped from :8889)
  │
  ├─ Docker logs ──→ Promtail ──→ Loki
  │
  └─ Docker daemon ─→ cAdvisor ──→ Prometheus (container CPU/mem/disk/net)

Grafana reads from:  Prometheus + Loki + Tempo
```

The OTel Collector is the single ingestion point for your apps.
Promtail runs independently and ships Docker container logs directly to Loki.

## Configuration

### Ports

All ports are configurable via `.env`. Defaults are in `.env.example`.

Every port is published on `BIND_ADDRESS`, `127.0.0.1` by default: only this machine can reach the stack.
Apps running on the host use `localhost` as shown above; apps in containers join the `observability` network
(see below) instead of going through the host. Set `BIND_ADDRESS=0.0.0.0` only on a trusted network:
Prometheus (with its lifecycle API), Loki, Tempo and the OTel Collector have no authentication.
`make check` proves these rules on the rendered config (CI runs it too).

### Persistent data

Named Docker volumes store all data:

| Volume | Contents |
|--------|---------|
| `prometheus_data` | Metrics (15-day retention) |
| `grafana_data` | Dashboard customizations, alert rules |
| `loki_data` | Log chunks and index |
| `tempo_data` | Trace blocks |

`make clean` removes all volumes. `make down` preserves them.

The Grafana admin password is applied only when `grafana_data` is created. A stack started before this
change keeps its old password (possibly `admin`), and its `.env` may still say `admin` too. Set a new one
without losing data: empty the value in `.env` (`GRAFANA_ADMIN_PASSWORD=`), run `make setup` (it generates a
random one), then, with the stack up:

```bash
grep '^GRAFANA_ADMIN_PASSWORD=' .env | cut -d= -f2- | docker exec -i obs_grafana grafana cli admin reset-admin-password --password-from-stdin
```

### Adding scrape targets

Edit `docker/prometheus/prometheus.yml`, then reload Prometheus without restart:

```bash
curl -X POST http://localhost:9090/-/reload
```

### Adding dashboards

Drop a Grafana JSON file into `docker/grafana/provisioning/dashboards/`.
Grafana reloads dashboards every 30 seconds automatically.

### Local overrides

`docker-compose.override.yml` is gitignored. Use it for machine-specific tweaks:

```yaml
# Mount extra log directories into Promtail
services:
  promtail:
    volumes:
      - /path/to/my-app/logs:/app-logs:ro
```

## Connecting your app's Docker network

If your app runs in its own Docker Compose network, join the `observability`
network to use internal service names:

```yaml
# In your app's docker-compose.yml
services:
  my-app:
    networks:
      - default
      - observability
    environment:
      OTEL_EXPORTER_OTLP_ENDPOINT: http://otel-collector:4318

networks:
  observability:
    external: true
    name: observability
```

## Trace-to-log correlation

Loki is configured with derived fields that extract `trace_id` from log lines.
Any log containing `"trace_id":"<id>"` (JSON) or `trace_id=<id>` (plain text)
will show a clickable link to the corresponding Tempo trace.

For this to work, your app must inject trace context into logs. See the
instrumentation guides in `examples/` for language-specific instructions.

## Service map

The Grafana Tempo datasource is configured with `serviceMap.datasourceUid: prometheus`.
This enables the **Service Map** view in Tempo, which renders a live call-graph
derived from span metrics generated by Tempo's `metrics_generator`.

The feature requires:
- `metrics_generator` enabled in `docker/tempo/tempo-config.yml` (already done)
- `--enable-feature=remote-write-receiver` on Prometheus (already done)
- Traffic flowing through the stack for at least one scrape interval (15s)

## Troubleshooting

**Grafana shows "No data"**
- Confirm your app is sending to `http://localhost:4318`
- Check the OTel Collector logs: `docker logs obs_otel_collector`
- Visit http://localhost:9090/targets to see which Prometheus scrape targets are up

**Loki shows "context deadline exceeded"**
- Loki is likely still starting up. Wait 30 seconds and retry.
- Check: `docker logs obs_loki`

**Tempo traces not appearing**
- Verify the OTel Collector can reach Tempo: `docker logs obs_otel_collector | grep tempo`
- Ensure your app is sending traces (not just metrics or logs)

**Port conflicts**
- Edit `.env` and change the conflicting port, then `make down && make up`

## License

MIT — see [LICENSE](LICENSE).
