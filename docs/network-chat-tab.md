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

Command arguments remain English-only: `global` and `local`.

`channel-chat` reads translation files from:

```text
i18n/channel-chat/
```

Chat labels are localized per receiving player's Minecraft client language.
English clients see:

```text
[Global][server] player: message
[Local][server] player: message
```

Chinese clients receive the same chat with localized labels from
`i18n/channel-chat/zh_CN.properties`.

This is the only surface in the current stack that is actually per-player
locale aware.

Rebuild the local plugin jar:

```bash
./scripts/setups/cross-channel-chat.sh
```

The built jar is stored at:

```text
artifacts/velocity/plugins/channel-chat-1.0.0.jar
```

## TAB

Velocitab runs on Velocity and shows all players across backend servers.

Current behavior:

- All server groups are visible network-wide.
- Player names are prefixed with static server group labels.
- Groups are ordered as lobby, survival, creative, mirror, featured, default.
- Velocitab config is static and not per-player locale aware.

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
