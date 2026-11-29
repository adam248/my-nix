#!/usr/bin/env bash
# Push tracked configuration.nix to nyx /etc/nixos (safe default: that file only).
#
# Usage:
#   ./transfer_configs.sh              # scp configuration.nix only
#   ./transfer_configs.sh --switch     # same + nixos-rebuild switch
#   ./transfer_configs.sh --full       # rsync whole tree EXCEPT server-only dirs
#   NYX_HOST=adam@192.168.0.3 ./transfer_configs.sh --switch
#
# Does NOT delete certs/, secrets/, scripts/, or other live-only paths.
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOST="${NYX_HOST:-adam@nyx.home}"
REMOTE_ETC="${NYX_REMOTE_ETC:-/etc/nixos}"
DO_SWITCH=false
MODE="config" # config | full

usage() {
  sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -s|--switch) DO_SWITCH=true; shift ;;
    --full) MODE=full; shift ;;
    --host)
      HOST="${2:?--host needs a value (user@host)}"
      shift 2
      ;;
    -h|--help) usage 0 ;;
    *)
      echo "Unknown argument: $1" >&2
      usage 1
      ;;
  esac
done

ssh_sudo() {
  ssh -tt "$HOST" "$@"
}

LOCAL_CFG="${SCRIPT_DIR}/configuration.nix"
if [[ ! -f "$LOCAL_CFG" ]]; then
  echo "missing ${LOCAL_CFG}" >&2
  exit 1
fi

# Drift check: if from-server exists and git config is missing server-only markers, warn
if [[ -f "${SCRIPT_DIR}/from-server/configuration.nix" ]]; then
  if ! grep -q 'mergerfs-mover.nix\|services.frigate\|configurationLimit' "$LOCAL_CFG"; then
    echo "ERROR: local configuration.nix looks stale vs from-server (missing live markers)." >&2
    echo "  Run: ./pull-from-server.sh && merge, or restore from from-server/ first." >&2
    exit 1
  fi
fi

REMOTE_STAGE="${NYX_REMOTE_STAGE:-/tmp/nyx-nixos-push}"

if [[ "$MODE" == config ]]; then
  echo "→ Upload configuration.nix only → ${HOST}:${REMOTE_STAGE}/"
  ssh "$HOST" "mkdir -p '${REMOTE_STAGE}'"
  rsync -avh "$LOCAL_CFG" "${HOST}:${REMOTE_STAGE}/configuration.nix"

  echo "→ Install configuration.nix into ${REMOTE_ETC} (leaves certs/secrets/scripts alone)"
  ssh_sudo "sudo cp '${REMOTE_STAGE}/configuration.nix' '${REMOTE_ETC}/configuration.nix' && sudo chown root:root '${REMOTE_ETC}/configuration.nix'"
else
  echo "→ Full tree sync (excluding server-only + tooling paths) → ${HOST}:${REMOTE_STAGE}/"
  rsync -avh --delete \
    --exclude '.git/' \
    --exclude 'from-server/' \
    --exclude 'transfer_configs.sh' \
    --exclude 'pull-from-server.sh' \
    --exclude 'compare-with-server.sh' \
    --exclude 'README.md' \
    --exclude 'certs/' \
    --exclude 'secrets/' \
    --exclude 'scripts/' \
    --exclude 'result' \
    --exclude 'qbitpass.txt' \
    --exclude 'qBittorrent.conf' \
    --exclude 'mergerfs_cache_mover.log' \
    "${SCRIPT_DIR}/" "${HOST}:${REMOTE_STAGE}/"

  echo "→ Merge into ${REMOTE_ETC} without deleting server-only dirs"
  # No --delete on the server side
  ssh_sudo "sudo rsync -avh '${REMOTE_STAGE}/' '${REMOTE_ETC}/'"
fi

if [[ "$DO_SWITCH" == true ]]; then
  echo "→ nixos-rebuild switch on ${HOST}"
  ssh_sudo "sudo nixos-rebuild switch"
else
  echo "Copy done. Rebuild when ready:"
  echo "  ssh -tt ${HOST} 'sudo nixos-rebuild switch'"
  echo "  # or: $0 --switch"
fi
