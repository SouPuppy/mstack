# Runtime Data

This directory is for local runtime data.

Expected generated directories:

```text
runtime/data/<server>
runtime/logs
runtime/tmp
```

Do not commit world data, player data, logs, or temporary restore archives.

Runtime data is still persistent local state. It is not disposable unless a
restore or reset script explicitly replaces it.

The lobby world is the central hub map and must be backed up after portal or
layout changes:

```bash
./scripts/tools/backup.sh lobby
```
