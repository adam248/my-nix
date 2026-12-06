#!/usr/bin/env bash
# Push tracked laptop configs to /etc/nixos and optionally rebuild.
#
# Deploys configuration.nix + flatpak-auto-update.nix (symlink followed) into
# the flat /etc/nixos layout. Does not overwrite hardware-configuration.nix.
# mike-os also gets flake.nix + flake.lock.
#
# Same dual-WiFi caveat as pull-from-devices.sh: laptop must share this SSID.
#
# Usage:
#   ./push-to-devices.sh                  # copy both (no rebuild)
#   ./push-to-devices.sh --switch         # copy + nixos-rebuild switch
#   ./push-to-devices.sh --test           # copy + nixos-rebuild test
#   ./push-to-devices.sh mike-os --switch
#   ./push-to-devices.sh jan-os --switch
#
# Overrides:
#   JAN_HOST=adam@192.168.0.128 MIKE_HOST=adam@192.168.1.215 ./push-to-devices.sh --switch
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REMOTE_ETC="${LAPTOP_REMOTE_ETC:-/etc/nixos}"
SSH_USER="${LAPTOP_SSH_USER:-adam}"
REBUILD="" # test | switch | empty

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
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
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

push_one() {
  local name="$1"
  shift
  local host_dir="${SCRIPT_DIR}/${name}"
  local remote_stage="/tmp/${name}-nixos-push"
  local host
  local -a ssh_opts

  if [[ ! -f "${host_dir}/configuration.nix" ]]; then
    echo "missing ${host_dir}/configuration.nix" >&2
    return 1
  fi
  if [[ ! -e "${host_dir}/flatpak-auto-update.nix" ]]; then
    echo "missing ${host_dir}/flatpak-auto-update.nix (symlink to shared module)" >&2
    return 1
  fi

  echo "→ Resolve ${name}…"
  if ! host=$(pick_host "$@"); then
    echo "✗ ${name}: no reachable candidate (wrong WiFi subnet, or machine off)" >&2
    return 1
  fi
  echo "→ Using ${host}"

  mapfile -t ssh_opts < <(ssh_opts_for "$host")

  echo "→ Stage files → ${host}:${remote_stage}/"
  ssh "${ssh_opts[@]}" "$host" "mkdir -p '${remote_stage}'"
  # -L: materialize symlink so /etc/nixos gets a real flatpak-auto-update.nix
  rsync -avhL \
    -e "ssh ${ssh_opts[*]}" \
    "${host_dir}/configuration.nix" \
    "${host_dir}/flatpak-auto-update.nix" \
    "${host}:${remote_stage}/"

  if [[ "$name" == mike-os ]]; then
    rsync -avhL \
      -e "ssh ${ssh_opts[*]}" \
      "${host_dir}/flake.nix" \
      "${host_dir}/flake.lock" \
      "${host}:${remote_stage}/"
  fi

  echo "→ Install into ${REMOTE_ETC} (keeps hardware-configuration.nix)"
  ssh -tt "${ssh_opts[@]}" "$host" \
    "sudo cp '${remote_stage}/configuration.nix' '${REMOTE_ETC}/configuration.nix' \
      && sudo cp '${remote_stage}/flatpak-auto-update.nix' '${REMOTE_ETC}/flatpak-auto-update.nix' \
      && sudo chown root:root '${REMOTE_ETC}/configuration.nix' '${REMOTE_ETC}/flatpak-auto-update.nix' \
      && if [ -f '${remote_stage}/flake.nix' ]; then \
           sudo cp '${remote_stage}/flake.nix' '${REMOTE_ETC}/flake.nix' \
             && sudo cp '${remote_stage}/flake.lock' '${REMOTE_ETC}/flake.lock' \
             && sudo chown root:root '${REMOTE_ETC}/flake.nix' '${REMOTE_ETC}/flake.lock'; \
         fi"

  if [[ -n "$REBUILD" ]]; then
    local rebuild_cmd
    if [[ "$name" == mike-os ]]; then
      rebuild_cmd="sudo nixos-rebuild ${REBUILD} --flake '${REMOTE_ETC}#mike-os'"
    else
      rebuild_cmd="sudo nixos-rebuild ${REBUILD}"
    fi
    echo "→ ${rebuild_cmd}"
    ssh -tt "${ssh_opts[@]}" "$host" "$rebuild_cmd"
  else
    echo "→ Copy done (no rebuild). Re-run with --test or --switch."
  fi

  echo "→ Done: ${name}"
  echo
}

TARGETS=()
ARGS=()
for arg in "$@"; do
  case "$arg" in
    -h|--help) usage 0 ;;
    -t|--test) REBUILD=test ;;
    -s|--switch) REBUILD=switch ;;
    jan-os|mike-os) TARGETS+=("$arg") ;;
    *)
      echo "Unknown argument: $arg" >&2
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
    jan-os)  push_one jan-os  "${JAN_CANDIDATES[@]}" ;;
    mike-os) push_one mike-os "${MIKE_CANDIDATES[@]}" ;;
  esac
  rc=$?
  set -e
  if [[ $rc -eq 0 ]]; then
    ok=$((ok + 1))
  else
    fail=$((fail + 1))
  fi
done

echo "Summary: ${ok} pushed, ${fail} skipped/failed"
[[ "$fail" -eq 0 ]]
