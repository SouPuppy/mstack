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

  if [[ "$public_count" -eq 1 ]]; then
    ok "Compose" "config renders; only Velocity is public"
  else
    bad "Compose" "expected 1 non-local public port, found $public_count"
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
