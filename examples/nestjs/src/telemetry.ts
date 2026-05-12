/**
 * telemetry.ts — OpenTelemetry SDK bootstrap for Node.js / NestJS
 *
 * IMPORTANT: This file must be imported BEFORE any other module.
 *
 * In main.ts:
 *   import './telemetry';      // <-- must be the very first import
 *   import { NestFactory } from '@nestjs/core';
 *   ...
 *
 * Required packages:
 *   npm install \
 *     @opentelemetry/sdk-node \
 *     @opentelemetry/auto-instrumentations-node \
 *     @opentelemetry/instrumentation-runtime-node \
 *     @opentelemetry/exporter-trace-otlp-http \
 *     @opentelemetry/exporter-metrics-otlp-http \
 *     @opentelemetry/sdk-metrics \
 *     @opentelemetry/resources \
 *     @opentelemetry/semantic-conventions
 */

import { NodeSDK } from '@opentelemetry/sdk-node';
import { OTLPTraceExporter } from '@opentelemetry/exporter-trace-otlp-http';
import { OTLPMetricExporter } from '@opentelemetry/exporter-metrics-otlp-http';
import { PeriodicExportingMetricReader } from '@opentelemetry/sdk-metrics';
import { getNodeAutoInstrumentations } from '@opentelemetry/auto-instrumentations-node';
import { RuntimeNodeInstrumentation } from '@opentelemetry/instrumentation-runtime-node';
import { Resource } from '@opentelemetry/resources';
import {
  SEMRESATTRS_SERVICE_NAME,
  SEMRESATTRS_SERVICE_VERSION,
  SEMRESATTRS_DEPLOYMENT_ENVIRONMENT,
} from '@opentelemetry/semantic-conventions';

const OTEL_ENDPOINT =
  process.env.OTEL_EXPORTER_OTLP_ENDPOINT ?? 'http://localhost:4318';

const resource = Resource.default().merge(
  new Resource({
    [SEMRESATTRS_SERVICE_NAME]: process.env.SERVICE_NAME ?? 'nestjs-app',
    [SEMRESATTRS_SERVICE_VERSION]: process.env.SERVICE_VERSION ?? '1.0.0',
    [SEMRESATTRS_DEPLOYMENT_ENVIRONMENT]:
      process.env.NODE_ENV ?? 'development',
  }),
);

const traceExporter = new OTLPTraceExporter({
  url: `${OTEL_ENDPOINT}/v1/traces`,
});

const metricExporter = new OTLPMetricExporter({
  url: `${OTEL_ENDPOINT}/v1/metrics`,
});

const metricReader = new PeriodicExportingMetricReader({
  exporter: metricExporter,
  exportIntervalMillis: 15_000, // export every 15 seconds
});

const sdk = new NodeSDK({
  resource,
  traceExporter,
  metricReader,
  instrumentations: [
    // Runtime metrics: event loop lag, heap, GC, active handles
    new RuntimeNodeInstrumentation({
      monitoringPrecision: 5, // measurement interval in ms
    }),
    getNodeAutoInstrumentations({
      // HTTP instrumentation — traces incoming and outgoing HTTP calls
      '@opentelemetry/instrumentation-http': {
        enabled: true,
        // Filter out health-check noise
        ignoreIncomingRequestHook: (req) =>
          req.url === '/health' || req.url === '/metrics',
      },
      // Express instrumentation (NestJS uses Express under the hood)
      '@opentelemetry/instrumentation-express': { enabled: true },
      // Database instrumentations
      '@opentelemetry/instrumentation-pg': { enabled: true },
      '@opentelemetry/instrumentation-mysql2': { enabled: true },
      '@opentelemetry/instrumentation-redis': { enabled: true },
      '@opentelemetry/instrumentation-ioredis': { enabled: true },
      // DNS, net
      '@opentelemetry/instrumentation-dns': { enabled: true },
      '@opentelemetry/instrumentation-net': { enabled: true },
      // Fetch / undici
      '@opentelemetry/instrumentation-undici': { enabled: true },
    }),
  ],
});

sdk.start();

// Graceful shutdown — flush spans and metrics before process exits
process.on('SIGTERM', () => {
  sdk
    .shutdown()
    .then(() => console.log('OpenTelemetry SDK shut down gracefully'))
    .catch((err) => console.error('Error shutting down OTel SDK', err))
    .finally(() => process.exit(0));
});

process.on('SIGINT', () => {
  sdk
    .shutdown()
    .then(() => process.exit(0))
    .catch(() => process.exit(1));
});

export { sdk };
