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
- System nixpkgs pin is `nixos-26.11`. Packages already taken from `nixpkgs-unstable` stay on unstable
- Local compiles use half the 7950X: `nix.settings.max-jobs = 1` and `cores = 16` (16 threads on one job, so the native-CPU kernel compile can use them). Daemon env tunes cache-miss builds for Zen 4 (`-march=znver4 -mtune=znver4`, `RUSTFLAGS=-C target-cpu=znver4`, `GOAMD64=v4`). The kernel uses `CONFIG_X86_NATIVE_CPU`
- Do not overlay `openblas` (including `doCheck = false`). That hash change cascades into pipewire, ffmpeg, and qtwebengine and forces a local Chromium compile. Stock 26.11 QtWebEngine must substitute from cache.nixos.org
- AllowUnfree and unstable packages are intentional via `specialArgs.unstable` where declared
- Do not commit new secrets, private keys, or plaintext passwords here
- This host is local; remote-connect rules in repo-root `AGENTS.md` still apply if work reaches other machines from here
- **LLM model storage:** keep weights, GGUF blobs, Ollama models, and HF/engine caches under `/data/llm/` (spacious HDD). Do not put large model trees on the NVMe root (`/`). Ollama: `services.ollama.home` / `modelsDir` → `/data/llm/ollama` (and `…/models`)
- **Fleet mesh:** `fleet-mesh.nix` — WireGuard `10.66.0.3` + Ollama for `personal`/`corporate`. Port 11434 is open on `wg0` and the home LAN interface `wlp73s0`. Private key `/home/adam/.config/fleet-wireguard/wg0-private` (from fleet `secrets/wireguard/nxbx-dsktp.key`); never commit it here
- **Ollama audit logs:** `ollama-audit.nix` puts a logging proxy on public `11434` and keeps the Ollama backend on `127.0.0.1:11435`. Every request and response body is stored under `/data/llm/ollama/audit/` (`index.jsonl` plus per-request dirs). Logs contain full prompts and outputs; directory mode is `0750` for `ollama-audit`, and user `adam` is in that group. Do not commit these logs. `ollama-audit-dir.service` creates that directory as root because systemd-tmpfiles skips new paths under `/data` (`/data` is owned by adam). The proxy starts the backend request before writing audit files, streams tokens to the client before buffering the saved body, and fsyncs only the daily index
- **Ollama chat UI:** `ollama-chat.nix` serves a test page on port `11480`, open on `wg0` and the home LAN interface `wlp73s0`. It lists installed models and streams `/api/chat` through `127.0.0.1:11434`. Model lists and metrics read `127.0.0.1:11435` so UI polling skips the audit disk. Both proxies forward each upstream chunk immediately so tokens appear in the chat as they are generated. Switching models keeps the current conversation so the same history can be continued on another model. Compare mode sends one prompt to the checked models in sequence and shows the replies side by side with TTFT and tok/s. Conversations persist in the browser (`localStorage`), with a sidebar for new/search/pin/delete, Markdown/JSON export, and restore after refresh. Finished messages render Markdown including tables, highlighted code with Copy, and hover actions for copy, edit, regenerate, continue, stats, and raw view. The page polls `/api/metrics` for CPU, RAM, GPU, VRAM, loaded models, last-run TTFT, and tokens/s. Settings cover system prompt, sampling, context, keep-alive, think mode, Hot Load (`keep_alive: -1`), and auto-summarize. Default context is each model's capacity; the UI sends that `num_ctx` and only reduces it if load or generation fails for memory or context reasons. When auto-summarize is on (the default), a full context window is summarized in chunks that fit, the visible chat is kept, and the model continues from that summary. Settings can turn auto-summarize off. Presets fill the prompt. `/api/modelinfo` reads Ollama `/api/show` and marks MoE models by expert counts. Ollama does not report which experts fired. The UI has no login. Pull/delete, file/image attach, ratings, and conversation branching are later waves
- **sops:** `sops.nix` decrypts with `/etc/ssh/ssh_host_ed25519_key`. Encrypted files live in `secrets/*.yaml` and may be committed. Edit with root `nix develop -c sops hosts/desktop/nxbx-dsktp/secrets/<file>.yaml`. User age private key is `~/.config/sops/age/keys.txt` (never commit)
- **corp-projects share:** `corp-projects.nix` mounts CIFS `//10.66.0.2/corp-projects` at `/mnt/corp-projects` (`vers=3.0`, uid/gid of adam) via `noauto` + `x-systemd.automount` so the mount unit stays loaded across `nixos-rebuild switch`. Password is sops key `corp-projects-password` in `secrets/corp-projects.yaml`, rendered to a root-only credentials file. Timer `corp-projects-ensure.timer` retries every 15 minutes when the share is down
- **corp-projects sync:** `corp-projects-sync.nix` runs Unison as adam. Waits until `/mnt/corp-projects` is a live CIFS mount, then keeps it full-duplex with `/home/adam/villa/projects/elvantis-projects`. `repeat=watch+1` (inotify + 1s rescan for remote CIFS changes). Conflicts resolve to the newer mtime. `.archived` is ignored because the share denies listing it. Sync never runs against an unmounted mountpoint
- **dGPU stability baseline:** RX 7900 XTX stays the desktop GPU. Kernel: `amdgpu.gpu_recovery=1`, `runpm=0`, `lockup_timeout=10000`, `aspm=0`, `ppfeaturemask=0xfffd3fff` (GFXOFF/stutter/overdrive off). `hardware.amdgpu.overdrive.enable = false`. Ollama service: `OLLAMA_KEEP_ALIVE=2m`, `OLLAMA_CONTEXT_LENGTH=1048576` (each model clamps to its trained context), `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_KV_CACHE_TYPE=q8_0`. Kernel param changes need a reboot after switch
- **Quest 3 desktop remote:** `quest-vr.nix` — WiVRn streams to the headset; WayVR shows the current Plasma monitors as overlays. Wave 1 is LAN connect plus those existing screens. Extra virtual monitors are later. Steam PCVR uses WiVRn + xrizer, not SteamVR / Steam Link. `services.wivrn.steam.importOXRRuntimes` is on. Steam `extraProfile` exports `PRESSURE_VESSEL_IMPORT_OPENXR_1_RUNTIMES=1` and `PRESSURE_VESSEL_FILESYSTEMS_RW=$XDG_RUNTIME_DIR/wivrn/comp_ipc`. User OpenXR stays pinned to WiVRn. Standalone Monado is off. After a Steam package rebuild, restart Steam. Use Proton 9 or newer for VR titles. WiVRn TCP/UDP 9757 and Avahi UDP 5353 are open only on `wlp73s0`. WayVR is pinned to the WiVRn OpenXR runtime. Wi-Fi power save stays off. On headset connect, playback switches to the WiVRn sink and the USB mic stays the default source; disconnect restores the USB speakers. USB wired mode uses `android-tools` plus a udev `uaccess` tag on Oculus vendor `2833`; the Quest must have developer mode and USB debugging enabled. Install the matching WiVRn client on the Quest. Keep large Ollama models unloaded while using VR.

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
