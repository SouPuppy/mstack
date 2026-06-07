#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

load_env

failures=0
warnings=0
verbose=0
docker_api=0
compose_ok=0

for arg in "$@"; do
  case "$arg" in
    --verbose|-v) verbose=1 ;;
    --no-color) NO_COLOR=1 ;;
    *) die "usage: $0 [--verbose] [--no-color]" ;;
  esac
done

if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-}" != "dumb" ]]; then
  reset=$'\033[0m'
  bold=$'\033[1m'
  dim=$'\033[2m'
  green=$'\033[32m'
  yellow=$'\033[33m'
  red=$'\033[31m'
  cyan=$'\033[36m'
else
  reset=""
  bold=""
  dim=""
  green=""
  yellow=""
  red=""
  cyan=""
fi

title() {
  printf "%b%s%b\n" "$bold" "$1" "$reset"
}

section() {
  printf "\n%b%s%b\n" "$cyan" "$1" "$reset"
}

status_color() {
  case "$1" in
    OK) printf "%s" "$green" ;;
    FAIL) printf "%s" "$red" ;;
    WARN) printf "%s" "$yellow" ;;
    INFO) printf "%s" "$dim" ;;
    *) printf "" ;;
  esac
}

row() {
  local status="$1"
  local area="$2"
  local message="$3"
  local color

  color="$(status_color "$status")"
  printf "  %b%-4s%b  %-10s %s\n" "$color" "$status" "$reset" "$area" "$message"
}

ok() {
  row "OK" "$1" "$2"
}

bad() {
  row "FAIL" "$1" "$2"
  failures=$((failures + 1))
}

warn_row() {
  row "WARN" "$1" "$2"
  warnings=$((warnings + 1))
}

info() {
  row "INFO" "$1" "$2"
}

detail() {
  if [[ "$verbose" -eq 1 ]]; then
    row "INFO" "$1" "$2"
  fi
}

join_items() {
  local item
  local output=""

  for item in "$@"; do
    if [[ -z "$output" ]]; then
      output="$item"
    else
      output="$output, $item"
    fi
  done

  printf "%s\n" "$output"
}

human_size() {
  local path="$1"
  local size

  [[ -e "$path" ]] || return 1

  size="$(du -sh "$path" 2>/dev/null | awk 'NR == 1 { print $1 }' || true)"
  [[ -n "$size" ]] || return 1

  printf "%s\n" "$size"
}

usage_bar() {
  local percent="$1"
  local width=20
  local filled=0
  local empty
  local filled_bar
  local empty_bar

  if [[ "$percent" =~ ^[0-9]+$ ]]; then
    (( percent > 100 )) && percent=100
    filled=$((percent * width / 100))
  fi
  empty=$((width - filled))

  printf -v filled_bar "%*s" "$filled" ""
  printf -v empty_bar "%*s" "$empty" ""
  printf "[%s%s]" "${filled_bar// /#}" "${empty_bar// /-}"
}

disk_usage_row() {
  local area="$1"
  local path="$2"
  local fields
  local size
  local used
  local avail
  local use_percent
  local use_number
  local message

  if [[ ! -e "$path" ]]; then
    info "$area" "disk unavailable: $path"
    return
  fi

  fields="$(df -hP "$path" 2>/dev/null | awk 'NR == 2 { print $2 "|" $3 "|" $4 "|" $5 }' || true)"
  if [[ -z "$fields" ]]; then
    warn_row "$area" "disk usage unavailable: $path"
    return
  fi

  IFS="|" read -r size used avail use_percent <<< "$fields"
  use_number="${use_percent%\%}"
  message="disk $size size, $used used, $avail free, $(usage_bar "$use_number") $use_percent"

  if [[ "$use_number" =~ ^[0-9]+$ && "$use_number" -ge 90 ]]; then
    bad "$area" "$message"
  elif [[ "$use_number" =~ ^[0-9]+$ && "$use_number" -ge 80 ]]; then
    warn_row "$area" "$message"
  else
    ok "$area" "$message"
  fi
}

size_row() {
  local area="$1"
  local path="$2"
  local size

  if [[ ! -e "$path" ]]; then
    info "$area" "unavailable: $path"
    return
  fi

  if size="$(human_size "$path")"; then
    ok "$area" "$size"
  else
    warn_row "$area" "size unavailable: $path"
  fi
}

