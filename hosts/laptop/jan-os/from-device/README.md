# from-device (live pull from jan-os)

This directory holds a **read-only snapshot** of what is currently on the machine at `/etc/nixos`.

It is **gitignored** (except this README) so any live-only secrets or local edits are not committed.

## Workflow

```shell
# From repo root, or from hosts/laptop/
./hosts/laptop/pull-from-devices.sh jan-os

# Diff tracked repo config vs what the laptop is actually running
diff -u hosts/laptop/jan-os/from-device/configuration.nix \
        hosts/laptop/jan-os/configuration.nix
```

Default SSH target: `adam@jan-os`. Override if needed:

```shell
JAN_HOST=adam@192.168.0.128 ./hosts/laptop/pull-from-devices.sh jan-os
```

See `hosts/laptop/jan-os/README.md` for observed WiFi IPs.

## Logs

```shell
./hosts/laptop/pull-flatpak-logs.sh jan-os
```

Latest journal/status land in `logs/` (`journal.txt`, `status.txt`, `timer.txt`, `meta.txt`). Prior pulls are kept under `logs/archive/<UTC-timestamp>/`.
