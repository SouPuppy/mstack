#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

usage() {
  cat <<'USAGE'
usage:
  scripts/tools/featured.sh active
  scripts/tools/featured.sh list
  scripts/tools/featured.sh switch <profile> [--no-sync] [--no-start]

Profiles are named featured or featured-<name>. The short name <name> is
accepted by switch and normalized to featured-<name>.
USAGE
}

profile_runtime_dir() {
  local profile="$1"
  printf "%s/runtime/data/%s\n" "$PROJECT_ROOT" "$profile"
}

print_active() {
  local profile
  profile="$(active_featured_profile)"
  printf "active featured profile: %s\n" "$profile"
  printf "runtime pointer: %s/runtime/data/featured\n" "$PROJECT_ROOT"
  if [[ -L "$PROJECT_ROOT/runtime/data/featured" ]]; then
    printf "runtime target: %s\n" "$(readlink "$PROJECT_ROOT/runtime/data/featured")"
  fi
}

list_profiles() {
  {
    printf "featured\n"
    find "$PROJECT_ROOT/servers" "$PROJECT_ROOT/artifacts" "$PROJECT_ROOT/runtime/data" \
      -mindepth 1 -maxdepth 1 -type d -name 'featured-*' -printf '%f\n' 2>/dev/null || true
  } | sort -u
}

save_active_profile() {
  local profile="$1"

  mkdir -p "$(dirname "$FEATURED_PROFILE_FILE")"
  printf "%s\n" "$profile" | write_file_if_changed "$FEATURED_PROFILE_FILE"
}

prepare_runtime_pointer() {
  local profile="$1"
  local alias_dir="$PROJECT_ROOT/runtime/data/featured"
  local target_dir
  local saved_dir

  mkdir -p "$PROJECT_ROOT/runtime/data"

  if [[ "$profile" == "featured" ]]; then
    if [[ -L "$alias_dir" ]]; then
      unlink "$alias_dir"
      mkdir -p "$alias_dir"
    fi
    return 0
  fi

  target_dir="$(profile_runtime_dir "$profile")"
  mkdir -p "$target_dir"

  if [[ -e "$alias_dir" && ! -L "$alias_dir" ]]; then
    saved_dir="$(unique_path "$PROJECT_ROOT/runtime/data/featured-default")"
    mv "$alias_dir" "$saved_dir"
    printf "saved previous real featured directory as: %s\n" "$saved_dir"
  fi

  ln -sfnT "$profile" "$alias_dir"
}

switch_profile() {
  local requested="${1:-}"
  local profile
  local do_sync=1
  local do_start=1
  local was_running=0

  [[ -n "$requested" ]] || die "usage: $0 switch <profile> [--no-sync] [--no-start]"
  shift || true

  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      --no-sync) do_sync=0 ;;
      --no-start) do_start=0 ;;
      -h|--help) usage; exit 0 ;;
      *) die "unknown option: $1" ;;
    esac
    shift
  done

  load_env
  profile="$(normalize_featured_profile "$requested")"
  featured_profile_exists "$profile" || die "unknown featured profile: $profile"

  if service_is_running featured; then
    compose --profile featured stop featured
    was_running=1
  fi

  prepare_runtime_pointer "$profile"
  save_active_profile "$profile"

  if [[ "$do_sync" -eq 1 ]]; then
    sync_server_config featured
  fi

  if [[ "$do_start" -eq 1 ]]; then
    compose --profile featured up -d --force-recreate featured
  elif [[ "$was_running" -eq 1 ]]; then
    printf "featured was stopped and left stopped because --no-start was used\n"
  fi

  printf "featured switched to: %s\n" "$profile"
}

main() {
  local command="${1:-}"

  case "$command" in
    active) print_active ;;
    list) list_profiles ;;
    switch) shift; switch_profile "$@" ;;
    -h|--help|"") usage ;;
    *) die "unknown command: $command" ;;
  esac
}

main "$@"
