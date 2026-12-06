{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.dualarr;
in
{
  options.services.dualarr = {
    enable = lib.mkEnableOption "Dualarr, companion to Sonarr for dual-audio anime upgrades";

    package = lib.mkPackageOption pkgs "dualarr" { };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Open a port in the firewall for the Dualarr web interface.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 6162;
      description = "Port the Dualarr web UI listens on.";
    };

    dataDir = lib.mkOption {
      type = lib.types.path;
      default = "/var/lib/dualarr";
      description = ''
        Directory for Dualarr config, SQLite DB, and downloaded whisper models.
        If left as the default, systemd creates it via StateDirectory.
        Otherwise ensure ownership/permissions yourself (or via tmpfiles).
      '';
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "dualarr";
      description = "User account Dualarr runs as.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "dualarr";
      description = "Group Dualarr runs as.";
    };

    mediaPaths = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ];
      example = [ "/media" ];
      description = ''
        Host paths Dualarr may read for optional Check files (ffmpeg + whisper).
        Mounted read-only into the service sandbox. Map the same paths in Dualarr
        Settings as Sonarr uses.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    users.users = lib.mkIf (cfg.user == "dualarr") {
      dualarr = {
        isSystemUser = true;
        group = cfg.group;
        home = cfg.dataDir;
        createHome = true;
        description = "Dualarr service user";
      };
    };

    users.groups = lib.mkIf (cfg.group == "dualarr") {
      dualarr = { };
    };

    systemd.tmpfiles.rules = lib.mkIf (cfg.dataDir != "/var/lib/dualarr") [
      "d ${cfg.dataDir} 0750 ${cfg.user} ${cfg.group} -"
    ];

    systemd.services.dualarr = {
      description = "Dualarr — dual-audio anime companion for Sonarr";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      environment = {
        CONFIG_DIR = cfg.dataDir;
        PORT = toString cfg.port;
        NODE_ENV = "production";
        TZ = config.time.timeZone or "UTC";
      };
      serviceConfig = {
        Type = "simple";
        User = cfg.user;
        Group = cfg.group;
        ExecStart = lib.getExe cfg.package;
        Restart = "on-failure";
        RestartSec = "5s";
        WorkingDirectory = cfg.dataDir;

        # Hardening
        CapabilityBoundingSet = "";
        NoNewPrivileges = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        LockPersonality = true;
        MemoryDenyWriteExecute = false; # Node/V8 needs RWX mappings
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        RemoveIPC = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
          "~@resources"
        ];
        UMask = "0027";
        ReadWritePaths = [ cfg.dataDir ];
        ReadOnlyPaths = cfg.mediaPaths;
      }
      // lib.optionalAttrs (cfg.dataDir == "/var/lib/dualarr") {
        StateDirectory = "dualarr";
        StateDirectoryMode = "0750";
      };

      unitConfig.RequiresMountsFor = [ cfg.dataDir ] ++ cfg.mediaPaths;
    };

    networking.firewall = lib.mkIf cfg.openFirewall {
      allowedTCPPorts = [ cfg.port ];
    };
  };
}
