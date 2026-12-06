# NixOS module: Sonarr sequential season monitor timer (every 3h).
# In this repo: reads ../sequential-season-monitor.py
# After sync-sequential-monitor-to-my-nix.sh: lives at
#   hosts/servers/nyx/vendor/sonarr-sequential/{module.nix,sequential-season-monitor.py}
# with readFile rewritten to ./sequential-season-monitor.py
#
#   imports = [ ./vendor/sonarr-sequential/module.nix ];
#   services.sonarrSequentialSeasonMonitor.enable = true;

{ config, lib, pkgs, ... }:

let
  cfg = config.services.sonarrSequentialSeasonMonitor;

  pySource = builtins.readFile ./sequential-season-monitor.py;
  pyBody = lib.concatStringsSep "\n" (
    builtins.filter (line: !(lib.hasPrefix "#!" line)) (lib.splitString "\n" pySource)
  );
  script = pkgs.writeTextFile {
    name = "sonarr-sequential-season-monitor.py";
    text = pyBody;
  };
in
{
  options.services.sonarrSequentialSeasonMonitor = {
    enable = lib.mkEnableOption "Sonarr sequential season monitor (unmonitor later seasons until earlier ones are complete)";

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

    interval = lib.mkOption {
      type = lib.types.str;
      default = "3h";
      description = "systemd OnUnitActiveSec between successful runs.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "root";
      description = "User that can read configXml.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.sonarr-sequential-season-monitor = {
      description = "Sonarr sequential season monitor (lock later seasons until prior complete)";
      after = [ "network-online.target" "sonarr.service" ];
      wants = [ "sonarr.service" ];
      serviceConfig = {
        Type = "oneshot";
        User = cfg.user;
        ExecStart = "${pkgs.python3}/bin/python3 ${script} --url ${lib.escapeShellArg cfg.sonarrUrl} --config-xml ${lib.escapeShellArg cfg.configXml} --apply";
      };
    };

    systemd.timers.sonarr-sequential-season-monitor = {
      description = "Timer for Sonarr sequential season monitor (every ${cfg.interval})";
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
