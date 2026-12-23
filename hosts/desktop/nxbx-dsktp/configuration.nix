# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).

{ config, pkgs, lib, unstable, ... }:

let
  user = "adam"; # currently unused but if you want to use this variable do this: ${user}

  # Unstable packages to be installed with USER
  unstable-pkgs = with unstable; [ 
    #android-studio # too slow at downloading
    #davinci-resolve
    #freecad
    #google-chrome
    kicad
    # ltspice # TEMP: broken on current unstable — MSI hash mismatch (vendor reupload)
    #   specified sha256-IQxrgX5kcwhBGWlSzWj9HmkMlzwCou+EsE8k92qU9EY=
    #   got        sha256-8iFj8VQg5DotXGZEDgOO8DGp8BmhgfOWuV7c717rw1c=
    ngspice # another circuit sim
    #libsForQt5.kwalletmanager
    #musescore # trying out the flatpak # musescore 4
    #pika-backup # simple backup software deduplicated backups
    #rambox
    #waydroid #need wayland and see the waydroid nix wiki page for more information
    (flameshot.override { enableWlrSupport = true; })
    #anki #build-failed # Spaced repetion flashcard program (for language learning)

    authenticator
    beyond-all-reason
    claude-code code-cursor pi-coding-agent
    #comma
    decent-sampler # My very first nixpkgs contrib! Yay!
    discord
    gpu-screen-recorder
    gpu-screen-recorder-gtk
    harper # grammerly killer - local hosted rules based english language server
    #i2pd
    #ledger-live-desktop
    #muse-sounds-manager
    onlyoffice-desktopeditors
    osu-lazer
    #openai-whisper # maybe building openblas which takes a long time to compile
    qbittorrent
    qpwgraph
    telegram-desktop
    #tmuxifier
    #varia
    #webcamoid
    #wireguard-tools
    #wgnord
    yt-dlp # track unstable — sites break often; 26.05 lags
  ];

in

