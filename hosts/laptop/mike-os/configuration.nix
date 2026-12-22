# NixOS configuration for mike-os — Lenovo ThinkPad X380 Yoga (2018, 8th-gen Intel).
# Convertible 2-in-1: touchscreen, Wacom stylus, Lift & Lock keyboard, SD card reader.
#
# hardware-configuration.nix is machine-specific (disks, initrd modules) — regenerate
# on this laptop with: nixos-generate-config --show-hardware-config
#
# ThinkPad options below are inlined from nixos-hardware lenovo/thinkpad:
#   default.nix, yoga.nix, and common/pc/laptop (not imported as a flake module).
# tp-smapi.nix is omitted — only for ThinkPads before ~2013; X380 Yoga is 2018.

{ config, pkgs, ... }:

let
  # Refuse hibernate/hybrid-sleep while plugged in.
  # Match any non-Battery supply with online=1 (Mains, USB-C PD, ADP*, etc.).
  denyHibernateOnAc = pkgs.writeShellScript "deny-hibernate-on-ac" ''
    set -eu
    shopt -s nullglob
    for psy in /sys/class/power_supply/*; do
      [ -d "$psy" ] || continue
      [ -f "$psy/online" ] || continue
      if [ ! -f "$psy/type" ]; then
        continue
      fi
      typ="$(tr -d '\n' < "$psy/type")"
      if [ "$typ" = "Battery" ]; then
        continue
      fi
      online="$(tr -d '\n' < "$psy/online")"
      if [ "$online" = "1" ]; then
        echo "deny-hibernate-on-ac: plugged in via $psy (type=$typ) — refusing hibernate" >&2
        exit 1
      fi
    done
    echo "deny-hibernate-on-ac: on battery — allowing hibernate" >&2
    exit 0
  '';
in
{
  imports = [
    ./hardware-configuration.nix
    ./flatpak-auto-update.nix
  ];

  # --- Hardware (ThinkPad X380 Yoga) ---
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };

  # lenovo/thinkpad/default.nix
  hardware.trackpoint = {
    enable = true;
    emulateWheel = true;
  };

  # lenovo/thinkpad/yoga.nix — accelerometer for auto-rotate (KDE: System Settings → Display)
  hardware.sensor.iio.enable = true;

  # --- Boot ---
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  # Latest kernel; fall back to pkgs.linuxPackages if you hit WiFi/suspend regressions
  boot.kernelPackages = pkgs.linuxPackages_latest;
  # Prefer S3 deep sleep over s2idle on ThinkPads — test suspend if wake fails
  boot.kernelParams = [ "mem_sleep_default=deep" ];
  # Swap partition for hibernate resume (must be >= RAM — verify with swapon --show)
  boot.resumeDevice = "/dev/disk/by-uuid/deac2876-8a1a-4634-8de6-9da590f74a30";

  # --- Networking ---
  networking.hostName = "mike-os";
  networking.networkmanager.enable = true;
  # Powersave can cause WiFi dropouts on Intel ThinkPads
  networking.networkmanager.wifi.powersave = false;

  # --- Power / battery / sleep ---
  powerManagement.enable = true;

  # Plasma 6 power profiles (Balanced / Power saver / Performance) — do not enable TLP alongside
  services.power-profiles-daemon.enable = true;
  services.tlp.enable = false;

  # 8th-gen Intel thermal/power helper
  services.throttled.enable = true;

  services.logind.settings.Login = {
    # Battery: suspend, then hibernate after HibernateDelaySec (needs swap >= RAM)
    HandleLidSwitch = "suspend-then-hibernate";
    # On AC: suspend only — never hibernate via lid
    HandleLidSwitchExternalPower = "suspend";
    # Docked (external display): ignore lid so closing the Yoga lid does not sleep
    HandleLidSwitchDocked = "ignore";
  };

  # Only applies to suspend-then-hibernate (battery lid path)
  systemd.sleep.settings.Sleep.HibernateDelaySec = "2h";

  # Block hibernate while plugged in (git-bug f2b11b1).
  # Probe: AC is type=Mains online=1. Dry-run on PATH works, but a sandboxed
  # ExecStartPre could not see /sys/class/power_supply (empty → exit 0 → allowed).
  # Prefix "+" = run ExecStartPre with full privileges / ignore unit sandboxing.
  # Do not use environment.etc for these drop-ins (etc builder Permission denied).
  systemd.services.systemd-hibernate.serviceConfig.ExecStartPre = [ "+${denyHibernateOnAc}" ];
  systemd.services.systemd-hybrid-sleep.serviceConfig.ExecStartPre = [ "+${denyHibernateOnAc}" ];

  # KDE: System Settings → Power Management — prefer Suspend on AC, not Hibernate

  # --- Locale ---
  time.timeZone = "Australia/Perth";
  i18n.defaultLocale = "en_AU.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_AU.UTF-8";
    LC_IDENTIFICATION = "en_AU.UTF-8";
    LC_MEASUREMENT = "en_AU.UTF-8";
    LC_MONETARY = "en_AU.UTF-8";
    LC_NAME = "en_AU.UTF-8";
    LC_NUMERIC = "en_AU.UTF-8";
    LC_PAPER = "en_AU.UTF-8";
    LC_TELEPHONE = "en_AU.UTF-8";
    LC_TIME = "en_AU.UTF-8";
  };

  console = {
    packages = [ pkgs.terminus_font ];
    font = "${pkgs.terminus_font}/share/consolefonts/ter-i32b.psf.gz";
  };

  # --- Desktop (Plasma 6, Wayland) ---
  # X11 disabled; SDDM and xkb layout still apply to the Wayland session
  services.xserver.enable = false;

  # USB/removable drive auto-mount in Plasma
  services.dbus.enable = true;
  security.polkit.enable = true;
  services.udisks2.enable = true;

  # BIOS and device firmware updates (Lenovo via LVFS)
  services.fwupd.enable = true;

  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
    enableHidpi = true; # 13.3" 1080p — HiDPI scaling for comfortable UI
  };

  services.displayManager.autoLogin = {
    enable = true;
    user = "mike";
  };

  services.desktopManager.plasma6.enable = true;

  # Keyboard layout (used by Plasma/Wayland as well as X11)
  services.xserver.xkb = {
    layout = "au";
    variant = "";
  };

  # --- Printing, apps, audio ---
  services.printing.enable = true;
  services.flatpak.enable = true;
  # Daily system + per-user Flatpak updates (Discover does not keep user apps current)
  services.flatpak-auto-update.enable = true;

  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # X380 Yoga has a Synaptics Validity reader (138a:009d); stock fprintd often
  # does not work — may need python-validity after install. Test with fprintd-enroll.
  services.fprintd.enable = true;

  services.fstrim.enable = true; # periodic TRIM for SSD

  # --- Users ---
  # Set passwords after install: passwd <username>
  users.users.adam = {
    isNormalUser = true;
    description = "Adam Butler";
    extraGroups = [ "networkmanager" "wheel" ];
    packages = with pkgs; [
    #  thunderbird
    ];
    # Desktop + apmsk keys (same set as nyx); required once PasswordAuthentication is off
    openssh.authorizedKeys.keys = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDib7NjQONFsnHSFqGzd1ozleQz3vsJfm9G7l69SHKoXE6jaKYGuz6sL4LLBGsRAT5KjFi5JNznVNKirf7iAwI8Qra+IAnoPwCtZ5ftVs5sv9g+unccZh+R3FyS1fbGfSlqAmFn9v0UNP4mJXEhX2GM4/hw/8Unp0b9fFMDvf56ldvvCENOy6dZVXhsSbDV423DLsKv0GVousebdW+f4Z0vqKC6H6/T/AJRB7WS/NLeXNW+762nOs/aPkEZ17E7Pe1N1H3WZu3jZivIcXfnNsVpu68133aFX8eZPiMRtbeVBh3T1nbeCrdkSE9oi9m9/Q6DahEtG6N/sZha8RLfYaP4srX/9xhMa/iZiexQ/4INFrUxH8DmKjmr1FF8lpsMcIAg6sjBGpx0rjWJ5HslrIxircl7k8rlk6AtPVPmWj9/vdHL2vq9/Tr+kT9LVHw7L0piGoZkI0K7z++ao2TlOBV8M8Jm19NpBBrL12CeK63QySuNGsCb5XCvtasCNRJIkdBa1u7P3qd7XxEakzaO5OAwnzxptNTuYIiQ33BDEzrfOSEs3jJ71EfrMO1bdTnCj2eDsttuUtdV01cIe1M8W85FetaxHJiGdWTD9ngvQPrs9t1Hf0Hipt1n4hZZEpZN0uDqfLJcVOR62cmz7WHMndfmuk+0ko2aZW5IDbW8JYMItQ== adam@nxbx-dsktp"
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQC2LBHfbPz9xU0GlMVS6l8Vg6FN2krBGHZ0sg4KcOVCg5fNLqNSIogUo4izZklmTIbXeFv2HrIoSUnlOsojouhda7jsGqY8aJhELdNAMTql3BiDKZVPmP5JiWZIqn6i+fVtpdKQjgEFY0iZwpxXzVKjz/Uq5XVfAI8bb/Li/7fQvHpNBziHcdGp6nt16T8dLoXZabo2kgpo7dgwzzzgH5ohedKI7Oo3tHXhYKEgXUXJVBVrtM4HxOy9RcJ+hQPB9OLI4O6RTfk8Pl5NTgxxz3lUKoVQyCRsKJkdP4rFWnN5jMoVfH2EoZEAs17KvXYqxvg2qBs72pXDLt1CHOQKFpIF66msGV5wxPs2RjkY+RXchqClFIx3M4KNFAbAh9UQp5ofbx3YO+/Vbv68pf2MNGJoYsO/iMwJmacg5BXb3t7lG5m7xMNU4VKZf55gJVby4dPmU1/NH0q910mwxbOUcquBylHg720Y8FPoHYvQi9nPu4SGdHBc+STRh3XWKYlSjSqBbhHWFYclSAxFUrVeoA4k4nQpPjMsVGs9y8VCpcoeEpMAbCRWk91b9q6OyxVWgdHzqheUiy9So72szPa34HM5iifjyhKZv4cz/BfczoH6JOZ1+1OYMXOmzv+snK0mm8ECukHqs6ELJOIXaoRGEVTlI2AlBuUG/KgCexxk/atTmQ== adam@nxbx-dsktp"
    ];
  };

  users.users.mike = {
    isNormalUser = true;
    description = "Michael Butler";
    # No "disk" — raw block access is unnecessary for a desktop account
    extraGroups = [ 
      "networkmanager" "audio" "video" "plugdev" "lp" "scanner" "cdrom" 
      "power" "users" "uaccess" "upower" "storage"
      ];
    packages = with pkgs; [
    #  thunderbird
    ];
    linger = true; # keep user session for KDE Connect when logged out
  };

  programs.chromium.enable = true;
  programs.firefox.enable = true;
  programs.kdeconnect.enable = true;

  nixpkgs.config.allowUnfree = true;

  environment.systemPackages = with pkgs; [
    (pkgs.writeShellScriptBin "deny-hibernate-on-ac" ''
      exec ${denyHibernateOnAc}
    '')
    ffmpeg
    kdePackages.ark
    kdePackages.discover
    kdePackages.dolphin
    kdePackages.elisa
    kdePackages.gwenview
    kdePackages.kate
    kdePackages.kcalc
    kdePackages.kinfocenter
    kdePackages.kio-extras
    kdePackages.partitionmanager
    libreoffice
    imagemagick
    neovim
    mpv
    testdisk
    vlc
    yt-dlp
  ];

  # --- Remote access ---
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
    settings.KbdInteractiveAuthentication = false;
    settings.PermitRootLogin = "no";
  };
  networking.firewall.enable = true;

  # --- Nix / system maintenance ---
  nix = {
    settings = {
      experimental-features = [ "nix-command" "flakes" ];
      auto-optimise-store = true;
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };


  system.autoUpgrade = {
    enable = true;
    dates = "weekly";
    allowReboot = false; # laptop — reboot manually after upgrades
  };

  # Must match the NixOS release used at first install — do not change casually
  system.stateVersion = "26.05";

}
