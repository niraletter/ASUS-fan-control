#!/usr/bin/env bash
set -euo pipefail

ASUS_EC_BIN="/usr/local/bin/asus-fan-control-ec"
STATE_FILE="${XDG_RUNTIME_DIR:-/tmp}/niraletter-fan-control.ec"

find_hwmon_by_name() {
  local target="$1"
  local d name
  for d in /sys/class/hwmon/hwmon*; do
    [[ -r "$d/name" ]] || continue
    name="$(<"$d/name")"
    if [[ "$name" == "$target" ]]; then
      printf '%s\n' "$d"
      return 0
    fi
  done
  return 1
}

asus_ec_available() {
  [[ -x "$ASUS_EC_BIN" ]] && sudo -n "$ASUS_EC_BIN" --help >/dev/null 2>&1
}

nbfc_available() {
  command -v nbfc >/dev/null 2>&1 && systemctl is-active --quiet nbfc_service 2>/dev/null
}

read_asus_ec_live() {
  local info auto target
  info="$(sudo -n "$ASUS_EC_BIN" fan-info 2>/dev/null || true)"
  auto="1"
  target="-1"
  if printf '%s\n' "$info" | grep -q 'Fan control: Manual'; then
    auto="0"
    target="$(printf '%s\n' "$info" | sed -n 's/.*PWM duty:.*(\([0-9]\+\)%).*/\1/p' | head -n 1)"
    [[ -n "$target" ]] || target="-1"
  fi
  printf '%s %s\n' "$auto" "$target" > "$STATE_FILE"
  printf '%s %s\n' "$auto" "$target"
}

cmd="${1:-status}"

case "$cmd" in
  status)
    query_ec=0
    if [[ "${2:-}" == "--ec" ]]; then
      query_ec=1
    fi

    asus_hwmon="$(find_hwmon_by_name asus || true)"
    core_hwmon="$(find_hwmon_by_name coretemp || true)"
    nvme_hwmon="$(find_hwmon_by_name nvme || true)"

    rpm="-1"
    if [[ -n "$asus_hwmon" && -r "$asus_hwmon/fan1_input" ]]; then
      rpm="$(cat "$asus_hwmon/fan1_input" 2>/dev/null || printf -- '-1')"
    fi

    cpu_temp="-1"
    if [[ -n "$core_hwmon" && -r "$core_hwmon/temp1_input" ]]; then
      raw_cpu="$(cat "$core_hwmon/temp1_input" 2>/dev/null || printf -- '-1')"
      if [[ "$raw_cpu" =~ ^[0-9]+$ ]]; then
        cpu_temp="$(( (raw_cpu + 500) / 1000 ))"
      fi
    fi

    nvme_temp="-1"
    if [[ -n "$nvme_hwmon" && -r "$nvme_hwmon/temp1_input" ]]; then
      raw_nvme="$(cat "$nvme_hwmon/temp1_input" 2>/dev/null || printf -- '-1')"
      if [[ "$raw_nvme" =~ ^[0-9]+$ ]]; then
        nvme_temp="$(( (raw_nvme + 500) / 1000 ))"
      fi
    fi

    profile="unknown"
    if [[ -r /sys/firmware/acpi/platform_profile ]]; then
      profile="$(cat /sys/firmware/acpi/platform_profile 2>/dev/null || printf 'unknown')"
    fi

    ec_backend="none"
    ec_auto="1"
    ec_target="-1"
    if [[ -x "$ASUS_EC_BIN" ]]; then
      ec_backend="asus-ec"
      if (( query_ec == 1 )) || [[ ! -r "$STATE_FILE" ]]; then
        read -r ec_auto ec_target < <(read_asus_ec_live)
      else
        read -r ec_auto ec_target < "$STATE_FILE" || { ec_auto="1"; ec_target="-1"; }
      fi
    elif nbfc_available; then
      ec_backend="nbfc"
      nbfc_out="$(nbfc status -a 2>/dev/null || true)"
      if printf '%s\n' "$nbfc_out" | grep -qiE 'Auto control enabled[[:space:]]*:[[:space:]]*false'; then
        ec_auto="0"
      fi
      target_val="$(printf '%s\n' "$nbfc_out" | awk -F: '/Target fan speed/ {gsub(/[^0-9.]/, "", $2); print int($2+0.5); exit}')"
      if [[ -n "$target_val" ]]; then
        ec_target="$target_val"
      fi
    fi

    printf 'rpm=%s\n' "$rpm"
    printf 'cpu_temp=%s\n' "$cpu_temp"
    printf 'nvme_temp=%s\n' "$nvme_temp"
    printf 'profile=%s\n' "$profile"
    printf 'ec_backend=%s\n' "$ec_backend"
    printf 'ec_auto=%s\n' "$ec_auto"
    printf 'ec_target=%s\n' "$ec_target"
    ;;

  profile)
    target="${2:-}"
    case "$target" in
      quiet)
        asus_name="Quiet"
        ttp_val="2"
        ;;
      balanced)
        asus_name="Balanced"
        ttp_val="0"
        ;;
      performance)
        asus_name="Performance"
        ttp_val="1"
        ;;
      *)
        echo "Invalid profile: $target" >&2
        exit 2
        ;;
    esac

    # Use asusctl / throttle_thermal_policy only — never touch powerprofilesctl
    if command -v asusctl >/dev/null 2>&1; then
      asusctl profile set "$asus_name"
    elif [[ -w /sys/devices/platform/asus-nb-wmi/throttle_thermal_policy ]]; then
      printf '%s\n' "$ttp_val" > /sys/devices/platform/asus-nb-wmi/throttle_thermal_policy
    else
      echo "No ASUS thermal profile interface available" >&2
      exit 1
    fi
    ;;

  ec-speed)
    val="${2:-}"
    if [[ -x "$ASUS_EC_BIN" ]]; then
      if [[ "$val" == "auto" ]]; then
        sudo -n "$ASUS_EC_BIN" setp -1
        printf '1 -1\n' > "$STATE_FILE"
      elif [[ "$val" =~ ^[0-9]+$ ]] && (( val >= 0 && val <= 100 )); then
        sudo -n "$ASUS_EC_BIN" setp "$val"
        printf '0 %s\n' "$val" > "$STATE_FILE"
      else
        echo "Invalid speed: $val" >&2
        exit 2
      fi
    elif nbfc_available; then
      if [[ "$val" == "auto" ]]; then
        nbfc set -a
      elif [[ "$val" =~ ^[0-9]+$ ]] && (( val >= 0 && val <= 100 )); then
        nbfc set -s "$val"
      else
        echo "Invalid speed: $val" >&2
        exit 2
      fi
    else
      echo "No EC fan backend available" >&2
      exit 1
    fi
    ;;

  *)
    echo "Usage: $0 {status [--ec]|profile <quiet|balanced|performance>|ec-speed <auto|0-100>}" >&2
    exit 2
    ;;
esac
