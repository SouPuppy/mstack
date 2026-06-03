#!/usr/bin/env sh

set -eu

cd /data

server_jar="${SERVER_JAR:-server.jar}"
memory="${MEMORY:-1G}"
java_flags="${JAVA_FLAGS:-}"
server_args="${SERVER_ARGS:-nogui}"
write_eula="${WRITE_EULA:-true}"

if [ "$write_eula" = "true" ]; then
  printf "eula=true\n" > eula.txt
fi

if [ ! -f "$server_jar" ]; then
  echo "error: missing server jar: /data/$server_jar" >&2
  echo "place the jar under artifacts/<server>/server.jar and run scripts/ops/sync.sh" >&2
  exit 1
fi

set -- java "-Xms${memory}" "-Xmx${memory}"

if [ -n "$java_flags" ]; then
  # shellcheck disable=SC2086
  set -- "$@" $java_flags
fi

set -- "$@" -jar "$server_jar"

if [ -n "$server_args" ]; then
  # shellcheck disable=SC2086
  set -- "$@" $server_args
fi

exec "$@"
