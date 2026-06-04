#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

load_env

source_dir="$PROJECT_ROOT/tools/velocity-channel-chat/src/main/java"
build_dir="$PROJECT_ROOT/runtime/tmp/channel-chat-build"
target="$PROJECT_ROOT/artifacts/velocity/plugins/channel-chat-1.0.0.jar"

[[ -f "$PROJECT_ROOT/artifacts/velocity/server.jar" ]] || die "missing artifacts/velocity/server.jar"
[[ -d "$source_dir" ]] || die "missing source directory: $source_dir"

docker run --rm \
  --entrypoint sh \
  -v "$PROJECT_ROOT:/work" \
  -w /work \
  eclipse-temurin:21-jdk \
  -lc '
    set -e
    rm -rf runtime/tmp/channel-chat-build/classes
    mkdir -p runtime/tmp/channel-chat-build/classes artifacts/velocity/plugins
    javac \
      -cp artifacts/velocity/server.jar \
      -processor com.velocitypowered.api.plugin.ap.PluginAnnotationProcessor \
      -d runtime/tmp/channel-chat-build/classes \
      $(find tools/velocity-channel-chat/src/main/java -name "*.java" | sort)
    if [ -d i18n/channel-chat ]; then
      mkdir -p runtime/tmp/channel-chat-build/classes/i18n
      cp -a i18n/channel-chat runtime/tmp/channel-chat-build/classes/i18n/
    fi
    jar cf artifacts/velocity/plugins/channel-chat-1.0.0.jar \
      -C runtime/tmp/channel-chat-build/classes .
    chown -R '"$(id -u):$(id -g)"' runtime/tmp/channel-chat-build artifacts/velocity/plugins/channel-chat-1.0.0.jar
  '

echo "built: $target"
