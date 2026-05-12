# Symfony Instrumentation Guide

This guide shows how to instrument a Symfony application to send telemetry
(traces, metrics, logs) to the observability stack.

## Prerequisites

- PHP 8.1+
- Symfony 6.x or 7.x
- Composer

## 1. Install packages

```bash
composer require \
  open-telemetry/opentelemetry-auto-symfony \
  open-telemetry/opentelemetry-auto-doctrine \
  open-telemetry/opentelemetry-auto-http-async \
  open-telemetry/exporter-otlp \
  open-telemetry/transport-grpc
```

For PHP extension support (recommended for production):

```bash
pecl install opentelemetry
# Add to php.ini: extension=opentelemetry.so
```

## 2. Configure environment variables

Add to your app's `.env` (or set in your container/process supervisor):

```dotenv
OTEL_PHP_AUTOLOAD_ENABLED=true
OTEL_SERVICE_NAME=my-symfony-app
OTEL_SERVICE_VERSION=1.0.0
OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318
OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf
OTEL_TRACES_EXPORTER=otlp
OTEL_METRICS_EXPORTER=otlp
OTEL_LOGS_EXPORTER=otlp
OTEL_PROPAGATORS=tracecontext,baggage

APP_NAME=my-symfony-app
APP_VERSION=1.0.0
```

## 3. Add the bundle config

Copy `config/packages/open_telemetry.yaml` from this directory into your
Symfony project's `config/packages/` directory.

## 4. Configure structured logging (Monolog)

To make Grafana's log-to-trace linking work, your logs must include `trace_id`
and `span_id` in JSON format. Add to `config/packages/monolog.yaml`:

```yaml
monolog:
  handlers:
    main:
      type: stream
      path: php://stdout
      level: debug
      formatter: monolog.formatter.json
      include_stacktraces: true

    # Optional: structured JSON with trace context
    otel:
      type: stream
      path: php://stdout
      level: info
      formatter: 'Monolog\Formatter\JsonFormatter'
```

For automatic trace context injection into Monolog, add:

```bash
composer require open-telemetry/opentelemetry-logger-monolog
```

Then in `services.yaml`:

```yaml
services:
  OpenTelemetry\Contrib\Logs\Monolog\Handler:
    arguments:
      $loggerProvider: '@open_telemetry.logs.logger_provider'
      $level: !php/const Monolog\Logger::DEBUG
```

## 5. Verify instrumentation

Start your Symfony app, make a few requests, then:

1. Open Grafana at http://localhost:3000
2. Go to **Explore** → select **Tempo** datasource
3. Search by service name `my-symfony-app`
4. Open a trace — you should see HTTP, Doctrine, and Messenger spans

Or check Prometheus:

```promql
# Verify metrics are arriving
http_server_request_duration_seconds_count{service_name="my-symfony-app"}
```

## What gets traced automatically

| Component | Spans emitted |
|-----------|--------------|
| HTTP kernel | Every request/response cycle |
| Doctrine ORM | SQL queries (sanitized by default) |
| Symfony HttpClient | Outgoing HTTP requests |
| Messenger | Message dispatch, handling, retry |
| Cache | Pool reads, writes, misses |
| Console | Command execution |

## Dashboard

The **Symfony — Application Overview** dashboard in Grafana shows:
- HTTP request rate by route
- Response time percentiles (P50/P95/P99)
- Error rate (4xx/5xx)
- Slow Doctrine queries
- Message Bus dispatched/processed/failed
