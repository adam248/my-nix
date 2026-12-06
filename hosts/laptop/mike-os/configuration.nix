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
    # suspend-then-hibernate needs swap >= RAM (check: free -h && swapon --show)
    HandleLidSwitch = "suspend-then-hibernate";
    HandleLidSwitchExternalPower = "suspend"; # use "ignore" if often docked with lid closed
    # HandleLidSwitchDocked = "ignore";       # uncomment when using a dock / external monitor
  };

  systemd.sleep.settings.Sleep.HibernateDelaySec = "2h";

  # KDE: System Settings → Power Management — match lid policy to logind above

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
  };

  users.users.mike = {
    isNormalUser = true;
    description = "Michael Butler";
    extraGroups = [ 
      "networkmanager" "audio" "video" "plugdev" "lp" "scanner" "cdrom" 
      "power" "users" "uaccess" "upower" "storage" "disk"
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
  services.openssh.enable = true;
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
