# Foundations

Standard: Foundational Systems Standard (global).
Last updated: 2026-11-29
Project type: personal NixOS configuration monorepo (not a public app product).
Ranked by: _(Part B importance ranks await human approval — see Proposed ranks below)_

## Part A — Operability

Mapped to a **config/IaC repo** rather than an application binary. Status reflects the repo + how hosts are operated.

| # | System | Status | Evidence / notes |
| --- | --- | --- | --- |
| 5 | Version and build identity | partial | Host flakes pin via `flake.lock`; live system reports generation/`nixos-version`. No single repo VERSION (Readiness Versioning N/A). |
| 1 | Structured logging | n/a | No app process. Hosts use journald; keep secrets out of logs/config echo. |
| 3 | Crash and error reporting | n/a | No app crash reporter. Hosts: systemd journal + coredumps as needed. |
| 2 | Automated tests plus CI/CD | missing | No CI yet for `nixos-rebuild build` / eval of host flakes. |
| 4 | Configuration system | met | NixOS modules + flakes are the config system; precedence is NixOS module system. |
| 6 | Data migrations and schema versioning | partial | NixOS activation / state version (`system.stateVersion`); disk/layout tools (disko) where used. |
| 7 | Diagnostic bundle | missing | No one-shot “doctor bundle” for a host yet. |
| 8 | Self-check / doctor command | missing | No repo `doctor` wrapper; ad-hoc `nixos-rebuild dry-activate` / journalctl. |
| 9 | Record and replay | n/a | Not an interactive app. |
| 10 | Injectable time, randomness, and I/O | n/a | Config evaluation, not app logic. |
| 11 | Crash-safe persistence | partial | Nix store + generations enable rollback; stateful services vary by host. |
| 12 | Error codes and an error catalogue | n/a | Not an end-user app with E-codes. |
| 13 | Feature flags and kill switches | n/a | Use module toggles / comment-out; no remote flags. |
| 14 | Developer console / debug mode | n/a | Use `nix repl`, journalctl, and host shells. |
| 15 | Graceful shutdown, timeouts, and retries | n/a | OS/service concern, not repo runtime. |
| 16 | Decision log (ADRs) | missing | Prefer short ADRs under `docs/adr/` when non-obvious choices land. |

### Day-one priority

- [x] #5 Version and build identity — **partial / explicit**: flake locks + NixOS generations; full product VERSION deferred (not a 1.0 app)
- [x] #1 Structured logging — **explicit n/a** (journald on hosts; no app logger)
- [x] #3 Crash and error reporting — **explicit n/a** (journal/coredump on hosts; no app reporter)

## Part B — Stewardship (rank per project)

Importance: critical | high | medium | low | deferred | n/a

**Status:** ranks below are **proposals only**. Please confirm, edit, or replace before they are treated as settled.

| # | Concern | Importance (proposed) | Status | Evidence / notes |
| --- | --- | --- | --- | --- |
| S1 | Security | critical | partial | Secrets found tracked in git (e.g. `hosts/servers/nyx/adam-pass.txt`); certs present. Needs purge/rotate plan. |
| S2 | Privacy and data minimization | high | partial | Personal hostnames/paths in-tree; avoid logging secrets. |
| S3 | Accessibility | n/a | n/a | Not a GUI product; desktop a11y is host/DE config if desired. |
| S4 | Internationalization | n/a | n/a | System locale via NixOS; no app i18n surface. |
| S5 | Performance and resource budgets | medium | missing | No documented host resource budgets. |
| S6 | Licensing and legal | medium | partial | Upstream Nixpkgs licenses apply; repo has no LICENSE file yet. |
| S7 | Dependency / supply-chain risk | high | partial | Flake inputs pin nixpkgs; keep locks committed; review input URLs. |
| S8 | Compatibility and platform support | n/a | n/a | Linux/NixOS hosts only (by design). |
| S9 | Abuse and misuse cases | low | deferred | Personal infra; revisit if anything is exposed publicly. |
| S10 | Reversibility of destructive actions | high | partial | NixOS generations/rollback; disk wipes still irreversible — prefer disko dry-runs. |
| S11 | Data ownership and portability | medium | partial | Config is git; user data backups vary by host. |
| S12 | Degraded modes and end-of-life | medium | missing | Document what happens when a host flake pin breaks or a machine is retired. |

## Part C — Craft & practice (soft guidance)

Optional notes only. Full list: Foundational Systems Standard §7. Skip freely when irrelevant.

| Area | Items we're leaning into | Notes |
| --- | --- | --- |
| Code & architecture | G1–G2, G6 | Modules / hosts separation; one flake.lock per flake |
| Install/env | G28 | `nix develop` for tooling; host rebuilds via flake |
| Docs | G41, G45 | README + AGENTS; runbooks as hosts need them |
| Process | G53, G55 | Atomic git; git-bug |
| Ops | G48, G49 | Flakes as IaC; secret rotation matters (S1) |
| UX / Testing+ / most Robustness | skip | Not an application product |
