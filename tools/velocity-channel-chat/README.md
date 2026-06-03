# Channel Chat

Small Velocity plugin for the network chat mode command:

```text
/channel global
/channel local
```

Default mode is `global`. The plugin formats proxy-routed chat as:

```text
[Global][server] player: message
[Local][server] player: message
```

Build the jar into `artifacts/velocity/plugins/`:

```bash
./scripts/tools/build-channel-chat.sh
```