find_backup_archives() {
  local path="$1"

  [[ -d "$path" ]] || return 0
  find "$path" -type f -name '*.tar.gz' -print 2>/dev/null || true
}

backup_archive_count() {
  local path="$1"

  find_backup_archives "$path" | wc -l | tr -d '[:space:]'
}

backup_noun() {
  local count="$1"

  if [[ "$count" -eq 1 ]]; then
    printf "backup"
  else
    printf "backups"
  fi
}

archive_noun() {
  local count="$1"

  if [[ "$count" -eq 1 ]]; then
    printf "archive"
  else
    printf "archives"
  fi
}

latest_backup_archive() {
  local path="$1"
  local line

  [[ -d "$path" ]] || return 1

  line="$(
    find "$path" -type f -name '*.tar.gz' -printf '%T@ %p\n' 2>/dev/null \
      | sort -nr \
      | head -n 1 \
      || true
  )"
  [[ -n "$line" ]] || return 1

  printf "%s\n" "${line#* }"
}

latest_backup_time() {
  local path="$1"
  local time

  time="$(date -r "$path" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || true)"
  [[ -n "$time" ]] || return 1

  printf "%s\n" "$time"
}

relative_backup_path() {
  local path="$1"
  local prefix="$BACKUP_ROOT/"

  if [[ "$path" == "$prefix"* ]]; then
    printf "%s\n" "${path#"$prefix"}"
  else
    basename "$path"
  fi
}

metadata_status() {
  local server="$1"
  local metadata="metadata/latest-$server.txt"

  if [[ -f "$BACKUP_ROOT/$metadata" ]]; then
    printf "%s ok" "$metadata"
  else
    printf "%s missing" "$metadata"
  fi
}

is_core_server() {
  local server="$1"
  local core_server

  for core_server in "${CORE_SERVERS[@]}"; do
    [[ "$core_server" == "$server" ]] && return 0
  done

  return 1
}

check_project() {
  local missing=()

  [[ -f "$COMPOSE_FILE" ]] || missing+=("compose.yml")
  [[ -f "$ENV_FILE" ]] || missing+=(".env")
  [[ -d "$PROJECT_ROOT/runtime" ]] || missing+=("runtime/")
  command -v python3 >/dev/null 2>&1 || missing+=("python3")

  if [[ "${#missing[@]}" -eq 0 ]]; then
    ok "Project" "compose.yml, .env, runtime, python3"
  else
    bad "Project" "missing: $(join_items "${missing[@]}")"
  fi
}

check_docker() {
  local problems=()
  local notes=()

  command -v docker >/dev/null 2>&1 || problems+=("docker CLI missing")

  if linux_docker_available; then
    docker_api=1
    notes+=("Linux API")
  elif windows_docker_available; then
    docker_api=1
    notes+=("Windows Docker Desktop API")
  else
    problems+=("Docker API unreachable")
  fi

  if compose version >/dev/null 2>&1; then
    compose_ok=1
    notes+=("Compose")
  else
    problems+=("Compose unavailable")
  fi

  if [[ "$docker_api" -eq 1 ]]; then
    if docker_image_exists "minecraft-java-runner:local"; then
      notes+=("runner image exists")
    else
      problems+=("minecraft-java-runner:local missing")
    fi
  fi

  if [[ "${#problems[@]}" -eq 0 ]]; then
    ok "Docker" "$(join_items "${notes[@]}")"
  else
    bad "Docker" "$(join_items "${problems[@]}")"
  fi
}

check_secrets() {
  local problems=()

  if [[ "$VELOCITY_FORWARDING_SECRET" == "change-me" || "$VELOCITY_FORWARDING_SECRET" == "<change-me>" ]]; then
    problems+=("Velocity forwarding secret placeholder")
  fi

  if [[ "$RCON_PASSWORD" == "change-me" || "$RCON_PASSWORD" == "<change-me>" ]]; then
    problems+=("RCON password placeholder")
  fi

  if [[ "${#problems[@]}" -eq 0 ]]; then
    ok "Secrets" "Velocity forwarding and RCON secrets set"
  else
    bad "Secrets" "$(join_items "${problems[@]}")"
  fi
}

