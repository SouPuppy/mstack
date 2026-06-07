# Mirror

`mirror` is a test server restored from `survival` backups.

Use it for:

- Testing technical builds.
- Testing Minecraft updates.
- Testing Carpet rules.
- Practicing restore procedures.

It should not be treated as a second permanent survival server.

`mirror` reuses the survival Fabric mod and plugin set directly. Keep the
survival artifacts current if you want mirror to match production behavior.

`mirror` now runs in creative mode by default. Operator status still needs an
explicit ops list or a manual `op` command.

Place the Fabric server launcher jar at:

```text
artifacts/mirror/server.jar
```

Mirror uses the survival artifacts directly. Keep the survival artifacts current
if you want mirror to match production behavior.

