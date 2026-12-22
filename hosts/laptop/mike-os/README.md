# Mike-OS

Dad's laptop (Lenovo ThinkPad X380 Yoga).

## Local network

MAC is stable; IP depends on WiFi (`NETGEAR10` vs `NETGEAR53` do not route to each other).

| | |
| --- | --- |
| Hostname | `mike-os` |
| MAC | `00:bb:60:5b:86:1e` |
| WiFi `NETGEAR53` | IP `192.168.1.215` (observed 2026-12-06) |
| WiFi `NETGEAR10` | IP `192.168.0.166` (observed 2026-12-06) |

SSH: key-only for `adam` (password auth disabled). From this desktop:

```shell
ssh -o PreferredAuthentications=publickey adam@192.168.1.215
```

## Power / sleep

- Battery lid: `suspend-then-hibernate` (hibernate after ~2h)
- AC lid: `suspend` only
- Docked lid: `ignore`
- Hibernate while plugged in is blocked by `deny-hibernate-on-ac` (`ExecStartPre` on `systemd-hibernate` / `systemd-hybrid-sleep`)

Probe AC sysfs / dry-run the guard:

```shell
./hosts/laptop/probe-mike-os-power.sh
```

Note: `systemctl hibernate` may still print a wall “will hibernate now” message before the guard runs; check that the machine stays up / `journalctl -u systemd-hibernate.service`.
