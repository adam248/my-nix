# Nyx

My first rack mounted home media server using NixOS.
It will also be a NAS.

## Networking

- nyx.local / nyx.home
- 192.168.0.3

## Compare with live server (do this before deploy)

```shell
./hosts/servers/nyx/pull-from-server.sh      # sudo once → ./from-server/ (gitignored)
./hosts/servers/nyx/compare-with-server.sh   # configuration.nix vs git
./hosts/servers/nyx/compare-with-server.sh --all
```

## Deploy config from this repo

Only after compare looks right. Live nyx often has secrets/modules not in git.

**Always `nixos-rebuild test` first** on nyx. A reboot then rolls back if the new config is broken. Only `switch` after a good test.

```shell
./hosts/servers/nyx/transfer_configs.sh           # copy → /etc/nixos
./hosts/servers/nyx/transfer_configs.sh --test    # copy + nixos-rebuild test  ← do this
./hosts/servers/nyx/transfer_configs.sh --switch  # copy + nixos-rebuild switch (after test OK)
# NYX_HOST=adam@192.168.0.3 ./hosts/servers/nyx/transfer_configs.sh --test
```


## Services

- Scrutiny (webui for hard drive health monitoring)
- Plex / Jellyfin / Emby
- Arr suite (Sonarr, Radarr, …) plus vendored **Courarr** (`courarr.nyx.home`) and **Dualarr** (`dualarr.nyx.home`) under `vendor/`
- Nextcloud
- Samba
- Vaultwarden
- Backups

Deploy note: `transfer_configs.sh` (default mode) copies `configuration.nix` **and** `vendor/` so the custom modules stay in sync. Use `--full` for the rest of the tree.

## Disk Serial Numbers

| NAME | SIZE | SERIAL | TYPE | MOUNTPOINT | PURPOSE | 
|-------|--------|--------|-------|-------|-------| 
| nvme0n1 | 500GB | 190156804976 | NVME SSD | **Operating System** | OS | 
| nvme1n1 | 1TB | S6WSNS0W540637H | NVME SSD | /mnt/metadata | Plex Metadata and other databases for fast webpage loading | 
| sda | 2TB | 2421624A0511 | SATA SSD | /mnt/ssd-pool/ssd1 | Cache for main storage | 
| sdb | 24TB | ZYD0FB93 | SATA HDD | /mnt/hdd-pool/hdd1 | Normal storage | 

## File System Design

Using MergerFS and Snapraid-Btrfs to create a custom flexible NAS.

### Partitions

| NAME | DEVICE | FORMAT | SIZE |
|---|---|---|---|
| MBR       | nvme0n1 |   | 1MB |
| efi       | nvme0n1 | vfat | 200MB |
| boot      | nvme0n1 | vfat  | 1GB |
| root      | nvme0n1 | btrfs | 100% |
| metadata  | nvme1n1 | btrfs  | 100% |
| ssd1 | sda | btrfs | 100% |
| hdd1 | sdb | btrfs | 100% |

### Btrfs Subvolumes

| NAME | PARTITION | MOUNT OPTIONS |
|---|---|---|
| home | root | |
| nix | root | |
| plex | metadata | |

## Network Shares

## User permissions

## Future Tasks

- [ ] setup a dns server (AdguardHome looks good) that supports network-wide ad-blocking (pi-hole is not yet packaged for nixos and doesn't support encrypted dns!!!)
    - see [Pi-hole vs AdguardHome vs Blocky](https://www.youtube.com/watch?v=rfBh2VVOVZA)
- [ ] setup reverse proxy to enable `plex.nyx.local` and `nextcloud.nyx.local` urls
- [ ] research how to automate TRIM for SSDs and NVME in Nixos
- [ ] create a network bond for the 2 onboard NICs for higher bandwidth
    - [Nixos Discourse Topic](https://discourse.nixos.org/t/bonding-interface/18346/6)
- [ ] ZoneMinder camera managment service 
- [ ] eBook library
- [ ] Audio Book library
- [ ] juypter notebooks
