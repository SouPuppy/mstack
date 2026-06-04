# Featured

`featured` is the rotating limited-time gameplay slot.

Use this for temporary or selected gameplay that should not become a permanent server yet.

The public backend service name stays `featured`, but the runtime can point at
a named profile such as `featured-voyage`.

Switch the active profile with:

```bash
./scripts/tools/featured.sh switch voyage
```

Use `--no-start` when staging or changing the pointer without starting the
container:

```bash
./scripts/tools/featured.sh switch voyage --no-start
```

Default runtime:

- Paper

Optional runtime:

- Folia, only after confirming the selected plugins are compatible.

Place the selected Paper or Folia jar at:

```text
artifacts/featured/server.jar
```

Place selected plugin jars at:

```text
artifacts/featured/plugins/
```

Named profiles follow the same convention:

```text
servers/featured-<name>/
artifacts/featured-<name>/
runtime/data/featured-<name>/
```

`runtime/data/featured` is the active pointer used by Docker Compose.
