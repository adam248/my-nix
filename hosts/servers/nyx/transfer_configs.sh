#!/usr/bin/env bash
# Push tracked configuration.nix (+ vendor/) to nyx /etc/nixos.
#
# Usage:
#   ./transfer_configs.sh              # configuration.nix + vendor/
#   ./transfer_configs.sh --test       # same + nixos-rebuild test  (preferred)
#   ./transfer_configs.sh --switch     # same + nixos-rebuild switch (after test OK)
#   ./transfer_configs.sh --full       # rsync whole tree EXCEPT server-only dirs
#   NYX_HOST=adam@192.168.0.3 ./transfer_configs.sh --test
#
# On nyx: always --test first so a reboot rolls back if the new config is broken.
# Only --switch after a successful test.
# Does NOT delete certs/, secrets/, scripts/, or other live-only paths.
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOST="${NYX_HOST:-adam@nyx.home}"
REMOTE_ETC="${NYX_REMOTE_ETC:-/etc/nixos}"
REBUILD="" # test | switch | empty
MODE="config" # config | full

usage() {
  sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -t|--test) REBUILD=test; shift ;;
    -s|--switch) REBUILD=switch; shift ;;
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
  echo "→ Upload configuration.nix + vendor/ → ${HOST}:${REMOTE_STAGE}/"
  ssh "$HOST" "mkdir -p '${REMOTE_STAGE}'"
  rsync -avh "$LOCAL_CFG" "${HOST}:${REMOTE_STAGE}/configuration.nix"
  if [[ -d "${SCRIPT_DIR}/vendor" ]]; then
    rsync -avh --delete "${SCRIPT_DIR}/vendor/" "${HOST}:${REMOTE_STAGE}/vendor/"
  fi

  echo "→ Install into ${REMOTE_ETC} (leaves certs/secrets/scripts alone)"
  ssh_sudo "sudo cp '${REMOTE_STAGE}/configuration.nix' '${REMOTE_ETC}/configuration.nix' && sudo chown root:root '${REMOTE_ETC}/configuration.nix'"
  if [[ -d "${SCRIPT_DIR}/vendor" ]]; then
    ssh_sudo "sudo mkdir -p '${REMOTE_ETC}/vendor' && sudo rsync -avh --delete '${REMOTE_STAGE}/vendor/' '${REMOTE_ETC}/vendor/'"
  fi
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

if [[ "$REBUILD" == test ]]; then
  echo "→ nixos-rebuild test on ${HOST} (reboot rolls back if this generation is bad)"
  ssh_sudo "sudo nixos-rebuild test"
elif [[ "$REBUILD" == switch ]]; then
  echo "→ nixos-rebuild switch on ${HOST} (boot generation; use only after a good --test)"
  ssh_sudo "sudo nixos-rebuild switch"
else
  echo "Copy done. On nyx always test first (reboot auto-rolls back if broken):"
  echo "  $0 --test"
  echo "  # after it looks good:"
  echo "  $0 --switch"
  echo "  # or: ssh -tt ${HOST} 'sudo nixos-rebuild test'"
fi
