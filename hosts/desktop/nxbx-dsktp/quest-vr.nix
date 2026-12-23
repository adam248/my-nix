{
  lib,
  pkgs,
  ...
}:
# Quest 3 desktop remote: WiVRn streams OpenXR to the headset, WayVR shows
# the Plasma screens as overlays. Ports stay on the home LAN Wi-Fi only.
# Wave 1 is connect + see the current monitors. Extra virtual monitors
# (Prostir) stay later. Steam PCVR on this host uses WiVRn + xrizer, not
# SteamVR / Steam Link: pressure-vessel must import the WiVRn OpenXR
# runtime and reach $XDG_RUNTIME_DIR/wivrn/comp_ipc.
let
  lanIf = "wlp73s0";
  wivrnPort = 9757;
  wivrnRuntime = "/run/current-system/sw/share/openxr/1/openxr_wivrn.json";
  usbSink = "alsa_output.usb-Generic_USB_Audio-00.HiFi__Speaker__sink";
  usbSource = "alsa_input.usb-Generic_USB_Audio-00.HiFi__Mic2__source";
  audioWatch = pkgs.writeShellApplication {
    name = "quest-vr-audio";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
      pkgs.gnugrep
      pkgs.wireplumber
    ];
    text = ''
      node_id() {
        local want="$1" id info name
        while read -r id; do
          info="$(wpctl inspect "$id" 2>/dev/null || true)"
          # Client objects can echo a child node.name; only Node ids are valid.
          if ! printf '%s\n' "$info" | grep -q 'type PipeWire:Interface:Node'; then
            continue
          fi
          name="$(printf '%s\n' "$info" | awk -F' = ' '/node\.name/ { gsub(/"/, "", $2); print $2; exit }')"
          if [ "$name" = "$want" ]; then
            printf '%s\n' "$id"
            return 0
          fi
        done < <(wpctl status | awk 'match($0, /(^|[[:space:]*])([0-9]+)\./, a) { print a[2] }')
        return 1
      }

      set_default_name() {
        local name="$1" id
        id="$(node_id "$name" || true)"
        if [ -n "$id" ]; then
          wpctl set-default "$id" || true
        fi
      }

      headset_audio=0
      while true; do
        if node_id wivrn.sink >/dev/null; then
          if [ "$headset_audio" -eq 0 ]; then
            set_default_name wivrn.sink
            # Keep the USB mic. The Quest mic has a higher session priority
            # and otherwise becomes the default source, which starts a
            # reverse audio stream on the same Wi-Fi as the VR video.
            set_default_name ${usbSource}
            headset_audio=1
          fi
        elif [ "$headset_audio" -eq 1 ]; then
          set_default_name ${usbSink}
          set_default_name ${usbSource}
          headset_audio=0
        fi
        sleep 2
      done
    '';
  };
  # SteamVR rewrites ~/.config/openxr/1/active_runtime.json to vrclient.so.
  # Host OpenXR apps cannot load that library (missing libGL outside Steam).
  # Keep the user runtime on WiVRn so Steam, Proton, and desktop tools agree.
  openxrWatch = pkgs.writeShellApplication {
    name = "quest-vr-openxr";
    runtimeInputs = [
      pkgs.coreutils
    ];
    text = ''
      runtime_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/openxr/1"
      runtime_file="$runtime_dir/active_runtime.json"
      mkdir -p "$runtime_dir"
      while true; do
        if [ ! -L "$runtime_file" ] || [ "$(readlink "$runtime_file")" != "${wivrnRuntime}" ]; then
          ln -sfn "${wivrnRuntime}" "$runtime_file"
        fi
        sleep 2
      done
    '';
  };
in
{
  services.wivrn = {
    enable = true;
    openFirewall = false;
    autoStart = true;
    highPriority = true;
    steam.importOXRRuntimes = true;
  };

  # Host OpenXR clients (and a freshly logged-in session) should use WiVRn.
  environment.sessionVariables.XR_RUNTIME_JSON = wivrnRuntime;

  # Desktop VR latency suffers when the AX210 sleeps between packets.
  networking.networkmanager.wifi.powersave = false;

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

  environment.systemPackages = [
    pkgs.wayvr
    pkgs.android-tools
    pkgs.xrizer
  ];

  # Quest 3 currently enumerates as 2833:5010 with Oculus vendor interfaces,
  # not the generic Android ff/42 ADB interface. Tag the headset for the
  # logged-in user so adb can open it after USB debugging is enabled.
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTR{idVendor}=="2833", TAG+="uaccess"
  '';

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
    environment = {
      # SteamVR's runtime fails to load in this service (missing libGL).
      # Pin WayVR to WiVRn so login does not depend on the leftover
      # ~/.config/openxr active_runtime.json from SteamVR.
      XR_RUNTIME_JSON = wivrnRuntime;
    };
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.wayvr} --openxr --show --replace --wait";
      # --wait keeps WayVR alive until the OpenXR runtime is up; Restart covers crashes.
      Restart = "always";
      RestartSec = 2;
    };
  };

  systemd.user.services.quest-vr-openxr = {
    description = "Keep the user OpenXR runtime pinned to WiVRn";
    after = [ "wivrn.service" ];
    wantedBy = [ "default.target" ];
    serviceConfig = {
      ExecStart = lib.getExe openxrWatch;
      Restart = "always";
      RestartSec = 2;
    };
  };

  # WiVRn creates the headset speaker on connect. Switch playback to it,
  # then restore the USB speakers when the headset disconnects.
  systemd.user.services.quest-vr-audio = {
    description = "Switch desktop audio to the Quest WiVRn sink while connected";
    after = [
      "pipewire.service"
      "wireplumber.service"
      "wivrn.service"
    ];
    wantedBy = [ "default.target" ];
    serviceConfig = {
      ExecStart = lib.getExe audioWatch;
      Restart = "always";
      RestartSec = 2;
    };
  };
}
