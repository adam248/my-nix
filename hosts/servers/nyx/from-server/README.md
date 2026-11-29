# from-server (live pull from nyx)

This directory holds a **read-only snapshot** of what is currently on the machine at `/etc/nixos`.

It is **gitignored** (except this README) so secrets under `certs/`, `secrets/`, `*-pass.txt`, etc. are not committed.

## Workflow

```shell
# 1. Pull live /etc/nixos → this directory
./hosts/servers/nyx/pull-from-server.sh

# 2. Diff tracked repo config vs what the server is actually running
./hosts/servers/nyx/compare-with-server.sh
./hosts/servers/nyx/compare-with-server.sh --all   # every file that differs
```

Use the diff **before** `transfer_configs.sh`. The server often has modules and secrets that are not in git; a blind `--delete` sync will destroy them.
