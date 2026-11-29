#!/usr/bin/env bash
# Diff tracked nyx config in git vs the last pull in ./from-server.
#
# Usage:
#   ./compare-with-server.sh           # configuration.nix only
#   ./compare-with-server.sh --all     # every differing path
#   ./compare-with-server.sh --pull    # pull first, then compare configuration.nix
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LOCAL_ROOT="$SCRIPT_DIR"
SERVER_ROOT="${SCRIPT_DIR}/from-server"
MODE="config" # config | all

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --all) MODE=all; shift ;;
    --pull)
      "${SCRIPT_DIR}/pull-from-server.sh"
      shift
      ;;
    -h|--help) usage 0 ;;
    *)
      echo "Unknown argument: $1" >&2
      usage 1
      ;;
  esac
done

if [[ ! -f "${SERVER_ROOT}/configuration.nix" ]]; then
  echo "No pull found at ${SERVER_ROOT}/configuration.nix" >&2
  echo "Run: ${SCRIPT_DIR}/pull-from-server.sh" >&2
  exit 1
fi

DIFFDIR=$(mktemp -d)
trap 'rm -rf "$DIFFDIR"' EXIT

echo "Local (git):   ${LOCAL_ROOT}"
echo "Server pull:   ${SERVER_ROOT}"
echo

if [[ "$MODE" == config ]]; then
  OUT="${DIFFDIR}/configuration.nix.diff"
  if diff -u \
    --label "from-server/configuration.nix (live nyx)" \
    --label "configuration.nix (git)" \
    "${SERVER_ROOT}/configuration.nix" \
    "${LOCAL_ROOT}/configuration.nix" \
    >"$OUT"; then
    echo "configuration.nix: identical"
  else
    echo "configuration.nix: DIFFERS ($(wc -l <"$OUT") diff lines)"
    echo "---"
    # Show a useful head; full file path for deeper review
    FULL="${SCRIPT_DIR}/from-server/configuration.nix.diff"
    cp "$OUT" "$FULL"
    head -n 120 "$OUT"
    if [[ $(wc -l <"$OUT") -gt 120 ]]; then
      echo "..."
      echo "(full diff written to ${FULL})"
    fi
    exit 1
  fi
else
  # Paths present only on server / only in git / content diffs
  echo "=== Only on server (from-server), not in git tree ==="
  # Compare basenames relative to roots; ignore README and generated pull artifacts
  comm -23 \
    <(cd "$SERVER_ROOT" && find . -type f ! -name 'README.md' ! -name '*.diff' ! -name 'result' | sort) \
    <(cd "$LOCAL_ROOT" && find . -type f \
        ! -path './from-server/*' \
        ! -name 'pull-from-server.sh' \
        ! -name 'compare-with-server.sh' \
        ! -name 'transfer_configs.sh' \
        ! -name 'README.md' \
        | sort) \
    || true
  echo
  echo "=== Only in git tree, not on server pull ==="
  comm -13 \
    <(cd "$SERVER_ROOT" && find . -type f ! -name 'README.md' ! -name '*.diff' ! -name 'result' | sort) \
    <(cd "$LOCAL_ROOT" && find . -type f \
        ! -path './from-server/*' \
        ! -name 'pull-from-server.sh' \
        ! -name 'compare-with-server.sh' \
        ! -name 'transfer_configs.sh' \
        ! -name 'README.md' \
        | sort) \
    || true
  echo
  echo "=== Content diffs (files in both) ==="
  while IFS= read -r rel; do
    [[ -f "${SERVER_ROOT}/${rel}" && -f "${LOCAL_ROOT}/${rel}" ]] || continue
    if ! diff -q "${SERVER_ROOT}/${rel}" "${LOCAL_ROOT}/${rel}" >/dev/null; then
      echo "  DIFF ${rel}"
    fi
  done < <(
    comm -12 \
      <(cd "$SERVER_ROOT" && find . -type f ! -name 'README.md' ! -name '*.diff' | sort) \
      <(cd "$LOCAL_ROOT" && find . -type f ! -path './from-server/*' ! -name 'pull-from-server.sh' ! -name 'compare-with-server.sh' ! -name 'transfer_configs.sh' ! -name 'README.md' | sort)
  )
fi
