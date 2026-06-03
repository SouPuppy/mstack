#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

load_env
ensure_runtime_dirs
ensure_backup_dirs

backup="${1:-}"
if [[ -z "$backup" ]]; then
  latest_file="$BACKUP_ROOT/metadata/latest-survival.txt"
  [[ -f "$latest_file" ]] || die "missing latest survival metadata: $latest_file"
  backup="$(tr -d '\r\n' < "$latest_file")"
fi

[[ -f "$backup" ]] || die "backup not found: $backup"

archive_dir="$PROJECT_ROOT/runtime/tmp/restore-archive"
timestamp="$(timestamp)"
old_dir="$(unique_path "$archive_dir/mirror-$timestamp")"
work_dir="$(unique_path "$PROJECT_ROOT/runtime/tmp/mirror-restore-$timestamp")"
target_dir="$PROJECT_ROOT/runtime/data/mirror"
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
[[ -d "$work_dir/survival" ]] || die "backup did not contain expected top-level directory: survival"

if service_is_running mirror; then
  compose stop mirror
fi

if [[ -d "$target_dir" ]]; then
  mv "$target_dir" "$old_dir"
  old_moved=1
else
  old_dir=""
fi

mkdir -p "$PROJECT_ROOT/runtime/data"
mv "$work_dir/survival" "$target_dir"
new_moved=1

sync_server_config mirror
compose --profile test up -d mirror

echo "mirror restored from: $backup"
if [[ -n "$old_dir" ]]; then
  echo "previous mirror data archived at: $old_dir"
fi
