# Velocity

Velocity is the only public entry point.

Responsibilities:

- Accept player connections.
- Route players to backend servers.
- Provide the global `/lobby` command through a Velocity plugin.
- Use modern forwarding.

It should not contain backend gameplay configuration.

Place the Velocity jar at:

```text
artifacts/velocity/server.jar
```
