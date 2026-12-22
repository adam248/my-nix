# my-nix

## Purpose

Personal NixOS configuration monorepo: host flakes, modules, users, home-manager pieces, install guides, and related tooling so machines can be rebuilt from git.

This is **not** a public application product headed to 1.0.0. Readiness Versioning (`docs/VERSIONING.md` / `docs/READINESS.md`) is **out of scope** unless that changes explicitly.

## Ownership

- Root flake / repo contracts: `flake.nix`, `AGENTS.md`, `docs/FOUNDATIONS.md`
- Active desktop (this machine, hostname `nxbx-dsktp`): `hosts/desktop/nxbx-dsktp/`
- Other hosts: `hosts/{laptop,servers,virtual,containers,mobile,sbc,embedded}/`
- Shared modules: `modules/`
- Users / home-manager: `users/`, `home-manager/`
- Install / ISO helpers: `installation-guide/`, `isos/`, `shells/`
- Examples (reference only): `examples/`
- Issue tracker: **git-bug** only (v0.12 CLI: `nix develop -c git bug bug …`)
- Domain glossary: `domain-terms.md` when terms are approved (do not invent entries)

## Local Contracts

- Toolchains and agent tools come from Nix. Prefer root `nix develop` for `git-bug` and related tooling; do not `apt` / `brew` / host `pip` / `curl | sh` / `nix-env -i`
- Host rebuilds use that host’s flake (for example `sudo nixos-rebuild switch --flake ./hosts/desktop/nxbx-dsktp#nixos`). Root `flake.nix` also exposes older `nixosConfigurations` and the shared **devShell**
- **Remote connect scripts are human-run only.** Agents must not execute scripts (or ad-hoc `ssh` / `rsync` / `scp` / remote `nixos-rebuild`) that reach other machines. Prepare the exact command and let the human run it in their own terminal (SSH/sudo prompts need a real TTY). Applies to laptop pull/push, nyx transfer/pull, and any future host deploy tooling
- Secrets must not be committed in plaintext. Prefer gitignore patterns and out-of-tree secrets; treat tracked plaintext credentials as a defect (git-bug). Encrypted sops files (`.sops.yaml` recipients + `secrets/*.yaml`) may be committed
- Atomic git: one logical change per commit; path-scoped staging
- Issues and investigation history: git-bug only — not GitHub Issues, not `issues/*.md`
- git-bug cheat sheet (this flake’s version): list `git bug bug status:open`; new `git bug bug new -t "…" -m "…"`; show `git bug bug show <id>`; comment `git bug bug comment new <id> -m "…"`; labels `git bug bug label new <id> <label>`; close `git bug bug status close <id>`

## Work Guidance

- Read this file and any child `AGENTS.md` on the edit path before changing structure or contracts
- Keep `docs/FOUNDATIONS.md` current when operability or stewardship status changes; do not invent Part B importance ranks — ask (or propose and wait)
- Create `domain-terms.md` only after the human approves a term; then use those terms in configs and docs
- Prefer small, host-scoped edits; avoid drive-by refactors across unrelated hosts
- When a folder becomes a durable boundary with its own rules, add a child `AGENTS.md` and index it below
- When remote deploy/pull is needed: print the command for the human; do not start it from the agent shell

## Verification

- `nix develop --command true`
- `nix develop -c git bug bug status:open`
- For desktop changes (when on `nxbx-dsktp`): `nixos-rebuild build --flake ./hosts/desktop/nxbx-dsktp#nixos` (or `switch` when intentionally applying)

## Child DOX Index

- `hosts/desktop/nxbx-dsktp/AGENTS.md` — active desktop NixOS flake
- `hosts/servers/nyx/AGENTS.md` — home media/NAS server; always `nixos-rebuild test` before `switch`
- `hosts/laptop/AGENTS.md` — laptop hosts + shared modules (jan-os, mike-os)
