# Persistence Policy

This stack separates reproducible configuration from live world state.

## Source Of Truth

Keep fixed gameplay and routing configuration in this project:

```text
servers/<server>/config/
servers/<server>/plugins.txt
servers/<server>/mods.txt
scripts/
compose.yml
.env.example
```

These files define server behavior, plugin and mod selection, Velocity routing,
Paper/Fabric settings, lobby portal definitions, and operational scripts.

Do not hand-maintain these files under `runtime/data` as the source of truth.
If runtime config is changed during an emergency, copy the intended change back
to `servers/<server>/config` and run `./scripts/tools/sync.sh <server>`.

## Live State

Keep live world state out of Git:

```text
runtime/data/<server>/world*
runtime/data/<server>/playerdata
runtime/data/<server>/plugins/* database files
runtime/logs
runtime/tmp
```

This data is persisted by filesystem storage and external backups, not by Git.

## Server Classes

Stable service names and fixed gameplay configuration:

```text
velocity
lobby
survival
creative
mirror
```

`featured` is the rotating slot. Keep its current configuration reviewable, but
expect its gameplay, plugins, and world backup history to change more often.

`creative` keeps all three dimensions enabled, but each dimension is generated
as void/skyblock using:

```text
servers/creative/config/world/datapacks/creative_void_dimensions/
```

`lobby` keeps only the overworld enabled. Its central hub map is backed up as
live state.

## Lobby Exception

The lobby map is special because it is the central navigation hub.

Lobby source-of-truth configuration:

```text
servers/lobby/config/plugins/AdvancedPortals/
servers/lobby/config/world/datapacks/lobby_center_spawn/
servers/lobby/config/ops.json
servers/lobby/config/server.properties.template
```

Lobby live state that must be backed up after layout changes:

```text
runtime/data/lobby/world
runtime/data/lobby/plugins/AdvancedPortals
```

If portal blocks, labels, or trigger blocks are broken, rebuild them from the
portal YAML definitions:

```bash
./scripts/tools/lobby-portals.sh
```

After changing the lobby map or portal layout, create a lobby backup:

```bash
./scripts/tools/backup.sh lobby
```

## Backup Root

Backups live outside the project:

```text
/mnt/d/Backups/minecraft/<server>/*.tar.gz
/mnt/d/Backups/minecraft/metadata/latest-<server>.txt
```

`diagnose.sh` reports backup counts, total size, and the latest backup.