check_backups() {
  local problems=()
  local backup_mount

  if [[ ! -e "$BACKUP_ROOT" ]]; then
    problems+=("root missing")
  else
    [[ -w "$BACKUP_ROOT" ]] || problems+=("root not writable")

    backup_mount="$(findmnt -no OPTIONS -T "$BACKUP_ROOT" 2>/dev/null || true)"
    backup_mount="${backup_mount%%$'\n'*}"
    if [[ -n "$backup_mount" && ",$backup_mount," == *,ro,* ]]; then
      problems+=("mounted read-only")
    fi

    detail "Backups" "root: $BACKUP_ROOT"
    if [[ -n "$backup_mount" ]]; then
      detail "Backups" "mount: $backup_mount"
    fi
  fi

  if [[ "${#problems[@]}" -eq 0 ]]; then
    ok "Backups" "$BACKUP_ROOT is writable"
  else
    bad "Backups" "$BACKUP_ROOT: $(join_items "${problems[@]}")"
  fi
}

check_runtime_dirs() {
  local server
  local missing=()

  for server in "${SERVERS[@]}"; do
    [[ -d "$PROJECT_ROOT/runtime/data/$server" ]] || missing+=("$server")
  done

  if [[ "${#missing[@]}" -eq 0 ]]; then
    ok "Runtime" "${#SERVERS[@]} server directories exist"
  else
    bad "Runtime" "missing: $(join_items "${missing[@]}")"
  fi
}

check_artifacts() {
  local server
  local missing_artifacts=()
  local missing_runtime=()
  local optional_missing=()

  for server in "${SERVERS[@]}"; do
    if [[ -f "$PROJECT_ROOT/artifacts/$server/server.jar" ]]; then
      :
    elif is_core_server "$server"; then
      missing_artifacts+=("artifacts/$server/server.jar")
    else
      optional_missing+=("artifacts/$server/server.jar")
    fi

    if [[ -f "$PROJECT_ROOT/runtime/data/$server/server.jar" ]]; then
      :
    elif is_core_server "$server"; then
      missing_runtime+=("runtime/data/$server/server.jar")
    elif [[ "$verbose" -eq 1 ]]; then
      optional_missing+=("runtime/data/$server/server.jar")
    fi
  done

  if [[ "${#missing_artifacts[@]}" -eq 0 && "${#missing_runtime[@]}" -eq 0 ]]; then
    ok "Artifacts" "core jars exist and are synced"
  else
    [[ "${#missing_artifacts[@]}" -eq 0 ]] || bad "Artifacts" "source missing: $(join_items "${missing_artifacts[@]}")"
    [[ "${#missing_runtime[@]}" -eq 0 ]] || bad "Artifacts" "runtime missing: $(join_items "${missing_runtime[@]}")"
  fi

  if [[ "$verbose" -eq 1 && "${#optional_missing[@]}" -gt 0 ]]; then
    info "Artifacts" "optional missing: $(join_items "${optional_missing[@]}")"
  fi
}

