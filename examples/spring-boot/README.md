# Spring Boot Instrumentation Guide

This guide shows how to instrument a Spring Boot application using
Micrometer + the OpenTelemetry Java agent to send telemetry to the
observability stack.

## Approach: OpenTelemetry Java Agent (zero-code)

The easiest approach is the OTel Java agent — attach it as a JVM argument
and it automatically instruments your app without any code changes.

### 1. Download the agent

```bash
curl -Lo opentelemetry-javaagent.jar \
  https://github.com/open-telemetry/opentelemetry-java-instrumentation/releases/latest/download/opentelemetry-javaagent.jar
```

### 2. Start your app with the agent

```bash
java \
  -javaagent:opentelemetry-javaagent.jar \
  -Dotel.service.name=my-spring-app \
  -Dotel.service.version=1.0.0 \
  -Dotel.exporter.otlp.endpoint=http://localhost:4318 \
  -Dotel.exporter.otlp.protocol=http/protobuf \
  -Dotel.traces.exporter=otlp \
  -Dotel.metrics.exporter=otlp \
  -Dotel.logs.exporter=otlp \
  -jar target/my-app.jar
```

### 3. Docker Compose integration

```yaml
services:
  my-spring-app:
    image: my-spring-app:latest
    environment:
      OTEL_SERVICE_NAME: my-spring-app
      OTEL_SERVICE_VERSION: "1.0.0"
      OTEL_EXPORTER_OTLP_ENDPOINT: http://otel-collector:4318
      OTEL_EXPORTER_OTLP_PROTOCOL: http/protobuf
      JAVA_TOOL_OPTIONS: >-
        -javaagent:/agents/opentelemetry-javaagent.jar
    volumes:
      - ./opentelemetry-javaagent.jar:/agents/opentelemetry-javaagent.jar:ro
    networks:
      - observability   # join the observability stack network
```

## Approach: Micrometer + Spring Boot Actuator (metrics only)

If you only need metrics (no traces), Micrometer with the Prometheus registry
is simpler:

### 1. Add dependencies (Maven)

```xml
<dependency>
  <groupId>org.springframework.boot</groupId>
  <artifactId>spring-boot-starter-actuator</artifactId>
</dependency>
<dependency>
  <groupId>io.micrometer</groupId>
  <artifactId>micrometer-registry-prometheus</artifactId>
</dependency>
```

### 2. Configure application.properties

```properties
management.endpoints.web.exposure.include=prometheus,health,info
management.endpoint.prometheus.enabled=true
management.metrics.export.prometheus.enabled=true
spring.application.name=my-spring-app
```

### 3. Add Prometheus scrape config

Add to `docker/prometheus/prometheus.yml` in the observability stack:

```yaml
scrape_configs:
  - job_name: my-spring-app
    metrics_path: /actuator/prometheus
    static_configs:
      - targets: ["host.docker.internal:8080"]
```

## Approach: Micrometer OTLP (metrics + traces via OTel)

For full observability with Micrometer's OTLP support (Spring Boot 3.2+):

```xml
<dependency>
  <groupId>io.micrometer</groupId>
  <artifactId>micrometer-tracing-bridge-otel</artifactId>
</dependency>
<dependency>
  <groupId>io.opentelemetry</groupId>
  <artifactId>opentelemetry-exporter-otlp</artifactId>
</dependency>
```

```properties
management.otlp.metrics.export.url=http://localhost:4318/v1/metrics
management.otlp.tracing.endpoint=http://localhost:4318/v1/traces
management.tracing.sampling.probability=1.0
```

## Structured logging with Logback

To include trace context in logs (for Grafana's log-to-trace linking):

```xml
<!-- logback-spring.xml -->
<configuration>
  <appender name="STDOUT" class="ch.qos.logback.core.ConsoleAppender">
    <encoder class="net.logstash.logback.encoder.LogstashEncoder">
      <provider class="io.micrometer.tracing.otel.bridge.OtelCurrentTraceContext"/>
    </encoder>
  </appender>
  <root level="INFO">
    <appender-ref ref="STDOUT"/>
  </root>
</configuration>
```

## What gets traced automatically (Java agent)

| Component | Coverage |
|-----------|----------|
| Spring MVC / WebFlux | All HTTP endpoints |
| JDBC | SQL queries |
| Spring Data | Repository calls |
| Kafka / RabbitMQ | Message producers and consumers |
| Redis (Lettuce/Jedis) | All commands |
| gRPC | Client and server |
| Feign / RestTemplate | Outgoing HTTP |
