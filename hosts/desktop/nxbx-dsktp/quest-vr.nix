{
  lib,
  pkgs,
  ...
}:
# Quest 3 desktop remote: WiVRn streams OpenXR to the headset, WayVR shows
# the Plasma screens as overlays. Ports stay on the home LAN Wi-Fi only.
# Wave 1 is connect + see the current monitors. Extra virtual monitors
# (Prostir) and PCVR game launch wrappers are later waves.
let
  lanIf = "wlp73s0";
  wivrnPort = 9757;
in
{
  services.wivrn = {
    enable = true;
    openFirewall = false;
    autoStart = true;
    highPriority = true;
  };

  # WiVRn enables Avahi for headset discovery. Keep mDNS off the default
  # chain so public IPv6 on this NIC is not a global open of 5353.
  services.avahi.openFirewall = lib.mkForce false;

  networking.firewall.interfaces.${lanIf} = {
    allowedTCPPorts = [ wivrnPort ];
    allowedUDPPorts = [
      wivrnPort
      5353
    ];
  };

  environment.systemPackages = [ pkgs.wayvr ];

  # Start WayVR with the Plasma session and wait for WiVRn. Launching it
  # from the WiVRn app list has failed to show screens on some hosts.
  systemd.user.services.wayvr = {
    description = "WayVR desktop overlay for Quest / WiVRn";
    partOf = [ "graphical-session.target" ];
    after = [
      "graphical-session.target"
      "wivrn.service"
    ];
    wantedBy = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.wayvr} --openxr --show --replace";
      # 26.2.1 exits if WiVRn is not up yet; keep retrying until the headset session exists.
      Restart = "always";
      RestartSec = 2;
    };
  };
}
