# Lobby Portals

The lobby is a small Paper server that should contain a hand-built sky island.

The intended first version has four portal regions:

| Portal | Target | Player label |
| --- | --- | --- |
| `portal_survival` | `survival` | Survival |
| `portal_creative` | `creative` | Creative |
| `portal_featured` | `featured` | Featured World |
| `portal_mirror` | `mirror` | Mirror |

Portal behavior:

- Enter the portal region.
- Wait 2 to 3 seconds.
- Leave the region to cancel.
- Transfer to the target server if it is online.
- Show a maintenance message if the target is offline.

The return path is handled by Velocity:

```text
/lobby
```

Do not implement separate `/lobby` commands on every backend unless the Velocity command plugin is replaced.
