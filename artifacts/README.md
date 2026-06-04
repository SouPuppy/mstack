# Local Server Artifacts

This directory holds server jars, plugin jars, and mod jars.

These files are intentionally local artifacts, not Docker image magic and not auto-downloaded by the Compose stack.

Expected layout:

```text
artifacts/
  velocity/
    server.jar

  lobby/
    server.jar
    plugins/
      *.jar

  survival/
    server.jar
    mods/
      *.jar

  mirror/
    server.jar
    mods/
      *.jar

  creative/
    server.jar
    mods/
      *.jar

  featured/
    server.jar
    plugins/
      *.jar
```

`scripts/tools/sync.sh` copies these artifacts into `runtime/data/<server>/`.

Use these server jar types:

- `velocity/server.jar`: Velocity proxy jar.
- `lobby/server.jar`: Paper server jar.
- `survival/server.jar`: Fabric server launcher jar.
- `mirror/server.jar`: Fabric server launcher jar.
- `creative/server.jar`: Fabric server launcher jar.
- `featured/server.jar`: Paper or Folia server jar.
