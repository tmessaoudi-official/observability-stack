# observability-stack — Project Config

## What this project is

A self-contained, production-quality local observability stack.
One `make setup && make up` gives any developer:
- Pre-wired Grafana dashboards (no manual clicks)
- Automatic container log collection via Promtail
- OTLP endpoint for PHP/Symfony, Node.js, Java, and Angular apps

## Project structure

```
observability-stack/
├── docker/
│   ├── prometheus/prometheus.yml          # scrape configs
│   ├── grafana/
│   │   ├── provisioning/
│   │   │   ├── datasources/datasources.yml
│   │   │   └── dashboards/
│   │   │       ├── dashboards.yml          # provider config
│   │   │       ├── symfony-overview.json
│   │   │       ├── nodejs-overview.json
│   │   │       └── infrastructure.json
│   │   └── grafana.ini
│   ├── loki/loki-config.yml
│   ├── tempo/tempo-config.yml
│   ├── otel-collector/otel-config.yml
│   └── promtail/promtail-config.yml
├── docker-compose.yml
├── docker-compose.override.yml            # gitignored, local tweaks
├── .env / .env.example                    # ports, credentials
├── Makefile                               # setup, up, down, status, clean
├── examples/
│   ├── symfony/                           # Symfony OTel config + README
│   ├── nestjs/                            # Node.js SDK bootstrap + README
│   ├── spring-boot/                       # Spring Boot instrumentation README
│   └── angular/                           # Angular web SDK README
├── .github/workflows/ci.yml
└── LICENSE (MIT)
```

## Key design decisions

### Tempo OTLP port
Tempo receives traces on its **internal** port 4317 (OTLP gRPC). The OTel
Collector is the only entry point from outside. Apps should send to the
Collector's port 4317/4318, not directly to Tempo.

### Loki log ingestion
Uses **native OTLP ingestion** (`/otlp` endpoint, available since Loki v3.0)
for logs arriving from the OTel Collector. Promtail uses the classic
`/loki/api/v1/push` endpoint for Docker container log scraping.

### Prometheus remote-write
Tempo's `metrics_generator` writes service graph metrics to Prometheus
via remote-write receiver (`--enable-feature=remote-write-receiver`).
This enables the Service Map panel in Grafana's Tempo datasource.

### cAdvisor
Container metrics (CPU, memory, disk I/O, network) are provided by cAdvisor
(`gcr.io/cadvisor/cadvisor:v0.49.1`). It runs `privileged: true` with
read-only mounts of `/rootfs`, `/sys`, `/var/lib/docker`. Prometheus scrapes
it on `cadvisor:8080`. Without it the Infrastructure dashboard panels would
be empty.

## Maintenance

- **Image version bumps**: edit the image tags in `docker-compose.yml`, run
  `make validate`, then `make down && make up`.
- **Adding dashboards**: drop a `.json` file into
  `docker/grafana/provisioning/dashboards/` — it's auto-loaded.
- **Adding scrape targets**: edit `docker/prometheus/prometheus.yml`, then
  `docker compose kill -s SIGHUP prometheus` (live reload via lifecycle API).

## Routing

This project is under `/stack/projects/` — handled directly by the main
conversation (global reasoning framework). Do NOT delegate to
`global-stack-lead-dev`.
