#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

load_env
ensure_runtime_dirs

for server in "${CORE_SERVERS[@]}"; do
  sync_server_config "$server"
done
sync_server_config mirror
sync_monitoring_config

compose up -d --build "${CORE_SERVERS[@]}" mirror prometheus grafana node-exporter
