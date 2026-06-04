# Commands

This page keeps player-facing commands separate from admin-only commands.

Current permission model:

- Proxy commands run on Velocity and can be used from any backend server.
- Vanilla admin commands require server OP level 4 unless a plugin grants the same permission.
- LuckPerms is installed on `lobby`, but the current admin path is still OP/RCON unless a LuckPerms group is explicitly created.
- Fabric WorldEdit access on `creative` and `mirror` is gated by creative mode,
  not by OP. OP still controls vanilla/admin commands.
- `mirror` is a test copy of `survival`; it should be refreshed from survival backups instead of treated as a second permanent survival server.

## About `/god`

`/god` is not available right now.

The network does not currently install EssentialsX or another plugin that provides a `/god` command. For temporary admin invulnerability, use vanilla effects:

```mcfunction
/effect give <player> minecraft:resistance 999999 255 true
/effect give <player> minecraft:regeneration 999999 255 true
```

Turn it off with:

```mcfunction
/effect clear <player>
```

If EssentialsX is added later, `/god [player]` can be documented here as an EssentialsX command. Do not assume it exists until the plugin is installed on the target Paper server.

## Players

These are the commands normal players should know.

| Command | Where | Purpose |
| --- | --- | --- |
| `/server lobby` | Anywhere | Go to the lobby. |
| `/server survival` | Anywhere | Go to technical survival. |
| `/server creative` | Anywhere | Go to the creative server. |
| `/server mirror` | Anywhere | Go to the survival mirror when `mirror` is running. |
| `/server featured` | Anywhere | Go to the featured slot when `featured` is running. |
| `/channel global` | Anywhere | Send chat to players across the whole Velocity network. |
| `/channel local` | Anywhere | Send chat only to players on the same backend server. |
| `/help` | Backend servers | Show commands available on the current backend server. Output depends on server and permissions. |

Syncmatica/Litematica features on `survival`, `creative`, and `mirror` require
client-side Litematica, MaLiLib, and Syncmatica. Players without those client
mods can still join normally, but they cannot use placement sharing or related
projection workflows.

Lobby portals are also player-facing. They are not commands: walk into the portal in `lobby`.

| Portal | Target |
| --- | --- |
| `Survival` | `survival` |
| `Creative` | `creative` |
| `Mirror` | `mirror` |
| `Featured` | `featured`, when enabled |

## Admins: In-Game

These commands are for OPs/admins only. Run them in-game or through RCON.

### Network

| Command | Where | Purpose |
| --- | --- | --- |
| `/server <server>` | Anywhere | Move yourself to another backend server. |
| `/channel global` | Anywhere | Switch your chat to global. |
| `/channel local` | Anywhere | Switch your chat to local. |

### Vanilla Admin

| Command | Where | Purpose |
| --- | --- | --- |
| `/op <player>` | Console/RCON/backend | Grant vanilla OP on the current backend server. |
| `/deop <player>` | Console/RCON/backend | Remove vanilla OP on the current backend server. |
| `/gamemode creative <player>` | Backend | Put a player in creative mode. |
| `/gamemode survival <player>` | Backend | Put a player in survival mode. |
| `/gamemode spectator <player>` | Backend | Put a player in spectator mode. |
| `/tp <target> <destination>` | Backend | Teleport one player/entity to another. |
| `/tp <target> <x> <y> <z>` | Backend | Teleport to coordinates. |
| `/give <player> <item> [count]` | Backend | Give items. |
| `/effect give <player> <effect> [seconds] [amplifier] [hideParticles]` | Backend | Apply potion effects. Use this for the current `/god` workaround. |
| `/effect clear <player>` | Backend | Clear potion effects. |
| `/difficulty peaceful\|easy\|normal\|hard` | Backend | Change difficulty for the current backend server. |
| `/gamerule <rule> <value>` | Backend | Change gamerules for the current backend/world. |
| `/gamerule keepInventory true` | Survival | Keep player inventory after death. This is the intended survival policy. |
| `/time set day` | Backend | Set time to day. |
| `/weather clear` | Backend | Clear weather. |
| `/kick <player> [reason]` | Backend | Kick a player from the current backend. |
| `/ban <player> [reason]` | Backend | Ban a player on the current backend. |
| `/pardon <player>` | Backend | Unban a player on the current backend. |
| `/whitelist on` / `/whitelist off` | Backend | Toggle whitelist mode on the current backend. Current project policy is blacklist mode unless changed. |
| `/whitelist add <player>` / `/whitelist remove <player>` | Backend | Edit the backend whitelist if whitelist mode is enabled. |
| `/save-all flush` | Backend | Flush world data to disk before maintenance. |

Survival creeper/TNT policy:

- TNT block damage stays enabled.
- Creeper block damage is handled by the Fabric mod `creeper-no-break-blocks`.
- Do not use `/gamerule mobGriefing false` as the default creeper fix; it has
  broad side effects on mob behavior.
- Do not use `/carpet explosionNoBlockDamage true` for survival; it prevents
  TNT from damaging blocks too.

