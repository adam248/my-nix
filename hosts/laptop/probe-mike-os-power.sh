#!/usr/bin/env bash
# Probe how AC / mains / USB-C power presents on mike-os (sysfs + optional upower).
#
# Use this to tune deny-hibernate-on-ac (git-bug f2b11b1). Same dual-WiFi caveat
# as the other laptop scripts: machine must share this SSID.
#
# Usage:
#   ./probe-mike-os-power.sh              # print to terminal
#   ./probe-mike-os-power.sh --save       # also write mike-os/from-device/power-probe.txt
#
# Overrides:
#   MIKE_HOST=adam@192.168.1.215 ./probe-mike-os-power.sh
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SSH_USER="${LAPTOP_SSH_USER:-adam}"
SAVE=0

MIKE_CANDIDATES=(
  "${MIKE_HOST:-}"
  "${SSH_USER}@192.168.1.215"
  "${SSH_USER}@192.168.0.166"
  "${SSH_USER}@mike-os"
  "${SSH_USER}@mike-os.local"
)

usage() {
  sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

ssh_reachable() {
  local host="$1"
  local addr="${host#*@}"
  if command -v nc >/dev/null 2>&1; then
    nc -z -w 2 "$addr" 22 >/dev/null 2>&1
  else
    timeout 2 bash -c "echo >/dev/tcp/${addr}/22" >/dev/null 2>&1
  fi
}

pick_host() {
  local cand
  for cand in "$@"; do
    [[ -z "$cand" ]] && continue
    if ssh_reachable "$cand"; then
      echo "$cand"
      return 0
    fi
    echo "  (skip unreachable: ${cand})" >&2
  done
  return 1
}

ssh_opts_for() {
  local host="$1"
  local opts=(-o ConnectTimeout=8)
  if [[ "$host" == *@*.*.*.* ]]; then
    opts+=(-4)
  fi
  printf '%s\n' "${opts[@]}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage 0 ;;
    --save) SAVE=1; shift ;;
    *)
      echo "Unknown argument: $1" >&2
      usage 1
      ;;
  esac
done

echo "→ Resolve mike-os…"
if ! host=$(pick_host "${MIKE_CANDIDATES[@]}"); then
  echo "✗ mike-os: no reachable candidate (wrong WiFi subnet, or machine off)" >&2
  exit 1
fi
echo "→ Using ${host}"

mapfile -t ssh_opts < <(ssh_opts_for "$host")

# Remote probe — no sudo needed for sysfs power_supply
REMOTE_SCRIPT=$(cat <<'EOF'
set -euo pipefail
echo "===== meta ====="
echo "host=$(hostname)"
echo "probed_at=$(date -Is)"
echo "uname=$(uname -r)"
echo

echo "===== /sys/class/power_supply (summary) ====="
shopt -s nullglob
supplies=(/sys/class/power_supply/*)
if [[ ${#supplies[@]} -eq 0 ]]; then
  echo "(none found)"
else
  printf '%-40s %-10s %-8s %-14s %s\n' "PATH" "TYPE" "ONLINE" "STATUS" "OTHER"
  for psy in "${supplies[@]}"; do
    [[ -d "$psy" ]] || continue
    typ="-"; online="-"; status="-"
    [[ -f "$psy/type" ]] && typ=$(tr -d '\n' < "$psy/type")
    [[ -f "$psy/online" ]] && online=$(tr -d '\n' < "$psy/online")
    [[ -f "$psy/status" ]] && status=$(tr -d '\n' < "$psy/status")
    extra=""
    [[ -f "$psy/present" ]] && extra+="present=$(tr -d '\n' < "$psy/present") "
    [[ -f "$psy/capacity" ]] && extra+="capacity=$(tr -d '\n' < "$psy/capacity")% "
    [[ -f "$psy/scope" ]] && extra+="scope=$(tr -d '\n' < "$psy/scope") "
    printf '%-40s %-10s %-8s %-14s %s\n' "$psy" "$typ" "$online" "$status" "$extra"
  done
fi
echo

echo "===== /sys/class/power_supply (uevent + key attrs) ====="
for psy in "${supplies[@]:-}"; do
  [[ -d "$psy" ]] || continue
  echo "--- $psy ---"
  if [[ -f "$psy/uevent" ]]; then
    cat "$psy/uevent"
  fi
  for attr in type online status present capacity voltage_now current_now \
              manufacturer model_name serial_number technology scope \
              usb_type input_power_limit; do
    if [[ -f "$psy/$attr" ]]; then
      printf '  %s=%s\n' "$attr" "$(tr -d '\n' < "$psy/$attr")"
    fi
  done
  echo
done

echo "===== deny-hibernate-on-ac dry-run (if deployed) ====="
if command -v deny-hibernate-on-ac >/dev/null 2>&1; then
  set +e
  deny-hibernate-on-ac
  rc=$?
  set -e
  echo "deny-hibernate-on-ac exit=$rc  (1=plugged/refuse hibernate, 0=allow)"
else
  echo "(deny-hibernate-on-ac not on PATH — redeploy mike-os config with Attempt 2 first)"
fi
echo

echo "===== upower (if available) ====="
if command -v upower >/dev/null 2>&1; then
  upower -e 2>/dev/null || true
  echo
  upower -d 2>/dev/null | head -n 120 || true
else
  echo "(upower not installed)"
fi
echo

echo "===== interpretation hints ====="
echo "Plugged-in for deny-hibernate-on-ac = any supply with type!=Battery AND online=1"
echo "USB-C PD often shows type=USB (not Mains). Batteries usually have status=Charging when AC is in."
EOF
)

echo "→ Probe power supplies on ${host}…"
out=$(ssh "${ssh_opts[@]}" "$host" "bash -s" <<<"$REMOTE_SCRIPT")
printf '%s\n' "$out"

if [[ "$SAVE" -eq 1 ]]; then
  dest_dir="${SCRIPT_DIR}/mike-os/from-device"
  mkdir -p "$dest_dir"
  dest="${dest_dir}/power-probe.txt"
  printf '%s\n' "$out" >"$dest"
  echo
  echo "→ Saved ${dest}"
fi
