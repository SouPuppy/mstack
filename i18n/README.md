# i18n

Source-of-truth text for player-visible localization.

## Dynamic locale

`channel-chat` is a custom Velocity plugin and can read each player's Minecraft
client locale after they connect. Its translation files live in:

```text
i18n/channel-chat/
```

The plugin currently supports:

```text
en_US
zh_CN
```

Run this after editing those files:

```bash
./scripts/setups/cross-channel-chat.sh
./scripts/dev/sync.sh velocity
docker compose --env-file .env -f compose.yml restart velocity
```

## Other surfaces

Everything else in the current stack is still single-language config until a
locale-aware renderer exists for it.
