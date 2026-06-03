# Branding

The public Velocity entry point is branded as `Soupup's Fantasy`.

Runtime branding is controlled by `.env`:

```dotenv
SERVER_BRAND_NAME="Soupup's Fantasy"
SERVER_BRAND_TAGLINE="A quiet fantasy network"
SERVER_BRAND_PRIMARY="#d7b56d"
SERVER_BRAND_MUTED="#9ca3af"
SERVER_BRAND_MAX_PLAYERS=20
SERVER_BRAND_ICON=logo
```

These values render into Velocity, MiniMOTD, and Velocitab configs during sync.

The server list icon source of truth is MiniMOTD's persistent Velocity config:

```text
servers/velocity/config/plugins/minimotd-velocity/icons/logo.png
```

Apply changes:

```bash
./scripts/tools/fetch.sh
./scripts/dev/sync.sh velocity
docker compose --env-file .env -f compose.yml restart velocity
```
