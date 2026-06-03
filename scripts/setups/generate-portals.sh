#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../_lib/common.sh"

load_env

service_is_running lobby || die "lobby is not running"

PORTAL_SOURCE_DIR="$PROJECT_ROOT/servers/lobby/config/plugins/AdvancedPortals/portals"
[[ -d "$PORTAL_SOURCE_DIR" ]] || die "missing portal source directory: $PORTAL_SOURCE_DIR"

# Paper runs as root in the container, so plugin data can become root-owned on
# the host. Normalize only the directories this script needs to sync.
compose exec -T lobby sh -lc \
  "chown -R $(id -u):$(id -g) /data/plugins/AdvancedPortals /data/world/datapacks 2>/dev/null || true" \
  >/dev/null

sync_server_config lobby

lobby_rcon() {
  rcon lobby "$@"
}

parse_portal_yaml() {
  local file="$1"

  awk '
    function strip(value) {
      sub(/^[[:space:]]+/, "", value)
      sub(/[[:space:]]+$/, "", value)
      sub(/^'\''/, "", value)
      sub(/'\''$/, "", value)
      return value
    }

    /^args:/ { section = "args"; next }
    /^maxLoc:/ { section = "max"; next }
    /^minLoc:/ { section = "min"; next }
    /^[^[:space:]]/ { section = ""; arg = "" }

    section == "args" && /^[[:space:]]+[A-Za-z0-9_]+:/ {
      arg = $1
      sub(/:$/, "", arg)
      next
    }

    section == "args" && /^[[:space:]]*-[[:space:]]*/ {
      value = $0
      sub(/^[[:space:]]*-[[:space:]]*/, "", value)
      if (arg != "") {
        print "arg_" arg "\t" strip(value)
      }
      next
    }

    section == "max" && /^[[:space:]]+posX:/ { print "max_x\t" $2; next }
    section == "max" && /^[[:space:]]+posY:/ { print "max_y\t" $2; next }
    section == "max" && /^[[:space:]]+posZ:/ { print "max_z\t" $2; next }
    section == "max" && /^[[:space:]]+worldName:/ { print "max_world\t" $2; next }
    section == "min" && /^[[:space:]]+posX:/ { print "min_x\t" $2; next }
    section == "min" && /^[[:space:]]+posY:/ { print "min_y\t" $2; next }
    section == "min" && /^[[:space:]]+posZ:/ { print "min_z\t" $2; next }
    section == "min" && /^[[:space:]]+worldName:/ { print "min_world\t" $2; next }
  ' "$file"
}

lowercase() {
  printf "%s" "$1" | tr "[:upper:]" "[:lower:]"
}

uppercase() {
  printf "%s" "$1" | tr "[:lower:]" "[:upper:]"
}

sorted_range() {
  local first="$1"
  local second="$2"

  if ((first <= second)); then
    printf "%s %s\n" "$first" "$second"
  else
    printf "%s %s\n" "$second" "$first"
  fi
}

style_from_message() {
  local message="$1"
  local floor_block="minecraft:white_concrete"
  local label_color="white"

  case "$message" in
    "&0"*) floor_block="minecraft:black_concrete"; label_color="black" ;;
    "&1"*) floor_block="minecraft:blue_concrete"; label_color="dark_blue" ;;
    "&2"*) floor_block="minecraft:green_concrete"; label_color="dark_green" ;;
    "&3"*) floor_block="minecraft:cyan_concrete"; label_color="dark_aqua" ;;
    "&4"*) floor_block="minecraft:red_concrete"; label_color="dark_red" ;;
    "&5"*) floor_block="minecraft:purple_concrete"; label_color="dark_purple" ;;
    "&6"*) floor_block="minecraft:orange_concrete"; label_color="gold" ;;
    "&7"*) floor_block="minecraft:light_gray_concrete"; label_color="gray" ;;
    "&8"*) floor_block="minecraft:gray_concrete"; label_color="dark_gray" ;;
    "&9"*) floor_block="minecraft:blue_concrete"; label_color="blue" ;;
    "&a"*) floor_block="minecraft:green_concrete"; label_color="green" ;;
    "&b"*) floor_block="minecraft:light_blue_concrete"; label_color="aqua" ;;
    "&c"*) floor_block="minecraft:red_concrete"; label_color="red" ;;
    "&d"*) floor_block="minecraft:purple_concrete"; label_color="light_purple" ;;
    "&e"*) floor_block="minecraft:yellow_concrete"; label_color="yellow" ;;
  esac

  printf "%s\t%s\n" "$floor_block" "$label_color"
}

