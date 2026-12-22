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
- **LLM model storage:** keep weights, GGUF blobs, Ollama models, and HF/engine caches under `/data/llm/` (spacious HDD). Do not put large model trees on the NVMe root (`/`). Ollama: `services.ollama.home` / `models` → `/data/llm/ollama` (and `…/models`)
- **Fleet mesh:** `fleet-mesh.nix` — WireGuard `10.66.0.3` + Ollama for `personal`/`corporate`. Port 11434 is open on `wg0` and the home LAN interface `wlp73s0`. Private key `/home/adam/.config/fleet-wireguard/wg0-private` (from fleet `secrets/wireguard/nxbx-dsktp.key`); never commit it here
- **Ollama audit logs:** `ollama-audit.nix` puts a logging proxy on public `11434` and keeps the Ollama backend on `127.0.0.1:11435`. Every request and response body is stored under `/data/llm/ollama/audit/` (`index.jsonl` plus per-request dirs). Logs contain full prompts and outputs; directory mode is `0750` for `ollama-audit`, and user `adam` is in that group. Do not commit these logs. `ollama-audit-dir.service` creates that directory as root because systemd-tmpfiles skips new paths under `/data` (`/data` is owned by adam). The proxy starts the backend request before writing audit files, streams tokens to the client before buffering the saved body, and fsyncs only the daily index
- **sops:** `sops.nix` decrypts with `/etc/ssh/ssh_host_ed25519_key`. Encrypted files live in `secrets/*.yaml` and may be committed. Edit with root `nix develop -c sops hosts/desktop/nxbx-dsktp/secrets/<file>.yaml`. User age private key is `~/.config/sops/age/keys.txt` (never commit)
- **dGPU stability baseline:** RX 7900 XTX stays the desktop GPU. Kernel: `amdgpu.gpu_recovery=1`, `runpm=0`, `lockup_timeout=10000`, `aspm=0`, `ppfeaturemask=0xfffd3fff` (GFXOFF/stutter/overdrive off). `hardware.amdgpu.overdrive.enable = false`. Ollama service: `OLLAMA_KEEP_ALIVE=2m`, `OLLAMA_CONTEXT_LENGTH=1048576` (each model clamps to its trained context), `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_KV_CACHE_TYPE=q8_0`. Kernel param changes need a reboot after switch

## Work Guidance

- Prefer additive modules over growing `configuration.nix` without bound
- Keep host-specific networking, services, and hardware decisions documented in-module comments when non-obvious
- New LLM runtimes on this host should default their model/cache dirs under `/data/llm/`
- Real defects / rebuild blockers → git-bug at repo root

## Verification

- `nixos-rebuild build --flake .#nixos` (from this directory)
- Human: `sudo nixos-rebuild switch --flake .#nixos` when applying (agent may suggest; interactive sudo stays with the human)

## Child DOX Index

_(none)_
