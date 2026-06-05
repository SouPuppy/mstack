# Monitoring

This stack collects Minecraft metrics with in-server exporters and Prometheus.
Grafana is intentionally not part of this project; point the existing Grafana
at this Prometheus instance.

## Services

Prometheus runs as the `prometheus` Compose service and is bound to localhost:

```text
127.0.0.1:${PROMETHEUS_PORT:-9090} -> prometheus:9090
```

Velocity remains the only public service port. The Minecraft exporter ports are
not published to the host; Prometheus reaches them over the internal `mcnet`
Docker network.

The default container user is `PROMETHEUS_USER=0:0` so the official Prometheus
image can write to the bind-mounted `runtime/data/prometheus` directory without
host-side ownership changes. Override it in `.env` if you pre-create that
directory with different ownership.

## Exporters

Fabric servers use FabricExporter and Spark:

```text
survival -> fabricexporter + spark -> survival:${FABRIC_EXPORTER_PORT:-25585}
creative -> fabricexporter + spark -> creative:${FABRIC_EXPORTER_PORT:-25585}
mirror   -> fabricexporter + spark -> mirror:${FABRIC_EXPORTER_PORT:-25585}
```

Paper servers use Sladkoff's Minecraft Prometheus Exporter:

```text
lobby    -> minecraft-prometheus-exporter -> lobby:${PAPER_EXPORTER_PORT:-9940}
featured -> minecraft-prometheus-exporter -> featured:${PAPER_EXPORTER_PORT:-9940}
```

`mirror` and `featured` are optional profile services. Their Prometheus targets
may show as down when those profiles are stopped.

## Start

Fetch exporter artifacts and sync rendered configs:

```bash
./scripts/tools/fetch.sh
./scripts/tools/sync.sh all
```

Start the core services and Prometheus:

```bash
./scripts/dev/up.sh
```

Or start Prometheus directly after syncing:

```bash
docker compose --env-file .env -f compose.yml up -d prometheus
```

## Grafana

Add a Prometheus data source in your existing Grafana:

```text
http://127.0.0.1:9090
```

If Grafana runs in another Docker network, connect that container/network to
this host-local Prometheus endpoint or proxy it explicitly from your Grafana
stack. Do not expose Minecraft exporter ports publicly.

## Verify

Prometheus readiness:

```bash
curl http://127.0.0.1:9090/-/ready
```

Target status:

```bash
curl http://127.0.0.1:9090/api/v1/targets
```

Useful metrics to check in Prometheus:

```text
up
minecraft_players_online
minecraft_loaded_chunks
minecraft_entities
minecraft_tps
minecraft_mspt
mc_players_online_total
mc_tps
mc_tick_duration_average
mc_loaded_chunks_total
mc_entities_total
mc_jvm_memory
```

Run the project diagnostics:

```bash
./scripts/utils/diagnose.sh
```
