# Featured Worlds

`featured` is the rotating gameplay slot.

Use it for:

- Limited-time events.
- Temporary adventure maps.
- Small game modes.
- Seasonal worlds.
- Experiments that should not become core servers yet.

Do not create a new Velocity server name for every temporary mode.

## Profiles

Keep the Velocity backend name as `featured`. Store each selectable mode as a
named profile:

```text
servers/featured-<name>/
artifacts/featured-<name>/
runtime/data/featured-<name>/
```

The active runtime directory is a pointer:

```text
runtime/data/featured -> runtime/data/featured-<name>
```

Show the active profile:

```bash
./scripts/tools/featured.sh active
```

List available profiles:

```bash
./scripts/tools/featured.sh list
```

Switch the slot to a profile:

```bash
./scripts/tools/featured.sh switch <name>
```

For staging without starting the container:

```bash
./scripts/tools/featured.sh switch <name> --no-start
```

Script-based modded servers can place this file in their profile config:

```text
servers/featured-<name>/config/.server-start-script
```

The file should contain the start script path relative to `/data`, for example:

```text
run.sh
```

If a featured world becomes permanent, promote it only after it has:

- A stable player base.
- Long-term configuration needs.
- Its own backup policy.
- A reason to have its own lobby portal.