### Lobby Portals

Portal layout is source-controlled under:

```text
servers/lobby/config/plugins/AdvancedPortals/portals/
```

Prefer the project script for rebuilding portal blocks and labels:

```bash
./scripts/setups/generate-portals.sh
```

Useful in-game/RCON command:

```mcfunction
/portal reload
```

Run a lobby backup after changing portal blocks, labels, or the lobby map:

```bash
./scripts/tools/backup.sh lobby
```

### Creative: WorldEdit

Fabric WorldEdit is installed on `creative`. Players are forced into creative
mode when they join this backend, so WorldEdit is available to creative players
without OP.

| Command | Purpose |
| --- | --- |
| `//wand` | Get the WorldEdit selection wand. |
| `//pos1` / `//pos2` | Set selection positions from your current position. |
| `//set <block>` | Fill the selected area. |
| `//replace <from> <to>` | Replace blocks in the selected area. |
| `//undo` | Undo the last WorldEdit operation. |
| `//redo` | Redo an undone operation. |
| `//copy` | Copy the selected area. |
| `//paste` | Paste the copied clipboard. |
| `//schem save <name>` | Save a schematic. |
| `//schem load <name>` | Load a schematic. |
| `//schem list` | List available schematics. |

WorldEdit can damage a world quickly. Take a backup before large edits:

```bash
./scripts/tools/backup.sh creative
```

### Mirror: WorldEdit

Fabric WorldEdit is installed on `mirror` for test edits only. `mirror` starts
players in survival mode, so a non-OP survival-mode player should not be able
to use WorldEdit. After an admin switches that player to creative mode,
WorldEdit commands such as `//wand` and `//schem list` are available without
granting OP.

Use vanilla admin commands to switch modes:

```mcfunction
/gamemode creative <player>
/gamemode survival <player>
```

Take a mirror backup before large test edits:

```bash
./scripts/tools/backup.sh mirror
```

### LuckPerms

LuckPerms is installed on `lobby`.

Use LuckPerms when you want permission groups instead of raw OP.

| Command | Purpose |
| --- | --- |
| `/lp editor` | Open the web editor for the current server's LuckPerms data. |
| `/lp user <player> info` | Show a player's permissions. |
| `/lp user <player> permission set <node> true` | Grant one permission node. |
| `/lp user <player> permission unset <node>` | Remove one permission node. |
| `/lp group <group> permission set <node> true` | Grant one permission node to a group. |
| `/lp user <player> parent add <group>` | Add a player to a group. |
| `/lp user <player> parent remove <group>` | Remove a player from a group. |

Only create an all-powerful admin group intentionally:

```mcfunction
/lp creategroup admin
/lp group admin permission set * true
/lp user <player> parent add admin
```

## Admins: Shell Scripts

Run these from `/srv/minecraft`.

### Diagnostics

```bash
./scripts/utils/diagnose.sh --no-color
./scripts/utils/diagnose.sh --verbose --no-color
```

### Sync Config

After editing `servers/<server>/config`, sync it into runtime:

```bash
./scripts/tools/sync.sh <server>
./scripts/tools/sync.sh all
```

Examples:

```bash
./scripts/tools/sync.sh lobby
./scripts/tools/sync.sh velocity
```

Restart a service after config changes that require restart:

```bash
docker compose --env-file .env -f compose.yml restart <server>
```

### RCON

Use the shared helper from a shell:

```bash
bash -lc 'source scripts/_lib/common.sh; load_env; rcon lobby list'
bash -lc 'source scripts/_lib/common.sh; load_env; rcon creative "say hello"'
```

Known RCON server names:

```text
lobby
survival
mirror
creative
featured
```

### Backups

```bash
./scripts/tools/backup.sh survival
./scripts/tools/backup.sh lobby
./scripts/tools/backup.sh creative
./scripts/tools/backup.sh mirror
./scripts/tools/backup.sh featured
```

`backup.sh` creates a timestamped archive in `BACKUP_ROOT` and updates:

```text
metadata/latest-<server>.txt
```

### Mirror

Refresh `mirror` from the latest `survival` backup:

```bash
./scripts/tools/backup.sh survival
./scripts/tools/mirror.sh
```

Start or stop mirror:

```bash
docker compose --env-file .env -f compose.yml --profile test up -d mirror
docker compose --env-file .env -f compose.yml --profile test stop mirror
```

### Featured

Rotate the featured world from a directory or backup archive:

```bash
./scripts/tools/feature.sh <world-directory-or-backup.tar.gz>
```

Start or stop featured:

```bash
docker compose --env-file .env -f compose.yml --profile featured up -d featured
docker compose --env-file .env -f compose.yml --profile featured stop featured
```

### Logs

```bash
docker compose --env-file .env -f compose.yml logs -f velocity
docker compose --env-file .env -f compose.yml logs -f lobby
docker compose --env-file .env -f compose.yml logs -f survival
docker compose --env-file .env -f compose.yml logs -f mirror
docker compose --env-file .env -f compose.yml logs -f creative
```
