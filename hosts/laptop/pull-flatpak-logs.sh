#!/usr/bin/env bash
# Pull flatpak-auto-update journal/status from jan-os and/or mike-os into
# each host's from-device/logs/ (overwrites previous pull for that host).
#
# Same dual-WiFi caveat as pull-from-devices.sh: laptop must share this SSID.
#
# Usage:
#   ./pull-flatpak-logs.sh              # both (skips unreachable)
#   ./pull-flatpak-logs.sh jan-os
#   ./pull-flatpak-logs.sh mike-os
#   ./pull-flatpak-logs.sh --since "7 days ago"
#
# Overrides:
#   JAN_HOST=adam@192.168.0.128 MIKE_HOST=adam@192.168.1.215 ./pull-flatpak-logs.sh
#   FLATPAK_LOG_SINCE="today" ./pull-flatpak-logs.sh
#
# Needs sudo on the laptop once (journal for the system unit).
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SSH_USER="${LAPTOP_SSH_USER:-adam}"
SINCE="${FLATPAK_LOG_SINCE:-30 days ago}"

JAN_CANDIDATES=(
  "${JAN_HOST:-}"
  "${SSH_USER}@192.168.0.128"
  "${SSH_USER}@jan-os"
  "${SSH_USER}@jan-os.local"
)
MIKE_CANDIDATES=(
  "${MIKE_HOST:-}"
  "${SSH_USER}@192.168.1.215"
  "${SSH_USER}@192.168.0.166"
  "${SSH_USER}@mike-os"
  "${SSH_USER}@mike-os.local"
)

usage() {
  sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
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

pull_logs() {
  local name="$1"
  shift
  local dest="${SCRIPT_DIR}/${name}/from-device/logs"
  local host
  local -a ssh_opts
  local pulled_at

  echo "→ Resolve ${name}…"
  if ! host=$(pick_host "$@"); then
    echo "✗ ${name}: no reachable candidate (wrong WiFi subnet, or machine off)" >&2
    return 1
  fi
  echo "→ Using ${host}"

  mapfile -t ssh_opts < <(ssh_opts_for "$host")
  mkdir -p "$dest"
  pulled_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)

  # Remote: upload a small collector script, then run it with a real TTY so sudo
  # can prompt (a stdin heredoc steals the TTY and breaks password entry).
  local remote_stage="/tmp/${name}-flatpak-logs-pull"
  local remote_helper="/tmp/${name}-flatpak-logs-collect.sh"
  local local_helper
  local_helper=$(mktemp)
  cat >"$local_helper" <<EOF
#!/usr/bin/env bash
set -euo pipefail
STAGE='${remote_stage}'
SINCE='${SINCE}'
PULLED_AT='${pulled_at}'
OWNER="\$(whoami):\$(id -gn)"
rm -rf "\$STAGE"
mkdir -p "\$STAGE"
{
  echo "host=\$(hostname)"
  echo "pulled_at=\$PULLED_AT"
  echo "since=\$SINCE"
  echo "unit=flatpak-auto-update.service"
} > "\$STAGE/meta.txt"
systemctl status flatpak-auto-update.service flatpak-auto-update.timer --no-pager -l \
  > "\$STAGE/status.txt" 2>&1 || true
systemctl show flatpak-auto-update.timer -p Id -p Unit -p LastTriggerUSec -p NextElapseUSecRealtime -p NextElapseUSecMonotonic --no-pager \
  > "\$STAGE/timer.txt" 2>&1 || true
journalctl -u flatpak-auto-update.service -t flatpak-auto-update \
  --since "\$SINCE" --no-pager -o short-iso \
  > "\$STAGE/journal.txt" 2>&1 || true
chown -R "\$OWNER" "\$STAGE"
EOF

  echo "→ Upload collector → ${host}:${remote_helper}"
  if ! rsync -avh -e "ssh ${ssh_opts[*]}" "$local_helper" "${host}:${remote_helper}"; then
    rm -f "$local_helper"
    echo "✗ ${name}: upload failed (SSH/rsync)" >&2
    return 1
  fi
  rm -f "$local_helper"

  echo "→ Collect journal/status on ${host} (sudo) → ${remote_stage}"
  if ! ssh -tt "${ssh_opts[@]}" "$host" "sudo bash '${remote_helper}'"; then
    echo "✗ ${name}: remote collect failed (SSH/sudo)" >&2
    return 1
  fi

  echo "→ Pull ${host}:${remote_stage}/ → ${dest}/"
  # Do not --delete the whole logs/ tree (would wipe archive/)
  if ! rsync -avh \
    -e "ssh ${ssh_opts[*]}" \
    "${host}:${remote_stage}/" "${dest}/"; then
    echo "✗ ${name}: pull failed (SSH/rsync)" >&2
    return 1
  fi

  # Keep a dated copy alongside the latest overwrite set
  local archive="${dest}/archive/${pulled_at}"
  mkdir -p "$archive"
  for f in meta.txt status.txt timer.txt journal.txt; do
    [[ -f "${dest}/${f}" ]] && cp -a "${dest}/${f}" "${archive}/${f}"
  done

  if [[ ! -f "${dest}/journal.txt" ]] \
    || [[ ! -f "${dest}/meta.txt" ]] \
    || ! grep -q "pulled_at=${pulled_at}" "${dest}/meta.txt" 2>/dev/null \
    || grep -q 'a password is required' "${dest}/status.txt" 2>/dev/null; then
    echo "✗ ${name}: log collect failed (stale/missing logs or sudo denied). Re-run in your terminal." >&2
    return 1
  fi

  echo "→ Done: ${name} → ${dest} (since: ${SINCE})"
  local lines
  lines=$(wc -l < "${dest}/journal.txt")
  echo "  journal lines: ${lines}"
  if grep -q 'RUN END' "${dest}/journal.txt" 2>/dev/null; then
    echo "  last RUN END:"
    grep 'RUN END' "${dest}/journal.txt" | tail -n 3 | sed 's/^/    /'
  else
    echo "  (no RUN END lines in window — service may not have run yet)"
  fi
  echo
}

TARGETS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage 0 ;;
    --since)
      SINCE="${2:?--since needs a journalctl time value}"
      shift 2
      ;;
    jan-os|mike-os) TARGETS+=("$1"); shift ;;
    *)
      echo "Unknown argument: $1" >&2
      usage 1
      ;;
  esac
done

if [[ ${#TARGETS[@]} -eq 0 ]]; then
  TARGETS=(jan-os mike-os)
fi

ok=0
fail=0
for name in "${TARGETS[@]}"; do
  set +e
  case "$name" in
    jan-os)  pull_logs jan-os  "${JAN_CANDIDATES[@]}" ;;
    mike-os) pull_logs mike-os "${MIKE_CANDIDATES[@]}" ;;
  esac
  rc=$?
  set -e
  if [[ $rc -eq 0 ]]; then
    ok=$((ok + 1))
  else
    fail=$((fail + 1))
  fi
done

echo "Summary: ${ok} pulled, ${fail} skipped/failed"
echo "Logs under: hosts/laptop/<host>/from-device/logs/"
[[ "$fail" -eq 0 ]]
