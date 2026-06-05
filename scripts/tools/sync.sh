#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

target="${1:-all}"

if [[ "$target" == "all" ]]; then
  for server in "${SERVERS[@]}"; do
    sync_server_config "$server"
  done
  sync_monitoring_config
elif [[ "$target" == "monitoring" || "$target" == "prometheus" ]]; then
  sync_monitoring_config
else
  sync_server_config "$target"
fi

echo "configuration synced: $target"
