# Survival

The survival server is the technical survival backend.

Runtime:

- Fabric
- Carpet
- Carpet Extra
- Creeper no Break Blocks
- Distant Horizons server-side support for optional client LOD
- Fabric/Quilt Chunk Pregenerator for on-demand terrain warmup
- Syncmatica and Servux for Litematica ecosystem support
- Velocity forwarding through FabricProxy-Lite

Do not install Bukkit or Paper plugins here.

Client policy:

- Players without the Distant Horizons client mod should still be able to join
  normally.
- Players with the Distant Horizons client mod can receive server-supported
  distant LOD terrain after the server is configured and pregenerated.

Gameplay policy:

- Death keeps inventory through `keepInventory=true`.
- TNT keeps vanilla block damage for technical gameplay.
- Creeper explosions should not destroy blocks; this is handled by the Fabric
  mod `creeper-no-break-blocks`, not by disabling all explosion damage.
- Do not use `mobGriefing=false` as the creeper fix unless you intentionally
  want to disable broader mob interactions such as villager farming and
  enderman block pickup.
- Do not use Carpet `explosionNoBlockDamage=true` for this policy because it
  also disables TNT block damage.

Place the Fabric server launcher jar at:

```text
artifacts/survival/server.jar
```

Place Fabric mod jars at:

```text
artifacts/survival/mods/
```
