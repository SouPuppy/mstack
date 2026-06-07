#!/usr/bin/env bash

set -euo pipefail

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SCRIPT_ROOT="${SCRIPT_ROOT:-$PROJECT_ROOT/scripts}"
COMPOSE_FILE="${COMPOSE_FILE:-$PROJECT_ROOT/compose.yml}"
ENV_FILE="${ENV_FILE:-$PROJECT_ROOT/.env}"

SERVERS=(velocity lobby survival mirror creative featured)
BACKUP_SERVERS=(lobby survival mirror creative featured)
CORE_SERVERS=(velocity lobby survival creative)
FEATURED_PROFILE_FILE="${FEATURED_PROFILE_FILE:-$PROJECT_ROOT/runtime/featured-profile}"

load_env() {
  if [[ -f "$ENV_FILE" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "$ENV_FILE"
    set +a
  fi

  : "${TZ:=Asia/Shanghai}"
  : "${MC_VERSION:=1.21.1}"
  : "${BACKUP_ROOT:=/mnt/d/Backups/minecraft}"
  : "${BACKUP_RETENTION_DAYS:=7}"
  : "${VELOCITY_FORWARDING_SECRET:=change-me}"
  : "${VELOCITY_ONLINE_MODE:=false}"
  : "${VELOCITY_FORCE_KEY_AUTHENTICATION:=false}"
  if [[ -z "${SERVER_BRAND_NAME:-}" ]]; then
    SERVER_BRAND_NAME="Soupup's Fantasy"
  fi
  : "${SERVER_BRAND_TAGLINE:=A quiet fantasy network}"
  : "${SERVER_BRAND_PRIMARY:=#d7b56d}"
  : "${SERVER_BRAND_MUTED:=#9ca3af}"
  : "${SERVER_BRAND_MAX_PLAYERS:=20}"
  : "${SERVER_BRAND_ICON:=logo}"
  : "${RCON_PASSWORD:=change-me}"
  : "${LOBBY_RCON_PORT:=25575}"
  : "${SURVIVAL_RCON_PORT:=25576}"
  : "${MIRROR_RCON_PORT:=25577}"
  : "${CREATIVE_RCON_PORT:=25578}"
  : "${FEATURED_RCON_PORT:=25579}"
  : "${PROMETHEUS_PORT:=9090}"
  : "${PROMETHEUS_SCRAPE_INTERVAL:=15s}"
  : "${FABRIC_EXPORTER_PORT:=25585}"
  : "${PAPER_EXPORTER_PORT:=9940}"
}

linux_docker_available() {
  docker version >/dev/null 2>&1
}

windows_docker_available() {
  command -v powershell.exe >/dev/null 2>&1 || return 1
  powershell.exe -NoProfile -Command "docker version *> \$null" >/dev/null 2>&1
}

ps_quote() {
  local value="$1"
  local quoted="'"
  local char
  local i

  for ((i = 0; i < ${#value}; i++)); do
    char="${value:i:1}"
    if [[ "$char" == "'" ]]; then
      quoted+="''"
    else
      quoted+="$char"
    fi
  done

  quoted+="'"
  printf "%s" "$quoted"
}

windows_compose() {
  local win_root
  local command
  local arg

  win_root="$(wslpath -w "$PROJECT_ROOT" | tr -d '\r')"
  command="Set-Location $(ps_quote "$win_root"); docker compose"

  if [[ -f "$ENV_FILE" ]]; then
    command="$command --env-file .env"
  fi

  command="$command -f compose.yml"

  for arg in "$@"; do
    command="$command $(ps_quote "$arg")"
  done

  powershell.exe -NoProfile -Command "$command"
}

compose() {
  if linux_docker_available; then
    if [[ -f "$ENV_FILE" ]]; then
      docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "$@"
    else
      docker compose -f "$COMPOSE_FILE" "$@"
    fi
  elif windows_docker_available; then
    windows_compose "$@"
  elif [[ -f "$ENV_FILE" ]]; then
    docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "$@"
  else
    docker compose -f "$COMPOSE_FILE" "$@"
  fi
}

docker_image_exists() {
  local image="$1"

  if linux_docker_available; then
    docker image inspect "$image" >/dev/null 2>&1
  elif windows_docker_available; then
    powershell.exe -NoProfile -Command "docker image inspect $(ps_quote "$image") *> \$null" >/dev/null 2>&1
  else
    return 1
  fi
}

die() {
  echo "error: $*" >&2
  exit 1
}

warn() {
  echo "warning: $*" >&2
}

timestamp() {
  date +%Y-%m-%d_%H%M%S
}

copy_file_if_changed() {
  local source="$1"
  local target="$2"
  local tmp

  mkdir -p "$(dirname "$target")"

  if [[ -f "$target" ]] && cmp -s "$source" "$target"; then
    return 0
  fi

  tmp="$target.tmp.$$"
  if ! cp "$source" "$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  if ! mv "$tmp" "$target"; then
    rm -f "$tmp"
    return 1
  fi
}

write_file_if_changed() {
  local target="$1"
  local tmp

  mkdir -p "$(dirname "$target")"
  tmp="$target.tmp.$$"
  if ! cat > "$tmp"; then
    rm -f "$tmp"
    return 1
  fi

  if [[ -f "$target" ]] && cmp -s "$tmp" "$target"; then
    rm -f "$tmp"
    return 0
  fi

  if ! mv "$tmp" "$target"; then
    rm -f "$tmp"
    return 1
  fi
}

contains_item() {
  local needle="$1"
  shift
  local item

  for item in "$@"; do
    [[ "$item" == "$needle" ]] && return 0
  done

  return 1
}

unique_path() {
  local base="$1"
  local candidate="$base"
  local counter=2

  while [[ -e "$candidate" ]]; do
    candidate="$base-$counter"
    counter=$((counter + 1))
  done

  printf "%s\n" "$candidate"
}

unique_backup_path() {
  local server="$1"
  local stamp="$2"
  local candidate="$BACKUP_ROOT/$server/$stamp.tar.gz"
  local counter=2

  while [[ -e "$candidate" || -e "$candidate.tmp" ]]; do
    candidate="$BACKUP_ROOT/$server/$stamp-$counter.tar.gz"
    counter=$((counter + 1))
  done

  printf "%s\n" "$candidate"
}

is_known_server() {
  local server="$1"
  local item
  for item in "${SERVERS[@]}"; do
    [[ "$item" == "$server" ]] && return 0
  done
  return 1
}

is_backup_server() {
  local server="$1"
  local item
  for item in "${BACKUP_SERVERS[@]}"; do
    [[ "$item" == "$server" ]] && return 0
  done
  return 1
}

normalize_featured_profile() {
  local profile="$1"

  [[ -n "$profile" ]] || profile="featured"
  if [[ "$profile" != "featured" && "$profile" != featured-* ]]; then
    profile="featured-$profile"
  fi

  if [[ ! "$profile" =~ ^featured(-[A-Za-z0-9._-]+)?$ ]]; then
    die "invalid featured profile: $profile"
  fi

  printf "%s\n" "$profile"
}

active_featured_profile() {
  local profile="${FEATURED_PROFILE:-}"

  if [[ -z "$profile" && -f "$FEATURED_PROFILE_FILE" ]]; then
    IFS= read -r profile < "$FEATURED_PROFILE_FILE" || true
  fi

  normalize_featured_profile "${profile:-featured}"
}

featured_profile_exists() {
  local profile="$1"

  [[ "$profile" == "featured" ]] && return 0
  [[ -d "$PROJECT_ROOT/servers/$profile" ]] && return 0
  [[ -d "$PROJECT_ROOT/artifacts/$profile" ]] && return 0
  [[ -d "$PROJECT_ROOT/runtime/data/$profile" ]] && return 0

  return 1
}

ensure_runtime_dirs() {
  local server
  mkdir -p "$PROJECT_ROOT/runtime/config" "$PROJECT_ROOT/runtime/data" "$PROJECT_ROOT/runtime/logs" "$PROJECT_ROOT/runtime/tmp"
  for server in "${SERVERS[@]}"; do
    mkdir -p "$PROJECT_ROOT/runtime/data/$server"
  done
  mkdir -p "$PROJECT_ROOT/runtime/data/prometheus"
  mkdir -p "$PROJECT_ROOT/runtime/data/grafana"
}

ensure_backup_dirs() {
  local server
  mkdir -p "$BACKUP_ROOT/metadata"
  for server in "${BACKUP_SERVERS[@]}"; do
    mkdir -p "$BACKUP_ROOT/$server"
  done
}

sed_replacement() {
  local value="$1"
  value="${value//\\/\\\\}"
  value="${value//&/\\&}"
  value="${value//|/\\|}"
  printf "%s" "$value"
}

render_template() {
  local source="$1"
  local target="$2"
  local velocity_forwarding_secret velocity_online_mode velocity_force_key_authentication
  local rcon_password mc_version server_brand_name server_brand_tagline
  local server_brand_primary server_brand_muted server_brand_max_players server_brand_icon
  local prometheus_scrape_interval fabric_exporter_port paper_exporter_port

  velocity_forwarding_secret="$(sed_replacement "$VELOCITY_FORWARDING_SECRET")"
  velocity_online_mode="$(sed_replacement "$VELOCITY_ONLINE_MODE")"
  velocity_force_key_authentication="$(sed_replacement "$VELOCITY_FORCE_KEY_AUTHENTICATION")"
  rcon_password="$(sed_replacement "$RCON_PASSWORD")"
  mc_version="$(sed_replacement "$MC_VERSION")"
  server_brand_name="$(sed_replacement "$SERVER_BRAND_NAME")"
  server_brand_tagline="$(sed_replacement "$SERVER_BRAND_TAGLINE")"
  server_brand_primary="$(sed_replacement "$SERVER_BRAND_PRIMARY")"
  server_brand_muted="$(sed_replacement "$SERVER_BRAND_MUTED")"
  server_brand_max_players="$(sed_replacement "$SERVER_BRAND_MAX_PLAYERS")"
  server_brand_icon="$(sed_replacement "$SERVER_BRAND_ICON")"
  prometheus_scrape_interval="$(sed_replacement "$PROMETHEUS_SCRAPE_INTERVAL")"
  fabric_exporter_port="$(sed_replacement "$FABRIC_EXPORTER_PORT")"
  paper_exporter_port="$(sed_replacement "$PAPER_EXPORTER_PORT")"

  sed \
    -e "s|{{VELOCITY_FORWARDING_SECRET}}|$velocity_forwarding_secret|g" \
    -e "s|{{VELOCITY_ONLINE_MODE}}|$velocity_online_mode|g" \
    -e "s|{{VELOCITY_FORCE_KEY_AUTHENTICATION}}|$velocity_force_key_authentication|g" \
    -e "s|{{SERVER_BRAND_NAME}}|$server_brand_name|g" \
    -e "s|{{SERVER_BRAND_TAGLINE}}|$server_brand_tagline|g" \
    -e "s|{{SERVER_BRAND_PRIMARY}}|$server_brand_primary|g" \
    -e "s|{{SERVER_BRAND_MUTED}}|$server_brand_muted|g" \
    -e "s|{{SERVER_BRAND_MAX_PLAYERS}}|$server_brand_max_players|g" \
    -e "s|{{SERVER_BRAND_ICON}}|$server_brand_icon|g" \
    -e "s|{{RCON_PASSWORD}}|$rcon_password|g" \
    -e "s|{{MC_VERSION}}|$mc_version|g" \
    -e "s|{{PROMETHEUS_SCRAPE_INTERVAL}}|$prometheus_scrape_interval|g" \
    -e "s|{{FABRIC_EXPORTER_PORT}}|$fabric_exporter_port|g" \
    -e "s|{{PAPER_EXPORTER_PORT}}|$paper_exporter_port|g" \
    "$source" | write_file_if_changed "$target"
}

copy_config_tree() {
  local source="$1"
  local target="$2"

  [[ -d "$source" ]] || return 0
  mkdir -p "$target"

  while IFS= read -r dir; do
    mkdir -p "$target/${dir#./}"
  done < <(cd "$source" && find . -type d -print)

  while IFS= read -r file; do
    local source_file="$source/$file"
    local target_file="$target/${file#./}"

    if [[ "$target_file" == *.template ]]; then
      target_file="${target_file%.template}"
      mkdir -p "$(dirname "$target_file")"
      render_template "$source_file" "$target_file"
    else
      copy_file_if_changed "$source_file" "$target_file"
    fi
  done < <(cd "$source" && find . -type f -print)
}

copy_jars_idempotent() {
  local source="$1"
  local target="$2"
  local expected=()
  local jar
  local target_jar
  local name

  [[ -d "$source" ]] || return 0
  mkdir -p "$target"

  while IFS= read -r jar; do
    name="$(basename "$jar")"
    expected+=("$name")
    copy_file_if_changed "$jar" "$target/$name"
  done < <(find "$source" -maxdepth 1 -type f -name '*.jar' -print | sort)

  while IFS= read -r target_jar; do
    name="$(basename "$target_jar")"
    if ! contains_item "$name" "${expected[@]}"; then
      rm -f "$target_jar"
    fi
  done < <(find "$target" -maxdepth 1 -type f -name '*.jar' -print | sort)
}

copy_artifact_tree() {
  local source="$1"
  local target="$2"

  [[ -d "$source" ]] || return 0
  mkdir -p "$target"

  if [[ -f "$source/server.jar" ]]; then
    copy_file_if_changed "$source/server.jar" "$target/server.jar"
  fi

  if [[ -d "$source/plugins" ]]; then
    copy_jars_idempotent "$source/plugins" "$target/plugins"
  fi

  if [[ -d "$source/mods" ]]; then
    copy_jars_idempotent "$source/mods" "$target/mods"
  fi
}

sync_server_config() {
  local server="$1"
  local source_server="$server"
  local source_artifact_server="$server"
  is_known_server "$server" || die "unknown server: $server"

  load_env
  ensure_runtime_dirs

  if [[ "$server" == "featured" ]]; then
    source_server="$(active_featured_profile)"
    if ! featured_profile_exists "$source_server"; then
      die "unknown featured profile: $source_server"
    fi
  fi

  if [[ "$server" == "mirror" ]]; then
    source_artifact_server="survival"
  fi

  copy_config_tree "$PROJECT_ROOT/servers/$source_server/config" "$PROJECT_ROOT/runtime/data/$server"
  copy_artifact_tree "$PROJECT_ROOT/artifacts/$source_artifact_server" "$PROJECT_ROOT/runtime/data/$server"

  if [[ "$server" == "mirror" ]]; then
    copy_config_tree "$PROJECT_ROOT/servers/mirror/config-overrides" "$PROJECT_ROOT/runtime/data/mirror"
  fi
}

sync_monitoring_config() {
  load_env
  ensure_runtime_dirs
  copy_config_tree "$PROJECT_ROOT/monitoring" "$PROJECT_ROOT/runtime/config"
}

service_is_running() {
  local server="$1"
  compose ps --status running --services | grep -Fxq "$server"
}

rcon() {
  local server="$1"
  shift
  local port_var
  local port

  case "$server" in
    lobby) port_var="LOBBY_RCON_PORT" ;;
    survival) port_var="SURVIVAL_RCON_PORT" ;;
    mirror) port_var="MIRROR_RCON_PORT" ;;
    creative) port_var="CREATIVE_RCON_PORT" ;;
    featured) port_var="FEATURED_RCON_PORT" ;;
    *) die "server does not support rcon: $server" ;;
  esac

  port="${!port_var}"
  python3 "$PROJECT_ROOT/scripts/_lib/rcon.py" \
    --host 127.0.0.1 \
    --port "$port" \
    --password "$RCON_PASSWORD" \
    "$@"
}
