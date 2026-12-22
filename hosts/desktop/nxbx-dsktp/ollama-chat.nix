{
  lib,
  pkgs,
  ...
}:
# Browser UI for testing any installed Ollama model.
# Listen on all IPv4 interfaces; firewall opens 11480 on wg0 and the home LAN.
# Chat traffic still goes through 11434 so audit logs apply.
# Model lists and metrics read the backend on 11435 so UI polling skips the audit disk.
let
  uiPort = 11480;
  ollamaPort = 11434;
  ollamaMetaPort = 11435;
  ui = ./ollama-chat/index.html;
  server = pkgs.writers.writePython3 "ollama-chat-server" {
    doCheck = false;
  } (builtins.readFile ./ollama-chat-server.py);
in
{
  networking.firewall.interfaces.wg0.allowedTCPPorts = [ uiPort ];
  networking.firewall.interfaces.wlp73s0.allowedTCPPorts = [ uiPort ];

  systemd.services.ollama-chat = {
    description = "Ollama chat test UI on port ${toString uiPort}";
    wantedBy = [ "multi-user.target" ];
    after = [
      "ollama.service"
      "ollama-audit.service"
      "network.target"
    ];
    wants = [
      "ollama.service"
      "ollama-audit.service"
    ];
    serviceConfig = {
      ExecStart = lib.concatStringsSep " " [
        "${server}"
        "--listen-host 0.0.0.0"
        "--listen-port ${toString uiPort}"
        "--ollama-host 127.0.0.1"
        "--ollama-port ${toString ollamaPort}"
        "--ollama-meta-port ${toString ollamaMetaPort}"
        "--ui ${ui}"
      ];
      Restart = "always";
      RestartSec = 2;
      DynamicUser = true;
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_UNIX"
      ];
    };
  };
}
