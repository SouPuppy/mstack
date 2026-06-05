# Minecraft Velocity Docker Stack

This project is a portable Docker Compose stack for a small multi-server Minecraft network.

The design keeps the core gameplay servers stable and uses one rotating server slot for temporary or featured gameplay.
The Compose stack builds a small local Java runner image and runs local server jars from `artifacts/`.

```text
Velocity
  -> lobby      Paper, sky-island lobby with portals
  -> survival   Fabric, technical survival
  -> mirror     Fabric, test mirror restored from survival backups
  -> creative   Fabric, creative building, Syncmatica, and WorldEdit
  -> featured   Paper/Folia, rotating limited-time gameplay
```

## Goals

- Keep Velocity as the only public entry point.
- Keep each Minecraft instance independent.
- Keep configuration templates in this project.
- Keep world data and player data out of Git.
- Store backups outside the project at `/mnt/d/Backups/minecraft`.
- Allow players to return to the lobby from any server with `/lobby`.
- Use lobby portals as the main navigation experience.

## Layout

```text
/srv/minecraft
  compose.yml
  .env.example
  .gitignore

  docker/
    java-runner/

  artifacts/
    velocity/
    lobby/
    survival/
    mirror/
    creative/
    featured/

  servers/
    velocity/
    lobby/
    survival/
    mirror/
    creative/
    featured/

  runtime/
    data/
    logs/
    tmp/

  scripts/
    _lib/
      common.sh
    dev/
      bootstrap.sh
      build.sh
      up.sh
      down.sh
    utils/
      diagnose.sh
    tools/
      fetch.sh
      sync.sh
      backup.sh
      restore.sh
      mirror.sh
      feature.sh

  docs/
    architecture.md
    operations.md
    persistence.md
    monitoring.md
    branding.md
    lobby-portals.md
    network-chat-tab.md
    featured-worlds.md
```

External backup root:

```text
/mnt/d/Backups/minecraft
```

## First Run

Create the environment file:

```bash
cp .env.example .env
```

Edit `.env` and set at least:

```dotenv
VELOCITY_FORWARDING_SECRET=replace-with-a-long-random-secret
VELOCITY_VERSION=3.4.0-SNAPSHOT
VELOCITY_ONLINE_MODE=false
VELOCITY_FORCE_KEY_AUTHENTICATION=false
RCON_PASSWORD=replace-with-a-long-random-password
```

Create the external backup directory:

```bash
mkdir -p /mnt/d/Backups/minecraft
```

Place local server jars and plugin/mod jars:

```text
artifacts/velocity/server.jar
artifacts/lobby/server.jar
artifacts/survival/server.jar
artifacts/creative/server.jar
```

Or fetch the default artifacts:

```bash
./scripts/tools/fetch.sh
./scripts/tools/sync.sh all
```

Or run the full bootstrap flow:

```bash
./scripts/dev/bootstrap.sh
```

Optional servers use:

```text
artifacts/mirror/server.jar
artifacts/featured/server.jar
```

Plugin and mod jars go under:

```text
artifacts/lobby/plugins/
artifacts/survival/mods/
artifacts/mirror/mods/
artifacts/creative/mods/
artifacts/featured/plugins/
```

Validate the scaffold:

```bash
./scripts/utils/diagnose.sh
```

Build the local Java runner image:

```bash
./scripts/dev/build.sh
```

Start the core network:

```bash
./scripts/dev/up.sh
```

These operation scripts are safe to rerun. Fetch skips existing artifacts, sync only updates changed files, and restore-style tools validate sources before replacing runtime data.

The core network starts:

```text
velocity
lobby
survival
creative
prometheus
```

Optional servers are started separately:

```bash
docker compose --profile test up -d mirror
docker compose --profile featured up -d featured
```

Prometheus is local-only on `127.0.0.1:9090` by default. Use it as the
Prometheus data source from your existing Grafana. See `docs/monitoring.md`.

## Navigation

Players connect to Velocity on port `25565`.

Velocity sends players to `lobby` by default. The lobby is intended to be a small sky island with portal regions:

```text
portal_survival -> survival
portal_creative -> creative
portal_featured -> featured
portal_mirror   -> mirror
```

Players return from any backend with:

```text
/lobby
```

That command should be handled at the Velocity layer, so it works from Fabric, Paper, and Folia backends.

Network chat is handled at the Velocity layer:

```text
/channel global
/channel local
```

The Velocity TAB list is handled by Velocitab and shows players across backend servers with server labels.

Server list branding is controlled by `.env` values such as
`SERVER_BRAND_NAME`, `SERVER_BRAND_TAGLINE`, and `SERVER_BRAND_ICON`. See
`docs/branding.md`.

## Backups

Backups are stored outside the project:

```text
/mnt/d/Backups/minecraft
```

Run a backup:

```bash
./scripts/tools/backup.sh survival
./scripts/tools/backup.sh lobby
./scripts/tools/backup.sh creative
./scripts/tools/backup.sh featured
```

Restore `mirror` from the latest `survival` backup:

```bash
./scripts/tools/mirror.sh
```

Restore `mirror` from a specific backup:

```bash
./scripts/tools/mirror.sh /mnt/d/Backups/minecraft/survival/2026-06-02_030000.tar.gz
```

## Migration

To migrate to another machine:

1. Install Docker and Docker Compose.
2. Copy this project directory.
3. Copy `.env`.
4. Copy `runtime/data/`, or restore data from `/mnt/d/Backups/minecraft`.
5. Mount or copy `/mnt/d/Backups/minecraft`.
6. Run `./scripts/utils/diagnose.sh`.
7. Run `./scripts/dev/up.sh`.

## Notes

- Do not expose backend server ports publicly.
- Do not commit `.env`.
- Do not commit `runtime/data`.
- Do not commit `.jar` files under `artifacts`.
- Do not store backups inside `/srv/minecraft`.
- Keep fixed gameplay configuration in `servers/`; keep live maps in backups.
- Treat the lobby map as persistent hub state and back it up after layout changes.
- Keep `featured` as the rotating slot. Do not create a new Velocity server name for every temporary game mode.
