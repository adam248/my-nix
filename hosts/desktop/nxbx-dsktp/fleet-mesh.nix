{
  config,
  lib,
  pkgs,
  ...
}:
# Fleet WireGuard peer + Ollama exposure for personal/corporate laptops.
# Mesh IP 10.66.0.3 — private key outside this repo (see privateKeyFile).
# Pub: fleet repo keys/wireguard/nxbx-dsktp.pub
let
  personalPub = "fGJurzoiA3z/6cl48n0WyKxmERlF1zEzj8ZKdQUtcUc=";
  corporatePub = "BfNmrhAkX/L/GrTaA5z5gE1PWoZ0v0Jc08qjLjYEXEY=";
  meshIp = "10.66.0.3";
  listenPort = 51820;
  ollamaPort = 11434;
  ollamaBackendPort = 11435;
  # Prefer /root/wg0-private when installed; home path works without interactive sudo.
  privateKeyFile = "/home/adam/.config/fleet-wireguard/wg0-private";
in
{
  networking.firewall.allowedUDPPorts = [ listenPort ];
  # Ollama on the fleet mesh and the home LAN Wi-Fi. Keep the default chain
  # closed so public IPv6 on this NIC is not a global open of 11434.
  networking.firewall.interfaces.wg0.allowedTCPPorts = [ ollamaPort ];
  networking.firewall.interfaces.wlp73s0.allowedTCPPorts = [ ollamaPort ];

  networking.wireguard.interfaces.wg0 = {
    ips = [ "${meshIp}/24" ];
    listenPort = listenPort;
    privateKeyFile = privateKeyFile;
    peers = [
      {
        # personal
        publicKey = personalPub;
        allowedIPs = [ "10.66.0.1/32" ];
        endpoint = "192.168.1.62:${toString listenPort}";
        persistentKeepalive = 25;
      }
      {
        # corporate
        publicKey = corporatePub;
        allowedIPs = [ "10.66.0.2/32" ];
        endpoint = "192.168.1.61:${toString listenPort}";
        persistentKeepalive = 25;
      }
    ];
  };

  # Backend stays on localhost. Public 11434 is the audit proxy in ollama-audit.nix.
  # Local `ollama` CLI keeps talking to 127.0.0.1:11434 and is logged too.
  services.ollama = {
    host = "127.0.0.1";
    port = ollamaBackendPort;
    openFirewall = lib.mkForce false;
    # Service env only — desktop environment.variables would not reach ollama.service.
    # Default context is each model's capacity (Ollama clamps to the trained length).
    # The chat UI retries at a smaller window only if that load or run fails.
    environmentVariables = {
      OLLAMA_KEEP_ALIVE = "2m";
      OLLAMA_CONTEXT_LENGTH = "1048576";
      # Faster decode and a smaller KV cache on the 7900 XTX.
      OLLAMA_FLASH_ATTENTION = "1";
      OLLAMA_KV_CACHE_TYPE = "q8_0";
    };
  };

  environment.systemPackages = [
    pkgs.wireguard-tools
    pkgs.curl
  ];

  environment.etc."fleet-inference-server.env".text = ''
    FLEET_SELF_HOST=nxbx-dsktp
    FLEET_SELF_WG_IP=${meshIp}
    FLEET_OLLAMA_PORT=${toString ollamaPort}
    # Daytime GUI-safe (~¾ VRAM); heavy models starve compositor
    FLEET_MODEL_EXECUTIVE=qwen3.8:27b
    FLEET_MODEL_HEAVY_EXECUTIVE=qwen4:35b-a3b
    FLEET_MODEL_DEEP_ANALYSIS=llama3.3:70b
    FLEET_OPENAI_BASE=http://${meshIp}:${toString ollamaPort}/v1
  '';

  # Ensure ollama starts after the mesh address exists when possible.
  # Lowest practical host priority so interactive desktop work wins CPU/IO.
  # (GPU still shared — systemd cannot idle-schedule the AMD GPU; keep batches short.
  #  Daytime fleet default is qwen3.8:27b to leave ~¼ VRAM for the GUI.)
  systemd.services.ollama = {
    after = [ "wireguard-wg0.service" ];
    wants = [ "wireguard-wg0.service" ];
    serviceConfig = {
      Nice = 19;
      CPUSchedulingPolicy = "idle";
      IOSchedulingClass = "idle";
      IOSchedulingPriority = 7;
      CPUWeight = 1;
      IOWeight = 1;
      # Prefer killing Ollama under memory pressure before interactive sessions.
      OOMScoreAdjust = 500;
    };
  };
}
