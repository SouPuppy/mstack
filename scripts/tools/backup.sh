#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

server="${1:-survival}"
is_backup_server "$server" || die "server is not backup-managed: $server"

load_env
ensure_runtime_dirs
ensure_backup_dirs

source_dir="$PROJECT_ROOT/runtime/data/$server"
[[ -d "$source_dir" ]] || die "missing data directory: $source_dir"

timestamp="$(timestamp)"
target="$(unique_backup_path "$server" "$timestamp")"
tmp_target="$target.tmp"
latest_file="$BACKUP_ROOT/metadata/latest-$server.txt"
rcon_locked=0

cleanup() {
  rm -f "$tmp_target"
  if [[ "$rcon_locked" -eq 1 ]]; then
    rcon "$server" save-on >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

if service_is_running "$server"; then
  rcon "$server" save-off >/dev/null || die "rcon save-off failed for $server"
  rcon_locked=1
  rcon "$server" save-all flush >/dev/null || die "rcon save-all flush failed for $server"
  compose exec -T "$server" chown -R "$(id -u):$(id -g)" /data >/dev/null \
    || die "failed to normalize runtime ownership for $server"
else
  warn "$server is not running; creating an offline filesystem backup"
fi

tar \
  --exclude="$server/plugins/spark/tmp-client" \
  -C "$PROJECT_ROOT/runtime/data" \
  -czf "$tmp_target" \
  "$server"
mv "$tmp_target" "$target"
printf "%s\n" "$target" | write_file_if_changed "$latest_file"

if [[ "${BACKUP_RETENTION_DAYS}" =~ ^[0-9]+$ ]]; then
  find "$BACKUP_ROOT/$server" -type f -name '*.tar.gz' -mtime +"$BACKUP_RETENTION_DAYS" -delete
fi

echo "backup created: $target"
