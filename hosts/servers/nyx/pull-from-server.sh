#!/usr/bin/env bash
# Pull live /etc/nixos from nyx into ./from-server for comparison.
#
# Usage:
#   ./pull-from-server.sh
#   NYX_HOST=adam@192.168.0.3 ./pull-from-server.sh
#
# Copies via a root-readable staging dir on nyx (needs your sudo password once).
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOST="${NYX_HOST:-adam@nyx.home}"
DEST="${SCRIPT_DIR}/from-server"
REMOTE_ETC="${NYX_REMOTE_ETC:-/etc/nixos}"
REMOTE_STAGE="${NYX_REMOTE_STAGE:-/tmp/nyx-etc-nixos-pull}"

mkdir -p "$DEST"

# Preserve tracked README across --delete sync
README_BACKUP=$(mktemp)
if [[ -f "${DEST}/README.md" ]]; then
  cp "${DEST}/README.md" "$README_BACKUP"
else
  README_BACKUP=""
fi

echo "→ Stage ${REMOTE_ETC} on ${HOST} (sudo) → ${REMOTE_STAGE}"
ssh -tt "$HOST" "sudo rsync -a --delete '${REMOTE_ETC}/' '${REMOTE_STAGE}/' && sudo chown -R \"\$(whoami):\$(id -gn)\" '${REMOTE_STAGE}'"

echo "→ Pull ${HOST}:${REMOTE_STAGE}/ → ${DEST}/"
rsync -avh --delete \
  --exclude 'result' \
  "${HOST}:${REMOTE_STAGE}/" "${DEST}/"

if [[ -n "$README_BACKUP" && -f "$README_BACKUP" ]]; then
  cp "$README_BACKUP" "${DEST}/README.md"
  rm -f "$README_BACKUP"
fi

echo "→ Done. Compare with:"
echo "  ${SCRIPT_DIR}/compare-with-server.sh"
echo "  ${SCRIPT_DIR}/compare-with-server.sh --all"