{

  imports = [ 
      ./hardware-configuration.nix # Include the results of the hardware scan.
      ./fleet-mesh.nix # WireGuard 10.66.0.3 + Ollama for personal/corporate
      ./ollama-audit.nix # Log every Ollama request/response on public 11434
      ./ollama-chat.nix # Local chat UI for testing installed Ollama models
      ./sops.nix # sops-nix decrypt via SSH host key
      ./corp-projects.nix # CIFS //10.66.0.2/corp-projects on the fleet mesh
      ./corp-projects-sync.nix # Unison full-duplex sync with villa/elvantis-projects
      ./quest-vr.nix # Quest 3 desktop remote via WiVRn + WayVR
      #./pxe-netboot.nix # PXE/iPXE netboot (disabled; never got client boot working)
      #./nordvpn.nix # Include custom NordVPN CLI derivation
    ];

  # Do not overlay openblas (including doCheck = false). That changes the
  # OpenBLAS derivation hash, which cascades through numpy/libcamera into
  # pipewire, ffmpeg, and qtwebengine, so Plasma rebuilds compile Chromium
  # instead of substituting the official 26.11 cache build. Stock OpenBLAS
  # is on cache.nixos.org, so its test suite does not run on this machine.

  # Latest kernel, compiled for this machine's CPU (CONFIG_X86_NATIVE_CPU).
  # Scoped to boot.kernelPackages only so userspace packages keep matching
  # binary cache derivations; only the kernel and its module set rebuild.
  boot.kernelPackages = pkgs.linuxPackages_latest.extend (self: super: {
    kernel = super.kernel.override {
      structuredExtraConfig = with lib.kernel; {
        X86_NATIVE_CPU = yes;
      };
    };
  });
  # Default Kernel
  # Install the latest Linux Kernel available
  # If nothing is specified then the LTS kernal for the current NixOS release is installed
  #boot.kernelPackages = pkgs.linuxPackages;
  # Version Kernel
  #boot.kernelPackages = pkgs.linuxKernel.packages.linux_3_10

  # If mulit--monitor setup is having issues...
  #boot.kernelParams = [
  #  "video=card0-DP-1:2560x1440@144"
  #  "video=card0-HDMI-A-1:2560x1440@60"
  #];

  # set vm.max_map_count for better game experience
  boot.kernel.sysctl = {
    #"vm.max_map_count" = 1048576; # default value
    "vm.max_map_count" = 16777216; # value for Star Citizen
    #"vm.max_map_count" = 2147483642; # value the same as Steam Deck
    "fs.file-max" = 524288; # recommended from star citizen guide
  };

  boot.kernelParams = [
    "amdgpu.gpu_recovery=1" # Attempt GPU recovery if stalled
    "amdgpu.runpm=0" # Keep dGPU runtime PM off
    "amdgpu.lockup_timeout=10000" # 10s scheduler timeout for all queues
    "amdgpu.aspm=0" # Disable AMDGPU PCIe ASPM (stability experiment)
    # GFXOFF + stutter off, overdrive off. Must stay in kernelParams because
    # hardware.amdgpu.overdrive is disabled (NixOS would otherwise drop the mask
    # and re-enable GFXOFF).
    "amdgpu.ppfeaturemask=0xfffd3fff"

    #"amdgpu.dc=0" # this just doesn't work at all
  ];

  boot.kernelPatches = [

    # Special Patch (Security downgrade) for SteamVR as Steam runs in a sandbox on NixOS and needs direct access to the GPU to do VR
    # It also allows me to record my gameplay without having to type my password in so 2 birds with 1 stone?
    {
      name = "amdgpu-ignore-ctx-privileges";
      patch = pkgs.fetchpatch {
        name = "cap_sys_nice_begone.patch";
        url = "https://github.com/Frogging-Family/community-patches/raw/master/linux61-tkg/cap_sys_nice_begone.mypatch";
        hash = "sha256-Y3a0+x2xvHsfLax/uwycdJf3xLxvVfkfDVqjkxNaYEo=";
      };
    }
  ];

  boot.loader.timeout = 20;

  # SWAP is needed for Star Citizen
  swapDevices = [{
    device = "/var/lib/swapfile";
    size = 16 * 1024; # 16 GB
  }];

  # ZRAM is recommended for star citizen nixos guide (TODO: need to install the physical RAM I have waiting in the wings and maybe sell my USED RAM?)
  zramSwap = { 
    enable = true; 
    memoryMax = 16 * 1024 * 1024 * 1024; # 16 GB ZRAM
  }; 

  boot.extraModprobeConfig = ''
    # Enable Scarlett 4i4 for Linux
    options snd_usb_audio vid=0x1235 pid=0x8212 device_setup=1

    # Security Patch for CVE-2026-31431 aka. CopyFail
    # & Dirty Frag
    install algif_aead /bin/false
    install esp4 ${pkgs.coreutils}/bin/false
    install esp6 ${pkgs.coreutils}/bin/false
    install rxrpc ${pkgs.coreutils}/bin/false
  '';

  # Use the systemd-boot EFI boot loader.
  boot.loader.efi.canTouchEfiVariables = true;

  # Only remember this many system configuration changes
  boot.loader.systemd-boot.configurationLimit = 42;
  boot.loader.systemd-boot.enable = true;

  boot.initrd.kernelModules = [ 
    "amdgpu" 
  ];

  boot.blacklistedKernelModules = [ 
    # Security Patch for CVE-2026-31431 aka. CopyFail
    "algif_aead" 

    # & Dirty Frag
    "esp4"
    "esp6"
    "rxrpc"
  ];

  systemd.tmpfiles.rules = 
  let
    rocmEnv = pkgs.symlinkJoin {
      name = "rocm-combined";
      paths = with pkgs.rocmPackages; [
        # Temporarily keep this minimal to avoid hipblaslt/rocblas build failures.
        # Re-add rocblas/hipblas later once the base system rebuild is stable.
        clr
      ];
    };
  in [
    "L+    /opt/rocm   -    -    -     -    ${rocmEnv}"
    "d /data/backups 0750 adam users -"
    "d /data/backups/villa 0750 adam users -"
    "d /data/llm 0755 root root -"
    "d /data/llm/ollama 0755 ollama ollama -"
    "d /data/llm/ollama/models 0755 ollama ollama -"
    "d /data/llm/ollama/audit 0750 ollama-audit ollama-audit -"
    "d /mnt/villa-bak 0755 root root -"
  ];

  hardware.amdgpu.opencl.enable = true;
  # Stock powerplay for stability. GFXOFF stays disabled via ppfeaturemask above.
  hardware.amdgpu.overdrive.enable = false;
  hardware.graphics.enable = true;
  hardware.graphics.package = pkgs.mesa;
  hardware.graphics.extraPackages = with pkgs; [
    #amdvlk
  ];
  hardware.graphics.enable32Bit = true; # Allow 32-bit programs
  hardware.enableAllFirmware = true;

  networking.hostName = "nxbx-dsktp"; # Define your hostname.
  networking.networkmanager.enable = true;
  # Share internet from wlp73s0 (or any uplink) to a device plugged into enp74s0.
  # NM shared mode assigns 10.42.0.1/24, runs DHCP/DNS, and NATs outbound.
  # PXE/TFTP/HTTP was in ./pxe-netboot.nix (currently disabled).
  networking.networkmanager.ensureProfiles.profiles."shared-enp74s0" = {
    connection = {
      id = "shared-enp74s0";
      type = "ethernet";
      interface-name = "enp74s0";
      autoconnect = "true";
      # Beat NM's auto-created "Wired connection 1" (client DHCP).
      autoconnect-priority = "100";
    };
    ethernet = { };
    ipv4.method = "shared";
    ipv6.method = "ignore";
  };
  networking.nat = {
    enable = true;
    externalInterface = "wlp73s0";
    internalInterfaces = [ "enp74s0" ];
  };
  networking.nameservers = [ "192.168.0.3" ];
  networking.hosts = {
    "192.168.0.1" = [ "router.home" ];
    "192.168.0.3" = [ 
        "nyx.home" 
        "cloud.nyx.home"
        "plex.nyx.home"
        "jellyfin.nyx.home"
        "emby.nyx.home"
        "audiobookshelf.nyx.home"
        "adguard.nyx.home"
        "frigate.nyx.home"
      ];
  };
  # enable VPN service (currently I have a NordVPN subscription)
  #myypo.services.custom.nordvpn.enable = false;
  # settings recommended in nordvpn.nix derivation
  #networking.firewall.checkReversePath = false;

  # Set your time zone.
  time.timeZone = "Australia/Perth";

  # Set to Australia locale
  i18n.defaultLocale = "en_AU.UTF-8";
  console = {
    packages = [ pkgs.terminus_font ];
    font = "${pkgs.terminus_font}/share/consolefonts/ter-i32b.psf.gz";
    useXkbConfig = true; # use xkbOptions in tty.
  };

  services = {

    ollama = {
      enable = true;
      # LLM weights live on /data (see AGENTS.md). Static user so tmpfiles can own the tree.
      user = "ollama";
      group = "ollama";
      home = "/data/llm/ollama";
      modelsDir = "/data/llm/ollama/models";
      # Local backend only. Public 11434 is the audit proxy (see ollama-audit.nix).
      host = "127.0.0.1";
      port = 11435;
      openFirewall = false;
      # loadModels not available in 24.05
      #loadModels = [
      #  "llama3.2:3b"   # 2.0 GB
      #  "mistral:7b"        # 4.1 GB
      #  "llama3:8b"         # 4.7 GB
      #  "deepseek-r1:7b"    # 4.7 GB
      #];
      # Qwen4 needs ≥0.40.21; keep Ollama on unstable with the other unstable packages.
      # Trying ROCm (AMD) vs prior Vulkan for decode speed on 7900 XTX; revert to
      # unstable.ollama-vulkan if ROCm mis-detects or is slower.
      package = unstable.ollama-rocm;
      ### vulkan = generic GPU, rocm = AMD
    };


    fstrim.enable = true; # for auto trim of ssds drives

    bitcoind."bitcoind" = {
      enable = false;
      dataDir = "/data/bitcoin";
      extraCmdlineOptions = [ 
        "-maxuploadtarget=1024" # Max 1GB upload per day
        "-maxconnections=25" # Max 25 Connections
        "-blocksonly" # Relay only blocks
        "-maxmempool=50" # Max mempool of 50MB
        "-par=1" # Limit bitcoind to 1 thread
        "-rpcthreads=1" # Limit bitcoind rpc api to 1 thread
      ];
      dbCache = 100; # Limit dbcache size to 100MB
      package = pkgs.bitcoind-knots;
    };

    ratbagd.enable = true; # HID configurator (Logitech mouse) use piper GUI

    # Tor - basic setup
    tor = { 
      enable = false;
      client.enable = true;
      controlSocket.enable = true;
    };
    

    displayManager = {
      # Set display manager (login window)
      sddm.enable = true;
      sddm.autoNumlock = true;

      # Enable autologin for a USER
      autoLogin.enable = true;
      autoLogin.user = "adam";

      # plasma 6 on xserver
      #defaultSession = "plasmax11";
      #or
      sddm.wayland.enable = true;

    };

    # Set a DE (plasma 6+)
    desktopManager.plasma6.enable = true;

    xserver = {

      # Enable the X11 windowing system.
      # Wayland should be considered in the future
      enable = true;

      # Make sure to use AMD
      videoDrivers = [ "amdgpu" ];

      # Set a DE (plasma 5)
      #desktopManager.plasma5.enable = true;

      # enable XFCE as a backup desktop env
      #desktopManager.xfce.enable = true;


    };

    lact.enable = true; # GPU Overclocking and extra control

    # Weekly restic backup of /home/adam/villa → /data/backups/villa
    # Compression: zstd (--compression max). Retention: 8 weekly snapshots.
    # Schedule: Monday 03:30 (Persistent catches up if the machine was off).
    # One-time: create the password file before the first run:
    #   mkdir -p ~/.config/restic
    #   openssl rand -base64 32 > ~/.config/restic/villa-password
    #   chmod 600 ~/.config/restic/villa-password
    # Wrapper on PATH after switch: restic-villa (snapshots/restore/mount).
    # Manual run: sudo systemctl start restic-backups-villa.service
    restic.backups.villa = {
      user = "adam";
      repository = "/data/backups/villa";
      passwordFile = "/home/adam/.config/restic/villa-password";
      paths = [ "/home/adam/villa" ];
      initialize = true;
      extraBackupArgs = [ "--compression" "max" ];
      pruneOpts = [ "--keep-weekly 8" ];
      timerConfig = {
        OnCalendar = "Mon *-*-* 03:30:00";
        Persistent = true;
      };
    };

    # On-plug restic backup of /home/adam/villa → USB labeled VILLA-BAK
    # Stick is ~115G vs ~110G villa — keep only 1 snapshot; /data job is the roomy primary.
    # Trigger: udev when VILLA-BAK appears (no calendar timer).
    # Verify: journalctl -u restic-backups-villa-usb -f ; restic-villa-usb snapshots
    # Manual: sudo systemctl start restic-backups-villa-usb.service
    restic.backups.villa-usb = {
      user = "adam";
      repository = "/mnt/villa-bak/restic";
      passwordFile = "/home/adam/.config/restic/villa-password";
      paths = [ "/home/adam/villa" ];
      initialize = true;
      # inhibitsSleep needs polkit for User=adam; skip it so plug-triggered runs work
      inhibitsSleep = false;
      extraBackupArgs = [ "--compression" "max" ];
      pruneOpts = [ "--keep-last 1" ];
      timerConfig = null;
    };

  };

  # Automount USB villa backup stick (absent at boot is fine)
  fileSystems."/mnt/villa-bak" = {
    device = "/dev/disk/by-label/VILLA-BAK";
    fsType = "ext4";
    options = [
      "noauto"
      "x-systemd.automount"
      "x-systemd.idle-timeout=600"
      "nofail"
    ];
  };

  # Start USB villa backup when the labeled stick is plugged in
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="block", ENV{ID_FS_LABEL}=="VILLA-BAK", TAG+="systemd", ENV{SYSTEMD_WANTS}+="restic-backups-villa-usb.service"
  '';

  # Ensure the USB is mounted and writable by adam before restic init/backup.
  # mkBefore: must run ahead of the module's preStart (restic cat/init as User=adam).
  systemd.services.restic-backups-villa-usb = {
    unitConfig.RequiresMountsFor = "/mnt/villa-bak";
    serviceConfig.ExecStartPre = lib.mkBefore [
      "+${pkgs.coreutils}/bin/mkdir -p /mnt/villa-bak/restic"
      "+${pkgs.coreutils}/bin/chown adam:users /mnt/villa-bak /mnt/villa-bak/restic"
    ];
  };

  # Turn On Numlock for all ttys with systemd 
  # It is a good idea to enable Numlock on Login in the DE (KDE) as well
  systemd.services.numLockOnTty = {
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = lib.mkForce (pkgs.writeShellScript "numLockOnTty" ''
        for tty in /dev/tty{1..6}; do
            ${pkgs.kbd}/bin/setleds -D +num < "$tty";
        done
      '');
      };
  };

  # Ollama models on /data — wait for the HDD mount before starting.
  # CPU/IO idle priority: see fleet-mesh.nix (Nice=19, idle sched, low weights).
  systemd.services.ollama.unitConfig.RequiresMountsFor = [ "/data/llm/ollama" ];

  # Warm dGPU after a cold power-on — crashes were happening when the die was still cold.
  # - restartIfChanged/stopIfChanged = false: nixos-rebuild must NOT restart this oneshot
  #   (otherwise switch blocks for the full stress-ng timeout).
  # - RemainAfterExit: once it has run this boot, stay "active" so activation won't start it again.
  # - Temp gate: skip if dGPU edge is already warm (warm reboot / mid-session).
  systemd.services.gpu-warmup = {
    description = "Warm up dGPU after cold boot";

    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-udev-settle.service" ];

    restartIfChanged = false;
    stopIfChanged = false;

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Nice = 19;
      IOSchedulingClass = "idle";
    };

    script = ''
      set -euo pipefail

      # dGPU on this host is DRM card1 (has junction/mem sensors); iGPU is card0
      # (no awk — systemd service PATH is minimal)
      temp_file=""
      for f in /sys/class/drm/card1/device/hwmon/hwmon*/temp1_input; do
        if [ -r "$f" ]; then
          temp_file=$f
          break
        fi
      done
      if [ -n "$temp_file" ]; then
        temp_c=$(( $(cat "$temp_file") / 1000 ))
        if [ "$temp_c" -ge 40 ]; then
          echo "dGPU already warm (''${temp_c}C); skipping warmup"
          exit 0
        fi
        echo "dGPU cold (''${temp_c}C); warming up..."
      else
        echo "Could not read dGPU temp at card1; warming up anyway..."
      fi

      sleep 15

      ${pkgs.stress-ng}/bin/stress-ng \
        --gpu 0 \
        --timeout 300 \
        --metrics-brief

      echo "GPU warmup complete."
    '';
  };

  # This is a Hello world systemd service written in bash
  #systemd.services.pointless = {
  #  serviceConfig = {
  #    ExecStart = "/home/adam/code/bash/systemd/pointless.sh";
  #    Restart="always";
  #    User = "adam";
  #    Type = "exec";
  #  };
  #};

  # Enable CUPS to print documents.
  services.printing.enable = false;

  #services.avahi.enable = true;
  #services.avahi.openFirewall = true;

  # Enable teamviewer
  services.teamviewer.enable = false;

  programs.localsend.enable = true; # quick file sharing


  # Enable Git and SSH
  programs.ssh.startAgent = true;
  programs.git = {
    enable = true;
    config = {
      init = {
        defaultBranch = "main";
      };
    };
  };

  # Enable the ability to run AppImages directly
  programs.appimage.binfmt = true;

  # Enable KDEConnect
  programs.kdeconnect.enable = true;

  # Enable Firefox
  programs.firefox.enable = false;

  # Enable steam
  programs.steam = {
    enable = true;
    dedicatedServer.openFirewall = true;
    remotePlay.openFirewall = true;
    package = pkgs.steam.override {
      extraPkgs = ps: with ps; [pango harfbuzz libthai];
      # extraEnv quotes values, so $XDG_RUNTIME_DIR would stay literal.
      # extraProfile is raw shell and expands at Steam start.
      extraProfile = ''
        export PRESSURE_VESSEL_IMPORT_OPENXR_1_RUNTIMES=1
        export PRESSURE_VESSEL_FILESYSTEMS_RW="$XDG_RUNTIME_DIR/wivrn/comp_ipc"
      '';
    };
  };

  programs.gamemode.enable = true;

  # Set the default editor
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    vimAlias = true;
    viAlias = true;
    configure = {
      customRC = ''
        set ignorecase
        set number relativenumber
        set nu rnu
        set mouse=a
	    set cc=80
	    set nolist
        set nohlsearch
        set nospell
        set tabstop=4
        set shiftwidth=4
        let g:onedark_config = {
          \ 'style': 'darker',
        \}
        colorscheme onedark

        let mapleader = " "

        set clipboard+=unnamedplus

        :nnoremap <leader>f :Telescope find_files<CR>
        :nnoremap <leader>g :Telescope live_grep<CR>
      '';
      packages.myVimPackage = with pkgs.vimPlugins; {
        start = [
          vim-floaterm
          onedark-nvim
          vim-nix vim-lua 
          python-syntax
          telescope-nvim telescope-live-grep-args-nvim
          harpoon
          nvim-treesitter.withAllGrammars
          kotlin-vim
          vim-fugitive
          nvim-lint
          {
              plugin = nvim-lspconfig;
              config = ''
                  lua << EOF
                  vim.lsp.enable('rust_analyzer')
                  EOF
              '';
          }
        ];
      };
    };
  };

  # Bluetooth Configuration
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Experimental = true;
      };
    };
  };

  security.pki.certificateFiles = [
    ./nyx.home.crt
  ];

  # Sound (Pipewire) configuration
  # rtkit is optional but recommended  
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true; # this also enables wireplumber by default
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # Enable XBox xbox controllers
  hardware.xpadneo.enable = true;

  # WiVRn ships its own Monado compositor. A second monado.socket made
  # Steam/OpenXR discovery compete with the Quest runtime.
  services.monado.enable = false;

  # Enable ZSA Moonlander udev rules and such
  hardware.keyboard.zsa.enable = true;

  # Enable Ledger Device
  hardware.ledger.enable = false;

  # Run Trezor Service
  services.trezord.enable = true;

  # Add .local/bin to PATH
  environment.localBinInPath = true;

  # Enable longer logs
  services.journald.settings.Journal = {
    Storage = "persistent";
    SystemMaxUse = "500M";
  };

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users."adam" = {
    isNormalUser = true;
    extraGroups = [
      "wheel" "video" "render" "audio" "networkmanager" "lp" "scanner" "libvirtd"
      "wireshark" "docker" "nordvpn"
    ];
    initialPassword = "adam";
    linger = true;
    packages = with pkgs; [
      # Custom Packages
      ## Lutris Override
      (lutris.override {
        extraPkgs = pkgs: [
          # List package dependencies here
          wineWow64Packages.stable
          winetricks
        ];
      })


      # Stable Packages
      alsa-lib freetype
      alsa-utils alsa-scarlett-gui # audio management
      audacity
      #authy
      #blender # use steam or flatpak
      brave
      #dropbox
      #element-desktop
      #feh # light-weight image viewer
      flameshot # screenshots
      #gh # Github CLI tool
      #gimp - use the flatpak version (because it updated to 3.0 first)
      #github-desktop
      #gitkraken
      #gnuradio
      google-chrome
      #guitarix # Guitar Amp Emulator
      #handbrake # use ffmpeg
      imagemagick
      inkscape
      kdePackages.kdenlive
      keepass xdotool
      keymapp # moonlander ZSA app
      #kid3 # Audio file meta data editor
      #krita # use the flatpak
      #lazygit
      #libreoffice # temporarily disabled: very long source build
      mangohud
      mangojuice
      fastfetch
      #obs-studio
      #obsidian # use flatpak
      #openttd
      #oh-my-git
      piper # for my Logitech logitech Mouse - Frontend for ratbagd mouse config daemon (requires services.ratbagd.enable)
      qdirstat
      #realvnc-vnc-viewer # failed to build when switching to flakes/26.05
      #rust-analyzer
      #scribus # OSS Alt for Publisher / InDesign / Affinity Designer
      #shotwell # photo viewer and management
      sparrow # Bitcoin wallet
      starship # customize shell prompt
      thunderbird
      transcribe
      trezor-suite trezor-udev-rules
      #units
      #vscode
      xclip # easy copy to clipboard from console
      # yt-dlp — see unstable-pkgs

      # ASIC Design Software - https://www.youtube.com/watch?v=Eu_crbcBdNM

      #magic-vlsi # VLSI layout tool written in Tcl
      #ngspice # The Next Generation Spice (Electronic Circuit Simulator)
      #xschem #  Schematic capture and netlisting EDA tool

      # Laser cutter/engraving tool
      #lightburn # Layout, editing, and control software for your laser cutter

    ] ++ unstable-pkgs;
  };


  # Enable Flatpak and helper services
  services.flatpak.enable = true; 
  services.dbus.enable = true;
  xdg.portal= {
    enable = true;
    # NOTE: use `xdg-desktop-portal-gtk` if GNOME
    wlr.enable = true;
    # gtk portal needed to make gtk apps happy
    extraPortals = with pkgs; [ 
      kdePackages.xdg-desktop-portal-kde 
    ];
  };

  # Enable auto sudo requests for supported apps
  security.polkit.enable = true;

  # testing out programs or services
  services = {

    # Netdata: Web-based System Monitoring App
    #netdata = {
    #  enable = true;
    #  package = pkgs.unstable.netdataCloud;
    #};

    # Web-based LDAP manager
    #portunus = { 
    #  enable = true;
    #  port = 20000;
    #  ldap.suffix="dc=example,dc=org";
    #};
  };

  programs.wireshark.enable = true;

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  # Available to all users (including root)
  environment.systemPackages = with pkgs; [
    #easyeffects # audio effects for pipewire audio
    # JACK apps: run `pw-jack <app>`. Global pipewire.jack.enable is deprecated.
    pipewire.jack

    appimage-run

    bat
    btop # better than btm


    #kdePackages.akonadi # storage service for PIM data
    #kdePackages.discover # for easier flatpak management
    #kdePackages.korganizer # Organizational assistant,
    kdePackages.okular # universal document viewer (replacing gwenviewer)
    #kdePackages.spectacle # screenshot application
    kdePackages.kcharselect # Tool to select and copy special characters

    eza #exa replacement # ls replacement
    fd # required for nvim telescope
    ffmpeg
    file
    fzf
    gcc
    git git-lfs
    gparted
    groff # fix for some --help outputs
    kitty # a better terminal emulator
    #kup bup # KDE Backup tool & backup + version control
    man # make sure I have man pages available
    mpv
    ncdu # Disk usage analyzer with an ncurses interface
    nh # NH is a modern helper utility aims to consolidate and reimplement some of the commands from the NixOS ecosystem
    nix
    #nordvpn #broken in 25.11 waiting for nordvpn to be added to nixpkgs
    #onionshare-gui # this is broken on nixos (use flatpak)
    ranger
    ripgrep # required for nvim telescope live-grep
    spice # virt manager helper
    sqlitebrowser
    stress-ng # Stress testing CPU, GPU, and more
    tldr
    #tor-browser
    tree
    #trickle # broken in 25.05
    unzip
    virt-manager
    vlc
    wget
    #wireshark
    #youtubeuploader # Scripted uploads to Youtube using Golang
    zip

  ];

  programs.tmux = {
    enable = true;
    escapeTime = 0;
    keyMode = "vi";
    shortcut = "b"; # this is the default: `Ctrl-b`
    plugins = with pkgs.tmuxPlugins; [
      sensible
      better-mouse-mode
    ];
    extraConfig = ''
      set -g status-keys vi
      set -g mode-keys vi

      # smart pane switching with awareness of vim splits
      bind h select-pane -L
      bind j select-pane -D
      bind k select-pane -U
      bind l select-pane -R
    '';

  };

  # ROCm/HSA: do not set HSA_OVERRIDE_GFX_VERSION.
  # A previous value of 10.3.0 was wrong for this host (dGPU gfx1100, iGPU gfx1036).
  # Leave unset so ROCm auto-detection works as designed; if an override is ever
  # required here, use gfx1100 (11.0.0) for the dGPU—not 10.3.0.
  environment.variables = {
      DSSI_PATH   = "$HOME/.dssi:$HOME/.nix-profile/lib/dssi:/run/current-system/sw/lib/dssi";
      LADSPA_PATH = "$HOME/.ladspa:$HOME/.nix-profile/lib/ladspa:/run/current-system/sw/lib/ladspa";
      LV2_PATH    = "$HOME/.lv2:$HOME/.nix-profile/lib/lv2:/run/current-system/sw/lib/lv2";
      LXVST_PATH  = "$HOME/.lxvst:$HOME/.nix-profile/lib/lxvst:/run/current-system/sw/lib/lxvst";
      VST_PATH    = "$HOME/.vst:$HOME/.nix-profile/lib/vst:/run/current-system/sw/lib/vst";
      AMD_VULKAN_ICD = "RADV";
    };

  # Required Virt-manager Options
  virtualisation.libvirtd.enable = true;
  programs.dconf.enable = true;

  # Install custom fonts
  fonts.packages = with pkgs.nerd-fonts; [
    droid-sans-mono
    jetbrains-mono
    hack
    meslo-lg
    noto
    ubuntu-sans
    ubuntu
    zed-mono
    pkgs.julia-mono
    pkgs.notonoto
  ];

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # List services that you want to enable:

  powerManagement.cpuFreqGovernor = "performance";

  # Enable the OpenSSH daemon.
  services.openssh.enable = true;



  # Open ports in the firewall.
  networking.firewall = {
    # Shared ethernet to the PXE laptop (DHCP/DNS/TFTP/HTTP from that link).
    trustedInterfaces = [ "enp74s0" ];
    # PXE ports (53/67/69/80) were opened in ./pxe-netboot.nix (currently disabled).
    allowedUDPPorts = [
      1194  # NordVPN service
    ];
    allowedTCPPorts = [
      443   # NordVPN service
      1234  # for testing dev web sites
      57621 # spotify local discovery
    ];
  };
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # TODO: Set up NordVPN via networking.wireguard (interface/peers config).
  # Store the WireGuard private key in sops-nix — do not commit secrets to this repo.
  networking.wireguard.enable = true;

  # Copy the NixOS configuration file and link it from the resulting system
  # (/run/current-system/configuration.nix). This is useful in case you
  # accidentally delete configuration.nix.
  system.autoUpgrade = {
    enable = true;
    allowReboot = false;
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "22.11"; # Did you read the comment?

  # Nix specific settings
  nixpkgs.config = {
    # Allow unfree packages
    allowUnfree = true;
    permittedInsecurePackages = [
                "openssl-1.1.1w"
                "openssl-1.1.1u"
                "openssl-1.1.1v"
                "python-2.7.18.6"
                "electron-24.8.6"
                "qbittorrent-4.6.4"
              ];
  };

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nix.settings.auto-optimise-store = true;

  nix.settings = {
    # Half of the 7950X (16 cores / 32 threads). One job with 16 cores so the
    # local native-CPU kernel and other cache-miss compiles get every thread.
    max-jobs = 1;
    cores = 16;
    # Add third-party cache without disabling the default cache.nixos.org.
    extra-substituters = [ "https://nix-community.cachix.org" "https://nix-citizen.cachix.org" ];
    extra-trusted-public-keys = [ "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=" "nix-citizen.cachix.org-1:lPMkWc2X8XD4/7YPEEwXKKBg+SVbYTVrAaLA2wQTKCo=" ];
  };

  # Apply Zen 4 CPU tuning only when the Nix daemon compiles locally (binary
  # cache misses). These variables are not part of derivation hashes, so
  # substituters still match and cached artifacts are used unchanged. We avoid
  # nixpkgs.hostPlatform.gcc.arch because that changes hashes and would force a
  # full local rebuild of the system instead of optimizing incidental builds.
  nix.envVars = {
    NIX_CFLAGS_COMPILE = "-march=znver4 -mtune=znver4 -O2";
    NIX_CXXFLAGS_COMPILE = "-march=znver4 -mtune=znver4 -O2";
    RUSTFLAGS = "-C target-cpu=znver4 -C opt-level=2";
    GOAMD64 = "v4";
  };

  # Automate Nix garbage collection
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
}


