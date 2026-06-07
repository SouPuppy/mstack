# Monitoring

This stack collects Minecraft metrics with in-server exporters, Prometheus,
and a local Grafana instance.

## Services

Prometheus runs as the `prometheus` Compose service and is only reachable on
the internal `mcnet` Docker network. It is not published to the host, which
avoids any `9090` conflicts on the machine.

Velocity remains the only public service port. The Minecraft exporter ports are
not published to the host; Prometheus reaches them over the internal `mcnet`
Docker network.

Node Exporter runs as the `node-exporter` Compose service on the same internal
network. It is not published to the host; Prometheus scrapes it at
`node-exporter:9100` with `job="node"` to collect host CPU, load, memory,
disk I/O, and network metrics for Grafana.

Grafana runs as the `grafana` Compose service and is bound to all host
interfaces:

```text
0.0.0.0:${GRAFANA_PORT:-3210} -> grafana:3000
```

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

Or start the monitoring services directly after syncing:

```bash
docker compose --env-file .env -f compose.yml up -d prometheus grafana node-exporter
```

## Grafana

Grafana is provisioned from this project and reads its data source from the
local Prometheus service:

```text
http://prometheus:9090
```

Open Grafana at:

```text
http://<host-ip>:3210
```

The Minecraft Grafana dashboard source lives in this project:

```text
monitoring/grafana/dashboards/minecraft-overview.json
```

It is copied into `runtime/config/grafana/dashboards/` by
`./scripts/tools/sync.sh monitoring` and provisioned automatically by Grafana
on startup.

The dashboard datasource UID is `minecraft-prometheus`, which matches the
provisioned Prometheus datasource in this repo.

`./scripts/tools/sync-grafana-dashboard.sh` remains only as a compatibility
helper for manual dashboard reloads; it is not needed for the normal sync
flow.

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
node_cpu_seconds_total
node_load1
node_memory_MemAvailable_bytes
node_disk_read_bytes_total
node_network_receive_bytes_total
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
