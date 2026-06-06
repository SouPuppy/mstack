# Operations

## Diagnose

```bash
./scripts/utils/diagnose.sh
```

This prints a compact health report and includes the current Compose service status.
Use verbose mode when you want optional artifact details or mount options:

```bash
./scripts/utils/diagnose.sh --verbose
```

Disable color when writing output to logs:

```bash
./scripts/utils/diagnose.sh --no-color
```

## Idempotency

Daily operations are designed to be safe to repeat:

- `scripts/tools/fetch.sh` skips matching local artifacts and only downloads missing or changed files.
- `scripts/tools/sync.sh all` copies changed files only, keeps generated config directories, and removes stale top-level plugin/mod jars only after replacement jars are copied successfully.
- `scripts/dev/build.sh` and `scripts/dev/up.sh` can be rerun to converge the Compose stack.
- `scripts/dev/down.sh` can be rerun when the stack is already stopped.
- `scripts/dev/bootstrap.sh` can be rerun; it fetches, builds, syncs, and diagnoses again.

State-changing tools are repeat-safe but intentionally create new history:

- `scripts/tools/backup.sh` creates a new timestamped backup each run and updates `metadata/latest-<server>.txt` after the archive is complete.
- `scripts/tools/restore.sh`, `scripts/tools/mirror.sh`, and `scripts/tools/feature.sh` validate sources in `runtime/tmp` before replacing runtime data, and archive previous data under `runtime/tmp/*-archive/`.

## Local Artifacts

The stack does not use `itzg/*` images or image-driven mod/plugin downloads.

Place server jars locally:

```text
artifacts/velocity/server.jar
artifacts/lobby/server.jar
artifacts/survival/server.jar
artifacts/creative/server.jar
```

Place optional jars when those servers are enabled:

```text
artifacts/mirror/server.jar
artifacts/featured/server.jar
```

Place plugin and mod jars locally:

```text
artifacts/lobby/plugins/
artifacts/survival/mods/
artifacts/mirror/mods/
artifacts/creative/mods/
artifacts/featured/plugins/
```

Fetch the default artifact set:

```bash
./scripts/tools/fetch.sh
```

Preview the artifact plan without downloading:

```bash
./scripts/tools/fetch.sh --plan-only
```

Increase or reduce parallel downloads:

```bash
./scripts/tools/fetch.sh --workers 6
```

Increase metadata resolve parallelism separately:

```bash
./scripts/tools/fetch.sh --metadata-workers 12
```

Show skipped download entries too:

```bash
./scripts/tools/fetch.sh --verbose
```

Apply artifacts and config into runtime directories:

```bash
./scripts/tools/sync.sh all
```

Build the local Java runner image:

```bash
./scripts/dev/build.sh
```

The local Docker image is built from `docker/java-runner/`. By default it uses:

```dotenv
JAVA_BASE_IMAGE=eclipse-temurin:21-jre
```

If Docker Hub access is unreliable, import or mirror that base image and change `JAVA_BASE_IMAGE` in `.env`.

Run the full first-time bootstrap flow:

```bash
./scripts/dev/bootstrap.sh
```

This fetches artifacts, builds the local image, syncs runtime files, and runs diagnostics.

## Start Core Services

```bash
./scripts/dev/up.sh
```

Starts:

```text
velocity
lobby
survival
creative
```

## Survival BlueMap

The survival server runs BlueMap as a server-side Fabric mod. It renders a
shared browser map from the server world; players do not need a client map mod
to view it.

BlueMap is exposed on localhost only by default:

```text
127.0.0.1:${SURVIVAL_BLUEMAP_PORT:-8100} -> survival:8100
```

After fetching and syncing artifacts, start or restart the survival service:

```bash
./scripts/tools/fetch.sh
./scripts/tools/sync.sh survival
docker compose --env-file .env -f compose.yml up -d survival
```

Open the local map:

```text
http://127.0.0.1:8100/
```

Use a reverse proxy or tunnel if the map should be reachable by players outside
the host. Avoid publishing BlueMap directly unless the intended audience and
firewall rules are clear. The first render can use noticeable CPU and disk I/O;
the default config keeps BlueMap rendering conservative.

## Large Schematic Builds

Lobby and creative are tuned for trusted schematic/Litematica building:

- Velocity read timeout is longer than default so a slow backend tick is less
  likely to disconnect the player immediately.
- Lobby Paper packet limiting drops excess build packets instead of kicking the
  player, with a higher packet-rate ceiling for bursty schematic placement.
- Lobby and creative keep the watchdog enabled but allow a longer single tick
  before forcing a restart.

For very large structures, prefer server-side WorldEdit on creative instead of
client-side per-block placement. Client-side paste still sends many individual
block placement packets and can stall the server if the paste rate is too high.

## Optional Services

Start the survival mirror:

```bash
docker compose --profile test up -d mirror
```

Start the featured slot:

```bash
docker compose --profile featured up -d featured
```

## Logs

```bash
./scripts/utils/diagnose.sh
```

```bash
docker compose logs -f velocity
docker compose logs -f lobby
docker compose logs -f survival
```

## Backups

```bash
./scripts/tools/backup.sh survival
./scripts/tools/backup.sh lobby
./scripts/tools/backup.sh creative
./scripts/tools/backup.sh featured
```

Run a lobby backup after changing the lobby island, portal frames, labels, or
spawn behavior:

```bash
./scripts/tools/backup.sh lobby
```

Backups normalize runtime file ownership before archiving, because Paper writes
world data as root inside the container.

## Lobby Portals

Rebuild lobby portal blocks and labels from the YAML definitions in
`servers/lobby/config/plugins/AdvancedPortals/portals/`:

```bash
./scripts/tools/lobby-portals.sh
```

The script is data-driven. To add or move a portal, update the portal YAML,
then rerun the script.

## Restore

Restore a server from a backup:

```bash
./scripts/tools/restore.sh creative /mnt/d/Backups/minecraft/creative/2026-06-02_030000.tar.gz
```

Restore mirror from the latest survival backup:

```bash
./scripts/tools/mirror.sh
```
