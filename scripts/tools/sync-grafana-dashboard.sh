#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

GRAFANA_ROOT="${GRAFANA_ROOT:-/srv/grafana}"
GRAFANA_URL="${GRAFANA_URL:-http://127.0.0.1:3210}"
GRAFANA_AUTH="${GRAFANA_AUTH:-admin:admin}"
GRAFANA_IMAGE="${GRAFANA_IMAGE:-grafana/grafana-enterprise}"

source_dir="$PROJECT_ROOT/monitoring/grafana/dashboards"
source_file="$source_dir/minecraft-overview.json"
target_file="$GRAFANA_ROOT/dashboards/minecraft/minecraft-overview.json"

if [[ ! -f "$source_file" ]]; then
  echo "error: missing dashboard source: $source_file" >&2
  exit 1
fi

python3 -m json.tool "$source_file" >/dev/null

if [[ -w "$(dirname "$target_file")" ]]; then
  install -m 0644 "$source_file" "$target_file"
else
  docker run --rm \
    --user 0:0 \
    --entrypoint sh \
    -v "$source_dir:/src:ro" \
    -v "$GRAFANA_ROOT:/dst" \
    "$GRAFANA_IMAGE" \
    -c 'mkdir -p /dst/dashboards/minecraft && cp /src/minecraft-overview.json /dst/dashboards/minecraft/minecraft-overview.json'
fi

curl -fsS -u "$GRAFANA_AUTH" -X POST "$GRAFANA_URL/api/admin/provisioning/dashboards/reload" >/dev/null

echo "grafana dashboard synced: $target_file"
