#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

load_env

echo "bootstrap: fetch artifacts"
"$PROJECT_ROOT/scripts/tools/fetch-artifacts.sh" "$@"

echo
echo "bootstrap: build local Java runner image"
"$PROJECT_ROOT/scripts/ops/build.sh"

echo
echo "bootstrap: sync configuration and artifacts"
"$PROJECT_ROOT/scripts/ops/sync.sh" all

echo
echo "bootstrap: run diagnostics"
"$PROJECT_ROOT/scripts/utils/diagnose.sh"

echo
echo "bootstrap completed"
