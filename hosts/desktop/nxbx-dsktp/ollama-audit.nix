{
  config,
  lib,
  pkgs,
  ...
}:
# Full request/response audit for Ollama. The model server itself stays on
# localhost:11435; this proxy owns public 11434 and writes every body to disk.
let
  publicPort = 11434;
  backendPort = 11435;
  auditDir = "/data/llm/ollama/audit";
  proxy = pkgs.writers.writePython3 "ollama-audit-proxy" {
    doCheck = false;
  } (builtins.readFile ./ollama-audit-proxy.py);
in
{
  users.groups.ollama-audit = { };
  users.users.ollama-audit = {
    isSystemUser = true;
    group = "ollama-audit";
    home = auditDir;
  };
  users.users.adam.extraGroups = [ "ollama-audit" ];

  systemd.tmpfiles.rules = [
    "d ${auditDir} 0750 ollama-audit ollama-audit -"
  ];

  # systemd-tmpfiles skips new paths under /data because /data is owned by adam
  # (unsafe path transition). Create the audit dir as root before namespacing.
  systemd.services.ollama-audit-dir = {
    description = "Create Ollama audit log directory";
    wantedBy = [ "multi-user.target" ];
    unitConfig.RequiresMountsFor = [ "/data/llm/ollama" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.coreutils}/bin/install -d -m 0750 -o ollama-audit -g ollama-audit ${auditDir}";
    };
  };

  systemd.services.ollama-audit = {
    description = "Log every Ollama request and response on port ${toString publicPort}";
    wantedBy = [ "multi-user.target" ];
    after = [
      "ollama.service"
      "ollama-audit-dir.service"
      "network.target"
    ];
    wants = [ "ollama.service" ];
    requires = [
      "ollama.service"
      "ollama-audit-dir.service"
    ];
    unitConfig.RequiresMountsFor = [ "/data/llm/ollama" ];
    serviceConfig = {
      ExecStart = lib.concatStringsSep " " [
        "${proxy}"
        "--listen-host ::"
        "--listen-port ${toString publicPort}"
        "--upstream-host 127.0.0.1"
        "--upstream-port ${toString backendPort}"
        "--audit-dir ${auditDir}"
      ];
      Restart = "always";
      RestartSec = 2;
      User = "ollama-audit";
      Group = "ollama-audit";
      UMask = "0027";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      ReadWritePaths = [ auditDir ];
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_INET6"
        "AF_UNIX"
      ];
    };
  };
}
