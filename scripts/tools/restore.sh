#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

server="${1:-}"
backup="${2:-}"

[[ -n "$server" ]] || die "usage: $0 <server> <backup.tar.gz>"
[[ -n "$backup" ]] || die "usage: $0 <server> <backup.tar.gz>"
is_backup_server "$server" || die "server is not restore-managed: $server"

load_env
ensure_runtime_dirs

[[ -f "$backup" ]] || die "backup not found: $backup"

if service_is_running "$server"; then
  die "$server is running; stop it before restore"
fi

archive_dir="$PROJECT_ROOT/runtime/tmp/restore-archive"
timestamp="$(timestamp)"
old_dir="$(unique_path "$archive_dir/$server-$timestamp")"
work_dir="$(unique_path "$PROJECT_ROOT/runtime/tmp/restore-$server-$timestamp")"
target_dir="$PROJECT_ROOT/runtime/data/$server"
old_moved=0
new_moved=0

cleanup() {
  rm -rf "$work_dir"
  if [[ "$old_moved" -eq 1 && "$new_moved" -eq 0 && ! -d "$target_dir" && -d "$old_dir" ]]; then
    mv "$old_dir" "$target_dir"
  fi
}
trap cleanup EXIT

mkdir -p "$archive_dir" "$work_dir"

tar -C "$work_dir" -xzf "$backup"
[[ -d "$work_dir/$server" ]] || die "backup did not contain expected top-level directory: $server"

if [[ -d "$target_dir" ]]; then
  mv "$target_dir" "$old_dir"
  old_moved=1
else
  old_dir=""
fi

mkdir -p "$PROJECT_ROOT/runtime/data"
mv "$work_dir/$server" "$target_dir"
new_moved=1

sync_server_config "$server"

echo "restore completed: $server"
if [[ -n "$old_dir" ]]; then
  echo "previous data archived at: $old_dir"
fi
