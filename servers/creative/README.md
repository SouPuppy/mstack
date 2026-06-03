# Creative

The creative server is a Paper backend for building, redstone testing, WorldEdit, and schematics workflows.

It can use Bukkit and Paper plugins freely because it is not the technical survival backend.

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
bukkit.yml -> settings.allow-end=true
```

Place the Paper jar at:

```text
artifacts/creative/server.jar
```

Place creative plugin jars at:

```text
artifacts/creative/plugins/
```