project_file_has_entry() {
  local file="$1"
  local entry="$2"

  [[ -f "$file" ]] || return 1
  awk -v entry="$entry" '
    {
      line = $0
      sub(/[[:space:]]*#.*/, "", line)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
      if (line == entry || index(line, entry "@") == 1) {
        found = 1
      }
    }
    END { exit found ? 0 : 1 }
  ' "$file"
}

check_monitoring() {
  local missing=()
  local unsynced=()
  local services
  local server

  [[ -f "$PROJECT_ROOT/monitoring/prometheus/prometheus.yml.template" ]] || missing+=("monitoring/prometheus/prometheus.yml.template")
  [[ -f "$PROJECT_ROOT/monitoring/grafana/provisioning/datasources/prometheus.yml" ]] || missing+=("monitoring/grafana/provisioning/datasources/prometheus.yml")
  [[ -f "$PROJECT_ROOT/monitoring/grafana/provisioning/dashboards/dashboards.yml" ]] || missing+=("monitoring/grafana/provisioning/dashboards/dashboards.yml")
  [[ -f "$PROJECT_ROOT/runtime/config/prometheus/prometheus.yml" ]] || unsynced+=("runtime/config/prometheus/prometheus.yml")
  [[ -f "$PROJECT_ROOT/runtime/config/grafana/provisioning/datasources/prometheus.yml" ]] || unsynced+=("runtime/config/grafana/provisioning/datasources/prometheus.yml")
  [[ -f "$PROJECT_ROOT/runtime/config/grafana/provisioning/dashboards/dashboards.yml" ]] || unsynced+=("runtime/config/grafana/provisioning/dashboards/dashboards.yml")
  [[ -f "$PROJECT_ROOT/runtime/config/grafana/dashboards/minecraft-overview.json" ]] || unsynced+=("runtime/config/grafana/dashboards/minecraft-overview.json")
  [[ -d "$PROJECT_ROOT/runtime/data/prometheus" ]] || unsynced+=("runtime/data/prometheus")
  [[ -d "$PROJECT_ROOT/runtime/data/grafana" ]] || unsynced+=("runtime/data/grafana")

  for server in survival mirror creative; do
    project_file_has_entry "$PROJECT_ROOT/servers/$server/mods.txt" "fabricexporter" || missing+=("$server fabricexporter")
    project_file_has_entry "$PROJECT_ROOT/servers/$server/mods.txt" "spark" || missing+=("$server spark")
  done

  for server in lobby featured; do
    project_file_has_entry "$PROJECT_ROOT/servers/$server/plugins.txt" "github:sladkoff/minecraft-prometheus-exporter" \
      || missing+=("$server minecraft-prometheus-exporter")
  done

  if [[ "$compose_ok" -eq 1 ]]; then
    services="$(compose --profile test --profile featured config --services 2>/dev/null || true)"
    if ! grep -Fxq "prometheus" <<< "$services"; then
      missing+=("compose prometheus service")
    fi
    if ! grep -Fxq "grafana" <<< "$services"; then
      missing+=("compose grafana service")
    fi
    if ! grep -Fxq "node-exporter" <<< "$services"; then
      missing+=("compose node-exporter service")
    fi
  fi

  if [[ "${#missing[@]}" -eq 0 ]]; then
    ok "Monitor" "Grafana, Prometheus, node exporter, and Minecraft exporter dependencies are declared"
  else
    bad "Monitor" "missing: $(join_items "${missing[@]}")"
  fi

  if [[ "${#unsynced[@]}" -eq 0 ]]; then
    ok "Monitor" "Prometheus runtime config is synced"
  else
    warn_row "Monitor" "run scripts/tools/sync.sh monitoring; missing: $(join_items "${unsynced[@]}")"
  fi
}

check_compose() {
  local public_count

  if ! compose --profile test --profile featured config >/dev/null; then
    bad "Compose" "config render failed"
    return
  fi

  public_count="$(
    compose --profile test --profile featured config 2>/dev/null | awk '
      /^[[:space:]]+- mode:/ { local_port = 0 }
      /host_ip: 127\.0\.0\.1/ { local_port = 1 }
      /published:/ {
        if (local_port == 0) {
          count++
        }
      }
      END { print count + 0 }
    '
  )"

  if [[ "$public_count" -eq 2 ]]; then
    ok "Compose" "config renders; Velocity and Grafana are public"
  else
    bad "Compose" "expected 2 non-local public ports, found $public_count"
  fi
}

show_backup_summary() {
  local count
  local size
  local latest
  local latest_label
  local latest_time
  local noun

  if [[ ! -d "$BACKUP_ROOT" ]]; then
    info "Backups" "backup unavailable: $BACKUP_ROOT"
    return
  fi

  if ! size="$(human_size "$BACKUP_ROOT")"; then
    size="unknown"
  fi

  count="$(backup_archive_count "$BACKUP_ROOT")"
  if [[ "$count" -eq 0 ]]; then
    info "Backups" "no backup archives yet, $size total"
    return
  fi

  latest="$(latest_backup_archive "$BACKUP_ROOT" || true)"
  if [[ -n "$latest" ]]; then
    latest_label="$(relative_backup_path "$latest")"
    latest_time="$(latest_backup_time "$latest" || true)"
  else
    latest_label="unknown"
    latest_time=""
  fi

  noun="$(archive_noun "$count")"
  if [[ -n "$latest_time" ]]; then
    info "Backups" "$count $noun, $size total, latest $latest_label at $latest_time"
  else
    info "Backups" "$count $noun, $size total, latest $latest_label"
  fi
}

