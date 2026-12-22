# Laptop config

Shared modules live beside `jan-os/` and `mike-os/` (e.g. `flatpak-auto-update.nix`).

## Pull / push live configs

`NETGEAR10` (`192.168.0.0/24`) and `NETGEAR53` (`192.168.1.0/24`) do not route to each other. Scripts only reach a laptop on the **same SSID** as this machine (known IPv4s first; unreachable hosts are skipped).

```shell
./hosts/laptop/pull-from-devices.sh              # snapshot /etc/nixos → */from-device/
./hosts/laptop/push-to-devices.sh --switch       # deploy config + flatpak module, then rebuild
./hosts/laptop/push-to-devices.sh mike-os --test # one host, test generation only
./hosts/laptop/pull-flatpak-logs.sh              # journal/status → */from-device/logs/
./hosts/laptop/pull-flatpak-logs.sh --since today
./hosts/laptop/probe-mike-os-power.sh            # mike-os AC/mains sysfs dump (hibernation guard)
./hosts/laptop/probe-mike-os-power.sh --save     # also → mike-os/from-device/power-probe.txt
```

Snapshots land in `jan-os/from-device/` and `mike-os/from-device/` (gitignored except README). Flatpak logs go under `from-device/logs/` (plus `logs/archive/<timestamp>/`). Override with `JAN_HOST` / `MIKE_HOST` if needed. Push keeps live `hardware-configuration.nix`.

## Remote access / hardening (both hosts)

- OpenSSH: key-only for `adam` (`PasswordAuthentication` / `KbdInteractiveAuthentication` off; `PermitRootLogin = no`)
- Pubkeys match nyx (`id_rsa` + `apmsk`)
- Primary desktop users (`jan` / `mike`) are not in the `disk` group
- Deferred (git-bug): full-disk encryption (`3778c30`); mike-os SDDM auto-login (`65ac41d`)

## Flatpak auto-update

Shared module: `flatpak-auto-update.nix` (symlinked into each host dir as `./flatpak-auto-update.nix`). Both hosts set `services.flatpak-auto-update.enable = true`.

- Timer: daily (with up to 30m random delay), persistent
- Waits until 5‑minute loadavg ≤ 1.5 (skips after 6h if still busy)
- Runs at idle CPU/IO priority (`Nice=19`, `CPUSchedulingPolicy=idle`, `IOSchedulingClass=idle`)
- Updates `--system` Flatpaks, then `--user` Flatpaks for every normal user (`runuser` + `env HOME=…`; not `runuser --env`)
- Manual run: `sudo systemctl start flatpak-auto-update.service`
- Logs (each run has `RUN START` / `RUN END` and per-phase lines). Prefer the pull script; on-box:

```shell
./hosts/laptop/pull-flatpak-logs.sh
# or on the laptop:
journalctl -u flatpak-auto-update.service -b
journalctl -t flatpak-auto-update --since today
```

Discover’s “failed to import JCat stream: too many items in array, limit was 100” is an **fwupd** firmware/metadata issue, not Flatpak; Flatpak updates can still succeed.

## mike-os power

See `mike-os/README.md`. Hibernate on AC is refused by `deny-hibernate-on-ac`; battery lid still uses suspend-then-hibernate.