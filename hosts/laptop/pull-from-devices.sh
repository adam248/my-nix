#!/usr/bin/env bash
# Pull live /etc/nixos from jan-os and/or mike-os into each host's ./from-device.
#
# The two home WiFis are separate L3 networks (NETGEAR10 = 192.168.0.0/24,
# NETGEAR53 = 192.168.1.0/24). This desktop can only reach a laptop when both
# are on the same SSID. Hostnames are also flaky (mDNS / IPv6-only .lan), so
# we try known IPv4 addresses from each host README first.
#
# Usage:
#   ./pull-from-devices.sh              # both (skips unreachable)
#   ./pull-from-devices.sh jan-os       # one host
#   ./pull-from-devices.sh mike-os
#
# Overrides (optional):
#   JAN_HOST=adam@192.168.0.128 ./pull-from-devices.sh jan-os
#   MIKE_HOST=adam@192.168.1.215 ./pull-from-devices.sh mike-os
#
# Copies via a root-readable staging dir on the laptop (sudo password once per host).
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REMOTE_ETC="${LAPTOP_REMOTE_ETC:-/etc/nixos}"
SSH_USER="${LAPTOP_SSH_USER:-adam}"

# Observed IPv4s (see each host README). Prefer these over bare hostnames.
JAN_CANDIDATES=(
  "${JAN_HOST:-}"
  "${SSH_USER}@192.168.0.128"   # NETGEAR10
  "${SSH_USER}@jan-os"
  "${SSH_USER}@jan-os.local"
)
MIKE_CANDIDATES=(
  "${MIKE_HOST:-}"
  "${SSH_USER}@192.168.1.215"   # NETGEAR53
  "${SSH_USER}@192.168.0.166"   # NETGEAR10
  "${SSH_USER}@mike-os"
  "${SSH_USER}@mike-os.local"
)

usage() {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

# True if TCP/22 accepts a connection quickly (no auth).
ssh_reachable() {
  local host="$1"
  # Strip user@ for nc; keep host/IP only
  local addr="${host#*@}"
  # Force IPv4 when given a bare name that may prefer broken IPv6
  if command -v nc >/dev/null 2>&1; then
    nc -z -w 2 "$addr" 22 >/dev/null 2>&1
  else
    timeout 2 bash -c "echo >/dev/tcp/${addr}/22" >/dev/null 2>&1
  fi
}

pick_host() {
  local name="$1"
  shift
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

pull_one() {
  local name="$1"
  shift
  local dest="${SCRIPT_DIR}/${name}/from-device"
  local remote_stage="/tmp/${name}-etc-nixos-pull"
  local host

  echo "→ Resolve ${name}…"
  if ! host=$(pick_host "$name" "$@"); then
    echo "✗ ${name}: no reachable candidate (wrong WiFi subnet, or machine off)" >&2
    echo "  Desktop must share NETGEAR10 (192.168.0.x) or NETGEAR53 (192.168.1.x) with the laptop." >&2
    return 1
  fi
  echo "→ Using ${host}"

  mkdir -p "$dest"

  # Preserve tracked README across --delete sync
  local readme_backup=""
  if [[ -f "${dest}/README.md" ]]; then
    readme_backup=$(mktemp)
    cp "${dest}/README.md" "$readme_backup"
  fi

  echo "→ Stage ${REMOTE_ETC} on ${host} (sudo) → ${remote_stage}"
  # Prefer IPv4 for OpenSSH when the target is an IPv4 literal or short name
  local ssh_opts=(-o PreferredAuthentications=password,publickey -o ConnectTimeout=8)
  if [[ "$host" == *@*.*.*.* ]]; then
    ssh_opts+=(-4)
  fi

  ssh -tt "${ssh_opts[@]}" "$host" \
    "sudo rsync -a --delete '${REMOTE_ETC}/' '${remote_stage}/' && sudo chown -R \"\$(whoami):\$(id -gn)\" '${remote_stage}'"

  echo "→ Pull ${host}:${remote_stage}/ → ${dest}/"
  rsync -avh --delete \
    --exclude 'result' \
    --exclude 'README.md' \
    -e "ssh ${ssh_opts[*]}" \
    "${host}:${remote_stage}/" "${dest}/"

  if [[ -n "$readme_backup" && -f "$readme_backup" ]]; then
    cp "$readme_backup" "${dest}/README.md"
    rm -f "$readme_backup"
  fi

  echo "→ Done: ${name} → ${dest}"
  echo
}

TARGETS=()
if [[ $# -eq 0 ]]; then
  TARGETS=(jan-os mike-os)
else
  for arg in "$@"; do
    case "$arg" in
      -h|--help) usage 0 ;;
      jan-os|mike-os) TARGETS+=("$arg") ;;
      *)
        echo "Unknown host: $arg (expected jan-os or mike-os)" >&2
        usage 1
        ;;
    esac
  done
fi

ok=0
fail=0
pulled=()
for name in "${TARGETS[@]}"; do
  set +e
  case "$name" in
    jan-os)  pull_one jan-os  "${JAN_CANDIDATES[@]}" ;;
    mike-os) pull_one mike-os "${MIKE_CANDIDATES[@]}" ;;
  esac
  rc=$?
  set -e
  if [[ $rc -eq 0 ]]; then
    ok=$((ok + 1))
    pulled+=("$name")
  else
    fail=$((fail + 1))
  fi
done

if [[ ${#pulled[@]} -gt 0 ]]; then
  echo "Compare with git configs, e.g.:"
  for name in "${pulled[@]}"; do
    echo "  diff -u hosts/laptop/${name}/from-device/configuration.nix hosts/laptop/${name}/configuration.nix"
  done
fi

echo "Summary: ${ok} pulled, ${fail} skipped/failed"
[[ "$fail" -eq 0 ]]
