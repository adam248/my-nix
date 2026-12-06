# nyx (home media / NAS)

## Purpose

NixOS config and deploy tooling for the rack-mounted home server `nyx` (`nyx.home` / `192.168.0.3`).

## Ownership

- Live system config in git: `configuration.nix`, `vendor/`, related modules in this directory
- Deploy / compare scripts: `transfer_configs.sh`, `pull-from-server.sh`, `compare-with-server.sh`
- Live-only on server (not blindly overwritten): `certs/`, `secrets/`, `scripts/` under `/etc/nixos`
- Parent contracts: repo-root `AGENTS.md`

## Local Contracts

- Deploy target for rebuilds is **`/etc/nixos`** via `transfer_configs.sh` (default host `adam@nyx.home`)
- **Always `nixos-rebuild test` before `switch`.** Human runs `./transfer_configs.sh --test` first so a reboot auto-rolls back if the generation is broken. Only `--switch` after a successful test
- Compare against live before push: human runs `pull-from-server.sh` → `compare-with-server.sh`
- Do not commit secrets; treat tracked credentials as defects (git-bug)
- **Agents never run** `transfer_configs.sh`, `pull-from-server.sh`, or other SSH/rsync to nyx — give the human the command; they run it in their own terminal

## Work Guidance

- Prefer `--test` in docs, scripts, and agent suggestions; never jump straight to `--switch` for nyx
- Default copy mode syncs `configuration.nix` + `vendor/`; use `--full` only when intentional
- When deploy/pull is needed: print the exact script invocation; do not start it from the agent shell

## Verification

- Human: `./transfer_configs.sh --test` then exercise critical services
- Only then human: `./transfer_configs.sh --switch` (or `sudo nixos-rebuild switch` on nyx)

## Child DOX Index

_(none)_
