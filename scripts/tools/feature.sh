#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

source_path="${1:-}"
[[ -n "$source_path" ]] || die "usage: $0 <world-directory-or-backup.tar.gz>"

load_env
ensure_runtime_dirs
ensure_backup_dirs

archive_dir="$PROJECT_ROOT/runtime/tmp/featured-archive"
timestamp="$(timestamp)"
old_dir="$(unique_path "$archive_dir/featured-$timestamp")"
target_dir="$PROJECT_ROOT/runtime/data/featured"
work_dir="$(unique_path "$PROJECT_ROOT/runtime/tmp/featured-source-$timestamp")"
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

if [[ -d "$source_path" ]]; then
  mkdir -p "$work_dir/featured"
  cp -a "$source_path/." "$work_dir/featured/"
elif [[ -f "$source_path" ]]; then
  tar -C "$work_dir" -xzf "$source_path"

  if [[ ! -d "$work_dir/featured" ]]; then
    mapfile -t entries < <(find "$work_dir" -mindepth 1 -maxdepth 1 -type d -print)
    if [[ "${#entries[@]}" -eq 1 ]]; then
      mv "${entries[0]}" "$work_dir/featured"
    else
      die "backup must contain a featured directory or exactly one top-level world directory"
    fi
  fi
else
  die "source not found: $source_path"
fi

[[ -d "$work_dir/featured" ]] || die "source did not produce a featured world directory"

if service_is_running featured; then
  compose --profile featured stop featured
fi

"$SCRIPT_DIR/backup.sh" featured || warn "existing featured data was not backed up"

if [[ -d "$target_dir" ]]; then
  mv "$target_dir" "$old_dir"
  old_moved=1
else
  old_dir=""
fi

mkdir -p "$PROJECT_ROOT/runtime/data"
mv "$work_dir/featured" "$target_dir"
new_moved=1

sync_server_config featured
compose --profile featured up -d featured

echo "featured world rotated"
if [[ -n "$old_dir" ]]; then
  echo "previous featured data archived at: $old_dir"
fi
