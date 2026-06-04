#!/usr/bin/env sh

set -eu

cd /data

server_jar="${SERVER_JAR:-server.jar}"
start_script="${START_SCRIPT:-}"
memory="${MEMORY:-1G}"
java_flags="${JAVA_FLAGS:-}"
server_args="${SERVER_ARGS:-nogui}"
write_eula="${WRITE_EULA:-true}"

if [ "$write_eula" = "true" ]; then
  printf "eula=true\n" > eula.txt
fi

if [ -z "$start_script" ] && [ -f .server-start-script ]; then
  start_script="$(sed -n '1p' .server-start-script)"
fi

if [ -n "$start_script" ]; then
  if [ ! -f "$start_script" ]; then
    echo "error: missing start script: /data/$start_script" >&2
    exit 1
  fi

  set -- sh "$start_script"

  if [ -n "$server_args" ]; then
    # shellcheck disable=SC2086
    set -- "$@" $server_args
  fi

  exec "$@"
fi

if [ ! -f "$server_jar" ]; then
  echo "error: missing server jar: /data/$server_jar" >&2
  echo "place the jar under artifacts/<server>/server.jar and run scripts/tools/sync.sh" >&2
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
