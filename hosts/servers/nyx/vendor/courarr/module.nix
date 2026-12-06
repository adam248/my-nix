{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.courarr;
in
{
  options.services.courarr = {
    enable = lib.mkEnableOption "Courarr, auto-updating import lists for Sonarr and Radarr";

    package = lib.mkPackageOption pkgs "courarr" { };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Open a port in the firewall for the Courarr web interface and list feeds.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 6161;
      description = "Port the Courarr web UI and feed URLs listen on.";
    };

    dataDir = lib.mkOption {
      type = lib.types.path;
      default = "/var/lib/courarr";
      description = ''
        Directory for Courarr config, SQLite DB, and caches (IMDb ratings, ID maps).
        If left as the default, systemd creates it via StateDirectory.
        Otherwise ensure ownership/permissions yourself (or via tmpfiles).
      '';
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "courarr";
      description = "User account Courarr runs as.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "courarr";
      description = "Group Courarr runs as.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users = lib.mkIf (cfg.user == "courarr") {
      courarr = {
        isSystemUser = true;
        group = cfg.group;
        home = cfg.dataDir;
        createHome = true;
        description = "Courarr service user";
      };
    };

    users.groups = lib.mkIf (cfg.group == "courarr") {
      courarr = { };
    };

    systemd.tmpfiles.rules = lib.mkIf (cfg.dataDir != "/var/lib/courarr") [
      "d ${cfg.dataDir} 0750 ${cfg.user} ${cfg.group} -"
    ];

    systemd.services.courarr = {
      description = "Courarr — seasonal and TMDB lists for Sonarr/Radarr";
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
      }
      // lib.optionalAttrs (cfg.dataDir == "/var/lib/courarr") {
        StateDirectory = "courarr";
        StateDirectoryMode = "0750";
      };

      unitConfig.RequiresMountsFor = [ cfg.dataDir ];
    };

    networking.firewall = lib.mkIf cfg.openFirewall {
      allowedTCPPorts = [ cfg.port ];
    };
  };
}