trigger_block_for_axis() {
  local trigger="$1"
  local axis="$2"
  local trigger_lower

  trigger_lower="$(lowercase "$trigger")"
  case "$trigger_lower" in
    nether_portal) printf "minecraft:nether_portal[axis=%s]\n" "$axis" ;;
    water) printf "minecraft:water\n" ;;
    end_portal) printf "minecraft:end_portal\n" ;;
    end_gateway) printf "minecraft:end_gateway\n" ;;
    minecraft:*) printf "%s\n" "$trigger_lower" ;;
    *) printf "minecraft:%s\n" "$trigger_lower" ;;
  esac
}

summon_label() {
  local x="$1"
  local y="$2"
  local z="$3"
  local label="$4"
  local label_color="$5"
  local nbt

  printf -v nbt \
    "{text:'{\"text\":\"%s\",\"color\":\"%s\",\"bold\":true}',billboard:\"center\",alignment:\"center\",see_through:1b,background:0,shadow:1b,Tags:[\"lobby_portal_label\"]}" \
    "$label" "$label_color"

  lobby_rcon execute in minecraft:overworld run summon minecraft:text_display "$x" "$y" "$z" "$nbt"
}

rebuild_portal() {
  local file="$1"
  local key value
  local portal_name="" target="" trigger="NETHER_PORTAL" message=""
  local min_x="" min_y="" min_z="" max_x="" max_y="" max_z=""
  local min_world="" max_world=""
  local floor_block label_color label
  local frame_min frame_max bottom_y top_y trigger_block
  local floor_a floor_b floor_min floor_max label_x label_y label_z axis

  while IFS=$'\t' read -r key value; do
    case "$key" in
      arg_name) [[ -z "$portal_name" ]] && portal_name="$value" ;;
      arg_bungee) [[ -z "$target" ]] && target="$value" ;;
      arg_triggerblock) [[ -z "$trigger" || "$trigger" == "NETHER_PORTAL" ]] && trigger="$value" ;;
      arg_message) [[ -z "$message" ]] && message="$value" ;;
      min_x) min_x="$value" ;;
      min_y) min_y="$value" ;;
      min_z) min_z="$value" ;;
      min_world) min_world="$value" ;;
      max_x) max_x="$value" ;;
      max_y) max_y="$value" ;;
      max_z) max_z="$value" ;;
      max_world) max_world="$value" ;;
    esac
  done < <(parse_portal_yaml "$file")

  [[ -n "$portal_name" ]] || portal_name="$(basename "$file" .yaml)"
  [[ -n "$target" ]] || target="${portal_name#portal_}"
  [[ -n "$min_x" && -n "$min_y" && -n "$min_z" ]] || die "missing minLoc in $file"
  [[ -n "$max_x" && -n "$max_y" && -n "$max_z" ]] || die "missing maxLoc in $file"
  [[ "$min_world" == "$max_world" ]] || die "portal crosses worlds: $file"
  [[ "$min_world" == "world" ]] || die "unsupported lobby world '$min_world' in $file"

  IFS=$'\t' read -r floor_block label_color < <(style_from_message "$message")
  label="$(uppercase "$target")"
  bottom_y=$((min_y - 1))
  top_y=$((max_y + 1))
  label_y=$((top_y + 2))

  if [[ "$min_z" == "$max_z" ]]; then
    axis="x"
    frame_min=$((min_x - 1))
    frame_max=$((max_x + 1))
    trigger_block="$(trigger_block_for_axis "$trigger" "$axis")"
    label_x=$(((min_x + max_x) / 2))
    label_z="$min_z"

    lobby_rcon execute in minecraft:overworld run fill "$frame_min" "$bottom_y" "$min_z" "$frame_max" "$bottom_y" "$min_z" minecraft:obsidian
    lobby_rcon execute in minecraft:overworld run fill "$frame_min" "$top_y" "$min_z" "$frame_max" "$top_y" "$min_z" minecraft:obsidian
    lobby_rcon execute in minecraft:overworld run fill "$frame_min" "$min_y" "$min_z" "$frame_min" "$max_y" "$min_z" minecraft:obsidian
    lobby_rcon execute in minecraft:overworld run fill "$frame_max" "$min_y" "$min_z" "$frame_max" "$max_y" "$min_z" minecraft:obsidian
    lobby_rcon execute in minecraft:overworld run fill "$min_x" "$min_y" "$min_z" "$max_x" "$max_y" "$max_z" "$trigger_block"

    if ((min_z > 0)); then
      floor_a=$((min_z - 4))
      floor_b=$((min_z - 2))
    else
      floor_a=$((min_z + 2))
      floor_b=$((min_z + 4))
    fi
    read -r floor_min floor_max < <(sorted_range "$floor_a" "$floor_b")
    lobby_rcon execute in minecraft:overworld run fill "$frame_min" "$bottom_y" "$floor_min" "$frame_max" "$bottom_y" "$floor_max" "$floor_block"
    summon_label "$label_x" "$label_y" "$label_z" "$label" "$label_color"
  elif [[ "$min_x" == "$max_x" ]]; then
    axis="z"
    frame_min=$((min_z - 1))
    frame_max=$((max_z + 1))
    trigger_block="$(trigger_block_for_axis "$trigger" "$axis")"
    label_x="$min_x"
    label_z=$(((min_z + max_z) / 2))

    lobby_rcon execute in minecraft:overworld run fill "$min_x" "$bottom_y" "$frame_min" "$min_x" "$bottom_y" "$frame_max" minecraft:obsidian
    lobby_rcon execute in minecraft:overworld run fill "$min_x" "$top_y" "$frame_min" "$min_x" "$top_y" "$frame_max" minecraft:obsidian
    lobby_rcon execute in minecraft:overworld run fill "$min_x" "$min_y" "$frame_min" "$min_x" "$max_y" "$frame_min" minecraft:obsidian
    lobby_rcon execute in minecraft:overworld run fill "$min_x" "$min_y" "$frame_max" "$min_x" "$max_y" "$frame_max" minecraft:obsidian
    lobby_rcon execute in minecraft:overworld run fill "$min_x" "$min_y" "$min_z" "$max_x" "$max_y" "$max_z" "$trigger_block"

    if ((min_x > 0)); then
      floor_a=$((min_x - 4))
      floor_b=$((min_x - 2))
    else
      floor_a=$((min_x + 2))
      floor_b=$((min_x + 4))
    fi
    read -r floor_min floor_max < <(sorted_range "$floor_a" "$floor_b")
    lobby_rcon execute in minecraft:overworld run fill "$floor_min" "$bottom_y" "$frame_min" "$floor_max" "$bottom_y" "$frame_max" "$floor_block"
    summon_label "$label_x" "$label_y" "$label_z" "$label" "$label_color"
  else
    die "unsupported portal shape in $file; minLoc/maxLoc must define a flat X/Y or Z/Y plane"
  fi

  echo "rebuilt $portal_name -> $target"
}

lobby_rcon execute in minecraft:overworld run kill "@e[type=minecraft:text_display,tag=lobby_portal_label]" >/dev/null || true

shopt -s nullglob
portal_files=("$PORTAL_SOURCE_DIR"/*.yaml)
shopt -u nullglob

[[ "${#portal_files[@]}" -gt 0 ]] || die "no portal YAML files found in $PORTAL_SOURCE_DIR"

for portal_file in "${portal_files[@]}"; do
  rebuild_portal "$portal_file"
done

lobby_rcon portal reload
lobby_rcon save-all flush

echo "lobby portals rebuilt from ${#portal_files[@]} portal definition(s)"
