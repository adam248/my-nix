# Laptop config

Shared modules live beside `jan-os/` and `mike-os/` (e.g. `flatpak-auto-update.nix`).

## Flatpak auto-update

Both hosts import `../flatpak-auto-update.nix` and set `services.flatpak-auto-update.enable = true`.

- Timer: daily (with up to 30m random delay), persistent
- Waits until 5‑minute loadavg ≤ 1.5 (skips after 6h if still busy)
- Runs at idle CPU/IO priority (`Nice=19`, `CPUSchedulingPolicy=idle`, `IOSchedulingClass=idle`)
- Updates `--system` Flatpaks, then `--user` Flatpaks for every normal user
- Manual run: `sudo systemctl start flatpak-auto-update.service`
- Logs (each run has `RUN START` / `RUN END` and per-phase lines):

```shell
journalctl -u flatpak-auto-update.service -b
journalctl -t flatpak-auto-update --since today
```

Discover’s “failed to import JCat stream: too many items in array, limit was 100” is an **fwupd** firmware/metadata issue, not Flatpak; Flatpak updates can still succeed.