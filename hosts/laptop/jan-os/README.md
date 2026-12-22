# jan-os

Framework laptop.

## Local network

MAC is stable; IP depends on WiFi (`NETGEAR10` vs `NETGEAR53` do not route to each other).

| | |
| --- | --- |
| Hostname | `jan-os` |
| MAC | `04:68:74:dd:f6:6d` |
| WiFi `NETGEAR10` | IP `192.168.0.128` (observed 2026-12-06) |
| WiFi `NETGEAR53` | IP not yet recorded in this table (hostname/`jan-os` often resolves on the LAN) |

SSH: key-only for `adam` (password auth disabled). From this desktop:

```shell
ssh -o PreferredAuthentications=publickey adam@jan-os
```
