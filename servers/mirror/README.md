# Mirror

`mirror` is a test server restored from `survival` backups.

Use it for:

- Testing technical builds.
- Testing Minecraft updates.
- Testing Carpet rules.
- Practicing restore procedures.

It should not be treated as a second permanent survival server.

`mirror` has its own `mods.txt`. It stays aligned with the survival Fabric mod
set, including Syncmatica and Servux, and adds Fabric WorldEdit for
test/creative-mode editing.

WorldEdit is configured with `use-in-creative=true`. `mirror` remains a
survival-mode backend by default, so WorldEdit is only available to players who
have been explicitly placed in creative mode. Survival itself must not install
WorldEdit.

Place the Fabric server launcher jar at:

```text
artifacts/mirror/server.jar
```

Place Fabric mod jars at:

```text
artifacts/mirror/mods/
```