show_backup_server_storage() {
  local server
  local server_dir
  local count
  local size
  local latest
  local latest_label
  local latest_time
  local noun
  local metadata

  [[ -d "$BACKUP_ROOT" ]] || return

  for server in "${BACKUP_SERVERS[@]}"; do
    server_dir="$BACKUP_ROOT/$server"
    count="$(backup_archive_count "$server_dir")"
    metadata="$(metadata_status "$server")"

    if [[ "$count" -eq 0 ]]; then
      info "$server" "0 backups, $metadata"
      continue
    fi

    if ! size="$(human_size "$server_dir")"; then
      size="unknown"
    fi

    latest="$(latest_backup_archive "$server_dir" || true)"
    if [[ -n "$latest" ]]; then
      latest_label="$(basename "$latest")"
      latest_time="$(latest_backup_time "$latest" || true)"
    else
      latest_label="unknown"
      latest_time=""
    fi

    noun="$(backup_noun "$count")"
    if [[ -n "$latest_time" ]]; then
      info "$server" "$count $noun, $size total, latest $latest_label at $latest_time, $metadata"
    else
      info "$server" "$count $noun, $size total, latest $latest_label, $metadata"
    fi
  done
}

show_storage() {
  section "Storage"

  disk_usage_row "Project" "$PROJECT_ROOT"
  size_row "Runtime" "$PROJECT_ROOT/runtime"
  size_row "Artifacts" "$PROJECT_ROOT/artifacts"

  if [[ -e "$BACKUP_ROOT" ]]; then
    disk_usage_row "Backups" "$BACKUP_ROOT"
    show_backup_summary
  else
    info "Backups" "backup unavailable: $BACKUP_ROOT"
    return
  fi

  if [[ "$verbose" -eq 1 ]]; then
    show_backup_server_storage
  fi
}

show_services_json() {
  local json="$1"

  python3 - "$json" <<'PY'
import json
import sys

raw = sys.argv[1].strip()
if not raw:
    print("  no containers created")
    raise SystemExit(0)

try:
    parsed = json.loads(raw)
    if isinstance(parsed, dict):
        rows = [parsed]
    else:
        rows = parsed
except json.JSONDecodeError:
    rows = []
    for line in raw.splitlines():
        line = line.strip()
        if line:
            rows.append(json.loads(line))

if not rows:
    print("  no containers created")
    raise SystemExit(0)

def ports(item):
    publishers = item.get("Publishers") or []
    parts = []
    seen = set()
    for pub in publishers:
        target = pub.get("TargetPort") or pub.get("Target")
        published = pub.get("PublishedPort") or pub.get("Published")
        protocol = pub.get("Protocol") or "tcp"
        url = pub.get("URL") or pub.get("HostIp") or ""
        if published and target:
            host = "*" if url in ("", "0.0.0.0", "::") else url
            text = f"{host}:{published}->{target}/{protocol}"
            if text not in seen:
                seen.add(text)
                parts.append(text)
    return ", ".join(parts) if parts else "-"

def value(item, *keys):
    for key in keys:
        current = item.get(key)
        if current not in (None, ""):
            return str(current)
    return "-"

print(f"  {'SERVICE':<10} {'STATE':<10} {'STATUS':<22} PORTS")
for item in sorted(rows, key=lambda row: value(row, "Service", "Name")):
    service = value(item, "Service", "Name")
    state = value(item, "State")
    status = value(item, "Status")
    if len(status) > 22:
        status = status[:19] + "..."
    print(f"  {service:<10} {state:<10} {status:<22} {ports(item)}")
PY
}

show_services() {
  local json

  section "Services"

  if [[ "$docker_api" -eq 0 ]]; then
    warn_row "Services" "skipped because Docker API is unavailable"
    return
  fi

  if json="$(compose --profile test --profile featured ps -a --format json 2>/dev/null)"; then
    show_services_json "$json"
  else
    compose --profile test --profile featured ps -a
  fi
}

title "Minecraft stack health"
printf "  %broot%b    %s\n" "$dim" "$reset" "$PROJECT_ROOT"
printf "  %bversion%b Minecraft %s\n" "$dim" "$reset" "$MC_VERSION"
printf "  %bbackup%b  %s\n" "$dim" "$reset" "$BACKUP_ROOT"

section "Checks"
check_project
check_docker
check_secrets
check_backups
check_runtime_dirs
check_artifacts
check_compose
check_monitoring
show_storage
show_services

section "Summary"
if [[ "$failures" -eq 0 ]]; then
  if [[ "$warnings" -eq 0 ]]; then
    row "OK" "Result" "diagnostics passed"
  else
    row "WARN" "Result" "diagnostics passed with $warnings warning(s)"
  fi
else
  row "FAIL" "Result" "diagnostics found $failures issue(s) and $warnings warning(s)"
fi

exit "$failures"
