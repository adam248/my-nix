# nxbx-dsktp (desktop)

## Purpose

Active NixOS configuration for the primary desktop host (`nxbx-dsktp`). Own flake pins nixpkgs and builds `nixosConfigurations.nixos`.

## Ownership

- System modules: `configuration.nix`, `hardware-configuration.nix`, and sibling `*.nix` modules in this directory
- Flake pins: `flake.nix` / `flake.lock`
- Local vendor overlays/modules: `vendor/`
- Parent contracts: repo-root `AGENTS.md`

## Local Contracts

- Rebuild with this directory’s flake, not the legacy root `nixosConfigurations.desktop` path, unless intentionally migrating
- AllowUnfree and unstable packages are intentional via `specialArgs.unstable` where declared
- Do not commit new secrets, private keys, or plaintext passwords here
- This host is local; remote-connect rules in repo-root `AGENTS.md` still apply if work reaches other machines from here
- **dGPU stability baseline:** RX 7900 XTX stays the desktop GPU. Kernel: `amdgpu.gpu_recovery=1`, `runpm=0`, `lockup_timeout=10000`, `aspm=0`, `ppfeaturemask=0xfffd3fff` (GFXOFF/stutter/overdrive off). `hardware.amdgpu.overdrive.enable = false`. Kernel param changes need a reboot after switch

## Work Guidance

- Prefer additive modules over growing `configuration.nix` without bound
- Keep host-specific networking, services, and hardware decisions documented in-module comments when non-obvious
- Real defects / rebuild blockers → git-bug at repo root

## Verification

- `nixos-rebuild build --flake .#nixos` (from this directory)
- Human: `sudo nixos-rebuild switch --flake .#nixos` when applying (agent may suggest; interactive sudo stays with the human)

## Child DOX Index

_(none)_
