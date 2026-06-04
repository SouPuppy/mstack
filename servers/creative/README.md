# Creative

The creative server is a Fabric backend for building, redstone testing,
WorldEdit, and Syncmatica/Litematica workflows.

The "创世神" tool on this server is the Fabric build of WorldEdit. Do not
install Bukkit/Paper WorldEdit, WorldGuard, or plot plugins here.

Runtime:

- Fabric
- FabricProxy-Lite for Velocity forwarding
- Syncmatica and Servux for Litematica ecosystem support
- Fabric WorldEdit

Access:

- `gamemode=creative` and `force-gamemode=true` keep players in creative mode
  when they join this backend.
- Fabric WorldEdit is configured with `use-in-creative=true`, so creative
  players can use WorldEdit without vanilla OP.
- OP is still only for vanilla/admin commands; it is not the WorldEdit access
  path for normal creative building.

Dimension policy:

- Overworld enabled as a void/skyblock creative world.
- Nether enabled as a void/skyblock creative world.
- End enabled as a void/skyblock creative world.

Do not disable Nether or End here. Void generation is controlled by:

```text
config/world/datapacks/creative_void_dimensions/
```

The world template should keep:

```text
allow-nether=true
```

Old Paper files such as `bukkit.yml`, `paper-global.yml`, and
`paper-world-defaults.yml` are migration leftovers if they still exist under
`runtime/data/creative`. Fabric ignores them.

Place the Fabric server launcher jar at:

```text
artifacts/creative/server.jar
```

Place Fabric mod jars at:

```text
artifacts/creative/mods/
```
