# Laptop hosts

## Purpose

NixOS configs for family laptops (`jan-os`, `mike-os`) and shared modules used by both.

## Ownership

- Hosts: `jan-os/`, `mike-os/`
- Shared modules next to those dirs (e.g. `flatpak-auto-update.nix`); each host dir has a symlink (`./flatpak-auto-update.nix`) for flat `/etc/nixos` deploys
- Live-pull / push / log / power-probe tooling: `pull-from-devices.sh`, `push-to-devices.sh`, `pull-flatpak-logs.sh`, `probe-mike-os-power.sh`; snapshots + logs in each host’s `from-device/` (gitignored except README)
- Parent: repo-root `AGENTS.md`

## Local Contracts

- Prefer shared sibling modules under `hosts/laptop/`; host dirs symlink them and import `./…` so `/etc/nixos` stays flat
- Host flakes (when present) live inside the host directory
- Before assuming repo configs match the machines: human runs `./pull-from-devices.sh` then diff against `*/from-device/`
- Laptop pull/push require same WiFi as the laptop (`NETGEAR10` vs `NETGEAR53` are separate subnets); scripts skip unreachable hosts
- `push-to-devices.sh` does not overwrite live `hardware-configuration.nix`
- Both hosts: OpenSSH key-only for `adam`; primary users are not in `disk`
- mike-os: hibernate blocked on AC via `deny-hibernate-on-ac` (see `mike-os/README.md`); probe with `./probe-mike-os-power.sh`
- **Agents never run** `pull-from-devices.sh`, `push-to-devices.sh`, `pull-flatpak-logs.sh`, `probe-mike-os-power.sh`, or other SSH/rsync to the laptops — give the human the command; they run it in their own terminal

## Work Guidance

- Keep host-specific hardware/users in the host `configuration.nix`
- Edit the shared module once; host symlinks keep deploys in sync
- Pull live `/etc/nixos` when checking for unsynced laptop-side edits; do not commit `from-device/` contents
- For deploy, tell the human: `./push-to-devices.sh --switch` (or `--test` first); do not execute it from the agent

## Verification

- Host-specific: build/switch that host’s flake or channel config as usual
- After changing a shared module, rebuild both laptops that import it (human runs push/rebuild)
- Human: `./pull-from-devices.sh` / `./push-to-devices.sh` / `./pull-flatpak-logs.sh` / `./probe-mike-os-power.sh` (or `jan-os` / `mike-os` alone); override `JAN_HOST` / `MIKE_HOST` if needed

## Child DOX Index

_(none)_
