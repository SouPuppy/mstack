# Channel Chat

Small Velocity plugin for the network chat mode command:

```text
/channel global
/channel local
```

Default mode is `global`.

The command arguments stay English-only:

```text
global
local
```

Player-facing messages are localized from:

```text
i18n/channel-chat/
```

For English clients, the plugin formats proxy-routed chat as:

```text
[Global][server] player: message
[Local][server] player: message
```

For Chinese clients, the same chat is rendered with localized labels:

```text
[全服][生存] player: message
[本服][生存] player: message
```

Build the jar into `artifacts/velocity/plugins/`:

```bash
./scripts/setups/cross-channel-chat.sh
```
