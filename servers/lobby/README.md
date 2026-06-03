# Lobby

The lobby is a Paper server used as a small sky-island portal hub.

Responsibilities:

- Spawn players in the lobby world.
- Provide portal regions to other servers.
- Keep basic lobby permissions and protections.
- Avoid storing backend gameplay configuration.
- Keep only the overworld enabled. Nether and End stay disabled for lobby.

Players should return here from any server with `/lobby`.

Place the Paper jar at:

```text
artifacts/lobby/server.jar
```

Place lobby plugin jars at:

```text
artifacts/lobby/plugins/
```
