# Lobby Portals

The lobby is a small Paper server that contains the central sky-island hub.

Portal definitions are stored as AdvancedPortals YAML:

```text
servers/lobby/config/plugins/AdvancedPortals/portals/*.yaml
```

The current layout has four portal regions:

| Portal | Target | Player label |
| --- | --- | --- |
| `portal_survival` | `survival` | Survival |
| `portal_creative` | `creative` | Creative |
| `portal_featured` | `featured` | Featured World |
| `portal_mirror` | `mirror` | Mirror |

Portal behavior:

- Enter the portal region.
- Trigger on `NETHER_PORTAL` blocks.
- Transfer to the configured Velocity backend through `bungee:<server>`.
- Show the configured AdvancedPortals message.
- Fail at Velocity if the target server is offline.

Rebuild physical portal frames and labels from the YAML definitions:

```bash
./scripts/setups/generate-portals.sh
```

The return path is handled by Velocity:

```text
/lobby
```

Do not implement separate `/lobby` commands on every backend unless the Velocity command plugin is replaced.
