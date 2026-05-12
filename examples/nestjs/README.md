# NestJS / Node.js Instrumentation Guide

This guide shows how to instrument a NestJS application (or any Node.js app)
to send telemetry (traces, metrics, logs) to the observability stack.

## Prerequisites

- Node.js 18+
- npm or yarn

## 1. Install packages

```bash
npm install \
  @opentelemetry/sdk-node \
  @opentelemetry/auto-instrumentations-node \
  @opentelemetry/instrumentation-runtime-node \
  @opentelemetry/exporter-trace-otlp-http \
  @opentelemetry/exporter-metrics-otlp-http \
  @opentelemetry/sdk-metrics \
  @opentelemetry/resources \
  @opentelemetry/semantic-conventions
```

> `@opentelemetry/instrumentation-runtime-node` is required for the Node.js
> dashboard panels that show event loop lag, heap usage, GC activity, and
> active handles. Without it, those panels are empty.

## 2. Add telemetry bootstrap

Copy `src/telemetry.ts` from this directory into your project's `src/`.

## 3. Import telemetry FIRST in main.ts

```typescript
// src/main.ts
import './telemetry';   // MUST be the very first import

import { NestFactory } from '@nestjs/core';
import { AppModule } from './app.module';

async function bootstrap() {
  const app = await NestFactory.create(AppModule);
  await app.listen(3000);
}

bootstrap();
```

## 4. Configure environment variables

Add to your `.env` (or set in docker-compose / process supervisor):

```dotenv
SERVICE_NAME=my-nestjs-app
SERVICE_VERSION=1.0.0
NODE_ENV=development
OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318
```

## 5. Structured logging (Pino)

To include `trace_id` and `span_id` in logs (enabling log-to-trace linking
in Grafana), use `nestjs-pino` with the OTel context:

```bash
npm install nestjs-pino pino-http @opentelemetry/api
```

```typescript
// In your AppModule imports:
import { LoggerModule } from 'nestjs-pino';
import { trace, context } from '@opentelemetry/api';

LoggerModule.forRoot({
  pinoHttp: {
    mixin() {
      const span = trace.getActiveSpan();
      if (!span) return {};
      const { traceId, spanId } = span.spanContext();
      return { trace_id: traceId, span_id: spanId };
    },
    transport: { target: 'pino-pretty' },
  },
}),
```

## 6. Custom metrics (optional)

```typescript
import { metrics } from '@opentelemetry/api';

const meter = metrics.getMeter('my-nestjs-app');

// Counter
const requestCounter = meter.createCounter('app.requests.total', {
  description: 'Total number of requests',
});

// Histogram
const processingTime = meter.createHistogram('app.processing.duration', {
  description: 'Processing duration in milliseconds',
  unit: 'ms',
});

// Usage in a service method:
requestCounter.add(1, { route: '/api/users', method: 'GET' });
processingTime.record(42, { operation: 'db.query' });
```

## 7. Verify instrumentation

1. Start your app with `OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318`
2. Make a few HTTP requests
3. Open Grafana → Explore → Tempo → search by `service.name = my-nestjs-app`
4. Check Prometheus for `http_server_request_duration_seconds_count`

## What gets traced automatically

| Library | Auto-instrumented |
|---------|------------------|
| Express (via NestJS) | All HTTP requests |
| Fetch / undici | Outgoing HTTP calls |
| pg / postgres.js | PostgreSQL queries |
| mysql2 | MySQL queries |
| ioredis / redis | Redis commands |
| DNS | DNS lookups |

## Dashboard

The **Node.js — Application Overview** dashboard in Grafana shows:
- Request rate and latency percentiles
- Error rate
- Event loop lag
- Heap memory usage
- GC activity
