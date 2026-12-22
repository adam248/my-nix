# Daily Flatpak auto-update for laptop hosts (system + per-user installs).
#
# Discover does not reliably update user Flatpaks on its own. This oneshot+timer
# runs `flatpak update` for --system and for each normal user (--user).
#
# Runs at idle CPU/IO priority and waits until 5‑minute loadavg is low enough
# before updating (so interactive use is not competed with).
#
# Note: Discover's "failed to import JCat stream: too many items in array, limit
# was 100" comes from *fwupd* (firmware / KEK metadata), not Flatpak. Flatpak
# updates can still succeed while that message appears. Fixing it means a newer
# fwupd, not this service.

{ config, lib, pkgs, ... }:

let
  cfg = config.services.flatpak-auto-update;

  # Default: every isNormalUser on the machine (mike/jan/adam, etc.)
  targetUsers =
    if cfg.users != [ ] then
      cfg.users
    else
      lib.mapAttrsToList (name: _: name) (
        lib.filterAttrs (_: u: u.isNormalUser) config.users.users
      );

  userHomes = lib.listToAttrs (
    map (u: {
      name = u;
      value = config.users.users.${u}.home;
    }) targetUsers
  );

  updateScript = pkgs.writeShellScript "flatpak-auto-update" ''
    set -uo pipefail
    export PATH="${lib.makeBinPath [
      pkgs.flatpak
      pkgs.coreutils
      pkgs.util-linux
      pkgs.gawk
      pkgs.gnugrep
    ]}:$PATH"

    # Timestamps in every line so journalctl -u flatpak-auto-update is easy to scan
    log()  { echo "[flatpak-auto-update $(date -Is)] $*"; }
    warn() { echo "[flatpak-auto-update $(date -Is)] WARNING: $*" >&2; }
    err()  { echo "[flatpak-auto-update $(date -Is)] ERROR: $*" >&2; }

    run_id="$(date -u +%Y%m%dT%H%M%SZ)-$$"
    host="$(hostname 2>/dev/null || echo unknown)"
    started_epoch=$(date +%s)

    log "======== RUN START id=$run_id host=$host ========"
    log "Users to update: ${lib.concatStringsSep ", " targetUsers}"
    log "Idle gate: 5m loadavg <= ${toString cfg.maxLoadAverage}, wait up to ${toString cfg.maxIdleWaitSeconds}s (poll ${toString cfg.idlePollSeconds}s)"

    # --- wait for low activity (5‑minute load average) ---
    max_load="${toString cfg.maxLoadAverage}"
    max_wait_sec="${toString cfg.maxIdleWaitSeconds}"
    poll_sec="${toString cfg.idlePollSeconds}"
    waited=0

    log "PHASE idle-wait: begin"
    while true; do
      load=$(awk '{print $2}' /proc/loadavg)
      if awk -v l="$load" -v m="$max_load" 'BEGIN { exit !(l+0 <= m+0) }'; then
        log "PHASE idle-wait: ready (5m loadavg=$load <= $max_load after ''${waited}s)"
        break
      fi
      if [ "$waited" -ge "$max_wait_sec" ]; then
        warn "PHASE idle-wait: TIMEOUT after ''${max_wait_sec}s (loadavg=$load) — skipping updates"
        log "======== RUN END id=$run_id result=skipped-busy duration=$(( $(date +%s) - started_epoch ))s ========"
        exit 0
      fi
      log "PHASE idle-wait: busy (5m loadavg=$load > $max_load); sleep ''${poll_sec}s (waited ''${waited}s)"
      sleep "$poll_sec"
      waited=$((waited + poll_sec))
    done

    rc=0
    system_rc=0

    log "PHASE system: flatpak update -y --system"
    phase_t=$(date +%s)
    if flatpak update -y --system; then
      log "PHASE system: OK (duration=$(( $(date +%s) - phase_t ))s)"
    else
      system_rc=$?
      err "PHASE system: FAILED exit=$system_rc (duration=$(( $(date +%s) - phase_t ))s)"
      rc=1
    fi

    ${lib.concatMapStrings (u: ''
      log "PHASE user/${u}: flatpak update -y --user (HOME=${userHomes.${u}})"
      phase_t=$(date +%s)
      if [ ! -d "${userHomes.${u}}" ]; then
        warn "PHASE user/${u}: SKIP missing home ${userHomes.${u}}"
      # util-linux runuser has no --env; set HOME via env(1) in the child command.
      elif runuser -u "${u}" -- env HOME="${userHomes.${u}}" flatpak update -y --user; then
        log "PHASE user/${u}: OK (duration=$(( $(date +%s) - phase_t ))s)"
      else
        user_rc=$?
        err "PHASE user/${u}: FAILED exit=$user_rc (duration=$(( $(date +%s) - phase_t ))s)"
        rc=1
      fi
    '') targetUsers}

    duration=$(( $(date +%s) - started_epoch ))
    if [ "$rc" -eq 0 ]; then
      log "======== RUN END id=$run_id result=success duration=''${duration}s ========"
    else
      err "======== RUN END id=$run_id result=failure duration=''${duration}s ========"
    fi
    exit "$rc"
  '';
in
{
  options.services.flatpak-auto-update = {
    enable = lib.mkEnableOption "daily Flatpak auto-update (system + per-user)";

    onCalendar = lib.mkOption {
      type = lib.types.str;
      default = "daily";
      example = "*-*-* 04:30:00";
      description = "systemd OnCalendar expression for the update timer.";
    };

    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "mike" "adam" ];
      description = ''
        Users whose --user Flatpaks are updated. Empty means all isNormalUser
        accounts on this host.
      '';
    };

    maxLoadAverage = lib.mkOption {
      type = lib.types.number;
      default = 1.5;
      description = ''
        Maximum 5‑minute load average before updates start. If the machine stays
        busier than this for maxIdleWaitSeconds, the run is skipped (exit 0).
      '';
    };

    maxIdleWaitSeconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 6 * 60 * 60; # 6 hours
      description = "How long to wait for idle before skipping this scheduled run.";
    };

    idlePollSeconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 5 * 60; # 5 minutes
      description = "How often to re-check load average while waiting for idle.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.services.flatpak.enable;
        message = "services.flatpak-auto-update requires services.flatpak.enable = true";
      }
    ];

    systemd.services.flatpak-auto-update = {
      description = "Update system and per-user Flatpaks (idle / low priority)";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${updateScript}";
        # Wait-for-idle + download can take a long time
        TimeoutStartSec = "8h";

        # Clear identity in journalctl -t / -u
        SyslogIdentifier = "flatpak-auto-update";
        StandardOutput = "journal";
        StandardError = "journal";

        # Lowest practical priority so interactive use wins
        Nice = 19;
        CPUSchedulingPolicy = "idle";
        IOSchedulingClass = "idle";
        IOSchedulingPriority = 7;
        CPUWeight = lib.mkDefault 1;
        IOWeight = lib.mkDefault 1;
      };
    };

    systemd.timers.flatpak-auto-update = {
      description = "Daily Flatpak auto-update timer";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = cfg.onCalendar;
        Persistent = true;
        RandomizedDelaySec = "30m";
      };
    };
  };
}
