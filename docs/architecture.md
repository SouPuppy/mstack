# Architecture

The stack is built around a stable Velocity network with independent backend instances.

The Docker image is intentionally small and local. It only provides Java and a generic entrypoint. Server jars, plugin jars, and mod jars are local artifacts managed by this project. This avoids hidden image behavior such as automatic server generation, plugin downloads, or server-type branching.

## Services

| Service | Runtime | Role |
| --- | --- | --- |
| `velocity` | Velocity | Public entry point and cross-server routing |
| `lobby` | Paper | Sky-island portal lobby |
| `survival` | Fabric | Technical survival server |
| `mirror` | Fabric | Test mirror restored from survival backups |
| `creative` | Fabric | Creative building, Syncmatica/Litematica support, Fabric WorldEdit, and void overworld/nether/end |
| `featured` | Paper/Folia | Rotating limited-time gameplay slot |
| `prometheus` | Prometheus | Local-only metrics collection for the Minecraft services |
| `grafana` | Grafana | Local dashboard UI provisioned from this project |

## Boundaries

Velocity only knows backend service names:

```text
lobby:25565
survival:25565
mirror:25565
creative:25565
featured:25565
```

Backend servers do not expose public ports. They only join the internal Docker network.
Prometheus and Grafana are both local-only on the host. Prometheus scrapes
backend exporters over the internal Docker network and Grafana reads from the
local Prometheus service.

Each server has its own config source:

```text
servers/<name>/config
```

Each server has its own local artifact source:

```text
artifacts/<name>
```

Each server has its own runtime data:

```text
runtime/data/<name>
```

Backups are outside the project:

```text
/mnt/d/Backups/minecraft/<name>
```

## Configuration Flow

Configuration templates are synced into runtime directories before startup:

```text
servers/<name>/config -> runtime/data/<name>
artifacts/<name>       -> runtime/data/<name>
```

Files ending in `.template` are rendered by `./scripts/tools/sync.sh`.

This keeps secrets out of Git while still keeping the server layout reproducible.

Worlds, player data, and plugin database files remain live state in
`runtime/data/<name>` and are persisted through backups. See
`docs/persistence.md` for the storage policy, including the lobby map exception.
