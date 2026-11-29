# Laptop hosts

## Purpose

NixOS configs for family laptops (`jan-os`, `mike-os`) and shared modules used by both.

## Ownership

- Hosts: `jan-os/`, `mike-os/`
- Shared modules next to those dirs (e.g. `flatpak-auto-update.nix`)
- Parent: repo-root `AGENTS.md`

## Local Contracts

- Prefer shared sibling modules under `hosts/laptop/` over copying the same service into each host
- Host flakes (when present) live inside the host directory; imports of `../foo.nix` are intentional for shared laptop modules

## Work Guidance

- Keep host-specific hardware/users in the host `configuration.nix`
- Shared behaviour (Flatpak timers, etc.) goes in a sibling module and is `imports`-ed

## Verification

- Host-specific: build/switch that host’s flake or channel config as usual
- After changing a shared module, rebuild both laptops that import it

## Child DOX Index

_(none)_
