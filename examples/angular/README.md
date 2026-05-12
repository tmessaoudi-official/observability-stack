# Angular Instrumentation Guide

This guide shows how to add frontend observability to an Angular application
using the OpenTelemetry Web SDK and Web Vitals.

## What you can observe from the browser

- **Core Web Vitals**: LCP, INP (replaces FID), CLS, FCP, TTFB
- **Custom traces**: user interactions, API calls, route transitions
- **JavaScript errors**: unhandled exceptions as span events
- **Resource timing**: script/image/font load durations

> Note: Browser traces are sent from the user's browser directly to the OTel
> Collector over HTTP. The collector must be reachable from the browser
> (typically via a reverse proxy in production).

## 1. Install packages

```bash
npm install \
  @opentelemetry/sdk-trace-web \
  @opentelemetry/exporter-trace-otlp-http \
  @opentelemetry/auto-instrumentations-web \
  @opentelemetry/context-zone \
  @opentelemetry/instrumentation-document-load \
  @opentelemetry/instrumentation-fetch \
  @opentelemetry/instrumentation-xml-http-request \
  @opentelemetry/instrumentation-user-interaction \
  web-vitals
```

## 2. Create telemetry bootstrap

```typescript
// src/app/telemetry/otel.ts
import { WebTracerProvider } from '@opentelemetry/sdk-trace-web';
import { OTLPTraceExporter } from '@opentelemetry/exporter-trace-otlp-http';
import { BatchSpanProcessor } from '@opentelemetry/sdk-trace-base';
import { ZoneContextManager } from '@opentelemetry/context-zone';
import { Resource } from '@opentelemetry/resources';
import { SEMRESATTRS_SERVICE_NAME, SEMRESATTRS_SERVICE_VERSION } from '@opentelemetry/semantic-conventions';
import { registerInstrumentations } from '@opentelemetry/instrumentation';
import { DocumentLoadInstrumentation } from '@opentelemetry/instrumentation-document-load';
import { FetchInstrumentation } from '@opentelemetry/instrumentation-fetch';
import { XMLHttpRequestInstrumentation } from '@opentelemetry/instrumentation-xml-http-request';
import { UserInteractionInstrumentation } from '@opentelemetry/instrumentation-user-interaction';

const COLLECTOR_URL = (window as any).ENV?.OTEL_ENDPOINT ?? 'http://localhost:4318';

const provider = new WebTracerProvider({
  resource: new Resource({
    [SEMRESATTRS_SERVICE_NAME]: 'my-angular-app',
    [SEMRESATTRS_SERVICE_VERSION]: '1.0.0',
  }),
  spanProcessors: [
    new BatchSpanProcessor(
      new OTLPTraceExporter({ url: `${COLLECTOR_URL}/v1/traces` }),
      { maxExportBatchSize: 50, scheduledDelayMillis: 5000 }
    ),
  ],
});

provider.register({ contextManager: new ZoneContextManager() });

registerInstrumentations({
  instrumentations: [
    new DocumentLoadInstrumentation(),
    new FetchInstrumentation({
      propagateTraceHeaderCorsUrls: [/^https?:\/\/api\./],
    }),
    new XMLHttpRequestInstrumentation({
      propagateTraceHeaderCorsUrls: [/^https?:\/\/api\./],
    }),
    new UserInteractionInstrumentation({
      eventNames: ['click', 'submit'],
    }),
  ],
});

export const tracer = provider.getTracer('my-angular-app');
```

## 3. Add Web Vitals reporting

```typescript
// src/app/telemetry/web-vitals.ts
import { onLCP, onINP, onCLS, onFCP, onTTFB } from 'web-vitals';
import { metrics } from '@opentelemetry/api';

const meter = metrics.getMeter('web-vitals');
const lcp = meter.createHistogram('web_vitals_lcp', { unit: 'ms' });
const inp = meter.createHistogram('web_vitals_inp', { unit: 'ms' });
const cls = meter.createHistogram('web_vitals_cls');
const fcp = meter.createHistogram('web_vitals_fcp', { unit: 'ms' });
const ttfb = meter.createHistogram('web_vitals_ttfb', { unit: 'ms' });

const attrs = { page: window.location.pathname };

onLCP((m) => lcp.record(m.value, attrs));
onINP((m) => inp.record(m.value, attrs));
onCLS((m) => cls.record(m.value, attrs));
onFCP((m) => fcp.record(m.value, attrs));
onTTFB((m) => ttfb.record(m.value, attrs));
```

## 4. Bootstrap in main.ts

```typescript
// src/main.ts
import './app/telemetry/otel';       // initialize tracing first
import './app/telemetry/web-vitals'; // then web vitals
import { bootstrapApplication } from '@angular/platform-browser';
import { AppComponent } from './app/app.component';
import { appConfig } from './app/app.config';

bootstrapApplication(AppComponent, appConfig);
```

## 5. Custom spans for route transitions

```typescript
// src/app/telemetry/router-instrumentation.ts
import { Injectable } from '@angular/core';
import { Router, NavigationStart, NavigationEnd } from '@angular/router';
import { trace, context, SpanStatusCode } from '@opentelemetry/api';
import { filter } from 'rxjs/operators';

@Injectable({ providedIn: 'root' })
export class RouterInstrumentationService {
  private tracer = trace.getTracer('angular-router');
  private activeSpan: ReturnType<typeof this.tracer.startSpan> | null = null;

  constructor(private router: Router) {
    this.router.events
      .pipe(filter((e) => e instanceof NavigationStart))
      .subscribe((event: any) => {
        this.activeSpan = this.tracer.startSpan(`navigate ${event.url}`, {
          attributes: { 'navigation.url': event.url },
        });
      });

    this.router.events
      .pipe(filter((e) => e instanceof NavigationEnd))
      .subscribe((event: any) => {
        if (this.activeSpan) {
          this.activeSpan.setAttribute('navigation.final_url', event.urlAfterRedirects);
          this.activeSpan.setStatus({ code: SpanStatusCode.OK });
          this.activeSpan.end();
          this.activeSpan = null;
        }
      });
  }
}
```

## 6. CORS configuration

Your API gateway / backend must allow the OTel trace context headers:

```
Access-Control-Allow-Headers: traceparent, tracestate, baggage
```

For development with a local collector, also allow:

```
Access-Control-Allow-Origin: http://localhost:4200
```

## Production considerations

- Do **not** expose the OTel Collector's port directly to the internet.
  Instead, add an Nginx path-based proxy in front of it:

  ```nginx
  location /v1/traces {
    proxy_pass http://otel-collector:4318/v1/traces;
  }
  ```

- Use sampling to reduce volume: `OTEL_TRACES_SAMPLER=parentbased_traceidratio`
  with `OTEL_TRACES_SAMPLER_ARG=0.1` (10% sampling) in production.

- Web Vitals data (INP, LCP, CLS) is available in the Prometheus metrics
  if you add a Grafana dashboard that queries `web_vitals_*` metrics.
