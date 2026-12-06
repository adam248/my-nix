# NixOS module: Sonarr sequential season + Plex watch-gate timer (every 3h).
# In this repo: reads ./sequential-season-monitor.py + ./sequential-season-watch-gate.py
# After sync-sequential-monitor-to-my-nix.sh: lives at
#   hosts/servers/nyx/vendor/sonarr-sequential/{module.nix,*.py}
# with readFile/cp paths rewritten to ./
#
#   imports = [ ./vendor/sonarr-sequential/module.nix ];
#   services.sonarrSequentialSeasonMonitor.enable = true;

{ config, lib, pkgs, ... }:

let
  cfg = config.services.sonarrSequentialSeasonMonitor;

  # Both scripts must sit in one directory (watch-gate importlib-loads the monitor).
  srcDir = pkgs.runCommand "sonarr-sequential-watch-gate-src" { } ''
    mkdir -p $out
    cp ${./sequential-season-monitor.py} $out/sequential-season-monitor.py
    cp ${./sequential-season-watch-gate.py} $out/sequential-season-watch-gate.py
  '';
in
{
  options.services.sonarrSequentialSeasonMonitor = {
    enable = lib.mkEnableOption "Sonarr sequential season monitor with Plex watch gate";

    sonarrUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:8989";
      description = "Sonarr base URL (loopback when running on nyx).";
    };

    configXml = lib.mkOption {
      type = lib.types.str;
      default = "/metadata/sonarr/config.xml";
      description = "Sonarr config.xml path used only to read ApiKey at runtime.";
    };

    plexDb = lib.mkOption {
      type = lib.types.str;
      default = "/metadata/plex/Plex Media Server/Plug-in Support/Databases/com.plexapp.plugins.library.db";
      description = "Plex library SQLite DB (watch counts; any account with view_count > 0).";
    };

    threshold = lib.mkOption {
      type = lib.types.float;
      default = 0.5;
      description = "Minimum fraction of aired episodes watched on prior seasons before unlocking the next.";
    };

    interval = lib.mkOption {
      type = lib.types.str;
      default = "3h";
      description = "systemd OnUnitActiveSec between successful runs.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "root";
      description = "User that can read configXml and plexDb.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.sonarr-sequential-season-monitor = {
      description = "Sonarr sequential seasons + Plex watch gate (lock later seasons until prior complete and watched)";
      after = [ "network-online.target" "sonarr.service" ];
      wants = [ "network-online.target" "sonarr.service" ];
      serviceConfig = {
        Type = "oneshot";
        User = cfg.user;
        ExecStart = lib.concatStringsSep " " [
          "${pkgs.python3}/bin/python3"
          "${srcDir}/sequential-season-watch-gate.py"
          "--url ${lib.escapeShellArg cfg.sonarrUrl}"
          "--config-xml ${lib.escapeShellArg cfg.configXml}"
          "--plex-db ${lib.escapeShellArg cfg.plexDb}"
          "--threshold ${toString cfg.threshold}"
          "--apply"
        ];
      };
    };

    systemd.timers.sonarr-sequential-season-monitor = {
      description = "Timer for Sonarr sequential season + watch gate (every ${cfg.interval})";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "15min";
        OnUnitActiveSec = cfg.interval;
        Persistent = true;
        Unit = "sonarr-sequential-season-monitor.service";
      };
    };
  };
}
