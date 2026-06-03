# Network Chat And TAB

Velocity owns cross-server chat and the proxy TAB list.

## Chat

`channel-chat` is a small local Velocity plugin built by this project.

Commands:

```text
/channel global
/channel local
```

Default mode is `global`.

Chat formats:

```text
[Global][server] player: message
[Local][server] player: message
```

Rebuild the local plugin jar:

```bash
./scripts/tools/build-channel-chat.sh
```

The built jar is stored at:

```text
artifacts/velocity/plugins/channel-chat-1.0.0.jar
```

## TAB

Velocitab runs on Velocity and shows all players across backend servers.

Current behavior:

- All server groups are visible network-wide.
- Player names are prefixed with their server group.
- Groups are ordered as lobby, survival, creative, mirror, featured, default.

Persistent config:

```text
servers/velocity/config/plugins/velocitab/config.yml
servers/velocity/config/plugins/velocitab/tab_groups.yml
```

Runtime config is synced into:

```text
runtime/data/velocity/plugins/velocitab/
```

## Operations

Fetch/download proxy plugins and keep local jars:

```bash
./scripts/tools/fetch.sh
```

Sync and restart Velocity:

```bash
./scripts/dev/sync.sh velocity
docker compose --env-file .env -f compose.yml restart velocity
```

BungeeTabListPlus was not used because it is a BungeeCord plugin and is not a
good direct fit for this Velocity stack. HuskChat was not used because its
public Modrinth releases do not target Minecraft 1.21.1.
