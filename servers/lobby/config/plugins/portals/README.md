# Lobby Portal Layout

The lobby uses AdvancedPortals. Portal definitions are stored in:

```text
plugins/AdvancedPortals/portals/
```

Configured portal regions in the lobby world:

```text
portal_survival -> survival
portal_creative -> creative
portal_featured -> featured
portal_mirror   -> mirror
```

The physical portals are obsidian frames with `NETHER_PORTAL` trigger blocks:

```text
portal_survival  x=-8..-6, y=65..67, z=-12
portal_creative  x= 6.. 8, y=65..67, z=-12
portal_mirror    x=-8..-6, y=65..67, z= 12
portal_featured  x= 6.. 8, y=65..67, z= 12
```

Each portal uses the AdvancedPortals `bungee:<server>` tag. Velocity must keep
`bungee-plugin-message-channel = true`.

To rebuild the physical portal frames, labels, and runtime portal config after
blocks are broken:

```bash
./scripts/tools/lobby-portals.sh
```
