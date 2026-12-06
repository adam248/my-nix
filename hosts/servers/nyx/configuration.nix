# Edit this configuration file to define what should be installed on
# your system. Help is available in the configuration.nix(5) man page, on
# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).

{ config, lib, pkgs, ... }:

{

  imports =
    [
      # Include the results of the hardware scan.
      ./hardware-configuration.nix
      "${builtins.fetchTarball "https://github.com/nix-community/disko/archive/master.tar.gz"}/module.nix"
      ./disko-config.nix
      ./mergerfs-mover.nix
      # Custom packages not in nixpkgs yet
      ./vendor/dualarr/module.nix
      ./vendor/courarr/module.nix
      ./vendor/sonarr-sequential/module.nix
    ];

  # Vendor packages for Dualarr / Courarr (Node 24 apps; no nixpkgs modules yet)
  nixpkgs.overlays = [
    (final: prev: {
      dualarr = final.callPackage ./vendor/dualarr/package.nix { };
      courarr = final.callPackage ./vendor/courarr/package.nix { };
    })
  ];

  # Use the GRUB 2 boot loader.
  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
    configurationLimit = 4; # must have, as we ran out of space in /boot
  };

  boot.loader.efi.efiSysMountPoint = "/boot/efi";

  # Security Patch for CVE-2026-31431 aka. CopyFail
  boot.blacklistedKernelModules = [ "algif_aead" ];
  boot.extraModprobeConfig = "install algif_aead /bin/false";

  ### ---- Auto-reboot on crash or hang section ------------------------------
  ### If the server is rebooting too often or too randomly, this is the area to check...

  # Hardware watchdog (SP5100 TCO): reset the board if the system freezes
  systemd.settings.Manager = {
    RuntimeWatchdogSec = "60s";
    RebootWatchdogSec = "5min";
  };

  # Reboot automatically 10s after a kernel panic, instead of sitting frozen
  boot.kernelParams = [ 
    "panic=10" 
    "watchdog.stop_on_reboot=0" # keep the SP5100 running through the reset call
    "reboot=pci" # full reset via port 0xCF9 instead of the default method - a more deeper reboot when using a software reboot
    ];

  # Boot timeout: force a reboot if normal boot isn't reached in 5 minutes
  # systemd boot watcher (auto reboots if current boot is taking too long
  systemd.targets.multi-user.unitConfig = {
    JobTimeoutSec = "5min";
    JobTimeoutAction = "reboot-force";
  };

  ### ------------------------------------------------------------------------

  # Nvidia drivers for P4000
  services.xserver.videoDrivers = [ "nvidia" ];


  # Moved from hardware-configuration.nix
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver	# VA-API "iHD" driver for Arc
      vpl-gpu-rt		# oneVPL / QuickSync runtime for Arc
      intel-compute-runtime	# optional: OpenCL (helps HDR tone mapping)
    ];
  };

  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = false;
    powerManagement.finegrained = false;
    open = false;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  hardware.coral.pcie.enable = true;

  # Define on which hard drive you want to install Grub.
  # this is set by disko -> # boot.loader.grub.device = "/dev/sda"; # or "nodev" for efi only

  networking.hostName = "nyx"; # Define your hostname.
  networking.domain = "home"; # fqdn = nyx.local
  networking.networkmanager.enable = true; # Easiest to use and most distros use this by default.

  # Set your time zone and locale.
  i18n.defaultLocale = "en_AU.UTF-8";
  time.timeZone = "Australia/Perth";

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.adam = {
    isNormalUser = true;
    extraGroups = [ "wheel" "media" "render" "video" "coral" ]; # Enable ‘sudo’ for the user.
    packages = with pkgs; [
    ];
    openssh.authorizedKeys.keys = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDib7NjQONFsnHSFqGzd1ozleQz3vsJfm9G7l69SHKoXE6jaKYGuz6sL4LLBGsRAT5KjFi5JNznVNKirf7iAwI8Qra+IAnoPwCtZ5ftVs5sv9g+unccZh+R3FyS1fbGfSlqAmFn9v0UNP4mJXEhX2GM4/hw/8Unp0b9fFMDvf56ldvvCENOy6dZVXhsSbDV423DLsKv0GVousebdW+f4Z0vqKC6H6/T/AJRB7WS/NLeXNW+762nOs/aPkEZ17E7Pe1N1H3WZu3jZivIcXfnNsVpu68133aFX8eZPiMRtbeVBh3T1nbeCrdkSE9oi9m9/Q6DahEtG6N/sZha8RLfYaP4srX/9xhMa/iZiexQ/4INFrUxH8DmKjmr1FF8lpsMcIAg6sjBGpx0rjWJ5HslrIxircl7k8rlk6AtPVPmWj9/vdHL2vq9/Tr+kT9LVHw7L0piGoZkI0K7z++ao2TlOBV8M8Jm19NpBBrL12CeK63QySuNGsCb5XCvtasCNRJIkdBa1u7P3qd7XxEakzaO5OAwnzxptNTuYIiQ33BDEzrfOSEs3jJ71EfrMO1bdTnCj2eDsttuUtdV01cIe1M8W85FetaxHJiGdWTD9ngvQPrs9t1Hf0Hipt1n4hZZEpZN0uDqfLJcVOR62cmz7WHMndfmuk+0ko2aZW5IDbW8JYMItQ== adam@nxbx-dsktp"
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQC2LBHfbPz9xU0GlMVS6l8Vg6FN2krBGHZ0sg4KcOVCg5fNLqNSIogUo4izZklmTIbXeFv2HrIoSUnlOsojouhda7jsGqY8aJhELdNAMTql3BiDKZVPmP5JiWZIqn6i+fVtpdKQjgEFY0iZwpxXzVKjz/Uq5XVfAI8bb/Li/7fQvHpNBziHcdGp6nt16T8dLoXZabo2kgpo7dgwzzzgH5ohedKI7Oo3tHXhYKEgXUXJVBVrtM4HxOy9RcJ+hQPB9OLI4O6RTfk8Pl5NTgxxz3lUKoVQyCRsKJkdP4rFWnN5jMoVfH2EoZEAs17KvXYqxvg2qBs72pXDLt1CHOQKFpIF66msGV5wxPs2RjkY+RXchqClFIx3M4KNFAbAh9UQp5ofbx3YO+/Vbv68pf2MNGJoYsO/iMwJmacg5BXb3t7lG5m7xMNU4VKZf55gJVby4dPmU1/NH0q910mwxbOUcquBylHg720Y8FPoHYvQi9nPu4SGdHBc+STRh3XWKYlSjSqBbhHWFYclSAxFUrVeoA4k4nQpPjMsVGs9y8VCpcoeEpMAbCRWk91b9q6OyxVWgdHzqheUiy9So72szPa34HM5iifjyhKZv4cz/BfczoH6JOZ1+1OYMXOmzv+snK0mm8ECukHqs6ELJOIXaoRGEVTlI2AlBuUG/KgCexxk/atTmQ== adam@nxbx-dsktp"
    ];
  };

  users.groups.media = {};

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    disko
    fastfetch
    ffmpeg-full
    git
    ipmitool
    mergerfs
    neovim
    nixpkgs-fmt
    nvme-cli
    smartmontools
    stress-ng
    tldr
    tmux
    yt-dlp
  ];

  # MergerFS setup fstab entries

  fileSystems."/mnt/hdds" = {
    # "slow" storage disks
    fsType = "fuse.mergerfs";
    device = "/mnt/hdd-pool/*";
    options = [
      "cache.files=partial"
      "dropcacheonclose=true"
      "category.create=mfs"
    ];
  };
  
  fileSystems."/media" = {
    # "fast"+"slow" storage disks
    fsType = "fuse.mergerfs";
    device = "/mnt/ssd-pool/*:/mnt/hdds";
    options = [
      "cache.files=partial"
      "dropcacheonclose=true"
      "category.create=ff"
    ];
  };



  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  programs.mtr.enable = true;
  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
  };

  # Security
  # no longer needed because I made my own wildcard crt at /etc/nginx/certs/nyx.home.crt
  #security.acme = {
  #  acceptTerms = false;
  #  defaults.email = "adjbutler+acme@gmail.com";
  #  defaults.server = "http://ca.nyx.home";
  #};

  # List services that you want to enable:

  services.mergerfs_mover = {
    enable = true;
    scriptPath = /etc/nixos/scripts/mergerfs_cache_mover.py;
    time = "02:30";
  };

  # rabbitmq was running and failing at each build for an unknown reason
  # so I have manually disabled it here
  services.rabbitmq.enable = false;

  # Enable the OpenSSH daemon.
  services.openssh.enable = true;

  services.nginx.enable = true;
  services.nginx.virtualHosts = {
    
    "frigate.nyx.home" = {
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";
    };

    "qbittorrent.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:10088";
      };

      extraConfig = ''
      proxy_http_version 1.1;
      # headers recognized by qBittorrent
	proxy_set_header   Host               $proxy_host;
	proxy_set_header   X-Forwarded-For    $proxy_add_x_forwarded_for;
	proxy_set_header   X-Forwarded-Host   $http_host;
	proxy_set_header   X-Forwarded-Proto  $scheme;
      '';
    };

    "seerr.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:5055";
      };
    };

    "scrutiny.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:8111";
      };
    };

    "adguard.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:5353";
      };
    };

    "vault.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:${toString config.services.vaultwarden.config.ROCKET_PORT}";
      };
    };

    "plex.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:32400";
      };
    };

    "jellyfin.nyx.home" = {
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:8096";
        proxyWebsockets = true;
      };
    };

    "emby.nyx.home" = {
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        # Emby container on 8097 so it does not clash with Jellyfin :8096
        proxyPass = "http://127.0.0.1:8097";
        proxyWebsockets = true;
      };
    };

    "cloud.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";
    };

    "office.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";
    };

    "deluge.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:8112";
      };
    };

    "sabnzbd.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:8080";
      };
    };

    "prowlarr.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:9696";
      };
    };

    "flaresolverr.nyx.home" = {
      # Without SSL this SNI falls through to the default HTTPS vhost (AdGuard → /login.html).
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:8191";
      };
    };

    "sonarr.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:8989";
      };
    };

    "radarr.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:7878";
      };
    };

    "lidarr.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:8686";
      };
    };

    "readarr.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:8787";
      };
    };

    "bazarr.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:6767";
      };
    };

    "audiobookshelf.nyx.home" = {
      # force HTTPS
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:8696";
      };
    };

    "dualarr.nyx.home" = {
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        proxyPass = "http://127.0.0.1:${toString config.services.dualarr.port}";
      };
    };

    "courarr.nyx.home" = {
      forceSSL = true;
      sslCertificate = "/etc/nginx/certs/nyx.home.crt";
      sslCertificateKey = "/etc/nginx/certs/nyx.home.key";

      locations."/" = {
        # Courarr serves the web UI *and* Sonarr/Radarr feed URLs on this port
        proxyPass = "http://127.0.0.1:${toString config.services.courarr.port}";
      };
    };

  };

  # Frigate NVR
  
  ## Setting up file structure for video recordings to use the hard drive pool (skipping the ssd)
  fileSystems."/var/lib/frigate" = {
    device = "/metadata/frigate";
    options = [ "bind" ];
  };

  fileSystems."/var/lib/frigate/recordings" = {
    device = "mnt/hdds/frigate/recordings";
    options = [ "bind" ];
  };

  fileSystems."/var/lib/frigate/exports" = {
    device = "mnt/hdds/frigate/exports";
    options = [ "bind" ];
  };

  systemd.services.frigate.unitConfig.RequiresMountsFor = [
    "/var/lib/frigate"
    "/var/lib/frigate/recordings"
    "/var/lib/frigate/exports"
  ];

  ## Create the service 'frigate' nvr
  services.frigate = {
    enable = true;
    hostname = "frigate.nyx.home";

    preCheckConfig = ''
      export FRIGATE_RTSP_PASSWORD=dummy
      '';

    settings = {
      audio = {
        enabled = true;
	listen = [ "bark" "speech" "yell" "scream" "glass" "car_alarm" "siren" "fire_alarm" ];
	# min_volume = 500 	# raise if you get false triggers
      };
      mqtt.enabled = false;
      ffmpeg.path = "${pkgs.ffmpeg-full}";

      # Coral does all object dectection
      detectors.coral = {
        type = "edgetpu";
	device = "pci";
      };

      # P4000 (NVDEC) decodes the detect streams
      ffmpeg.hwaccel_args = "preset-nvidia";

      detect = {
        enabled = true;
	fps = 5;		# plenty for people/cars; keeps load low
      };

      record = {
        enabled = true; 	# main stream copied as-is, no transcoding
	retain = { days = 3; mode = "all"; };
	alerts = {
          pre_capture = 5;
	  post_capture = 5;
	  retain = { days = 30; mode = "all"; };
	};
        detections.retain = { days = 30; mode = "all"; };	
	sync_recordings = true;
      };
      snapshots.enabled = true;

      ffmpeg.output_args.record = "preset-record-generic-audio-aac";
      ffmpeg.apple_compatibility = true;

      cameras =
        let 
	  nvr = "rtsp://frigate:{FRIGATE_RTSP_PASSWORD}@192.168.0.2:554/Streaming/Channels";
	  mkCam = ch: width: height: extra: lib.recursiveUpdate {
	    ffmpeg.inputs = [
	      { path = "${nvr}/${toString ch}02"; roles = [ "detect" "audio" ]; } # substream
	      { path = "${nvr}/${toString ch}01"; roles = [ "record" ]; } # main stream
	    ];
	    detect = { inherit width height; };
	    motion.threshold = 40;
	    motion.contour_area = 30;
	  } extra;
        in
	{
	  frontyard	= mkCam 1 640 360 {
            motion.improve_contrast = true;
	    motion.mask = [
	      "0,0,1,0,1,0.327,0,0.286"
	      "0.252,0.922,0.574,0.927,0.578,1,0.25,1"
	    ];
	    zones.Frontyard = {
              coordinates = "1,0.534,1,1,0,1,0.003,0.681,0.157,0.319,0.89,0.375";
	      loitering_time = 0;
	    };
	  };

	  driveway	= mkCam 2 640 360 {
            motion.mask = [ "0,0,1,0,1,0.1,0,0.067,0,0.034" ];
            zones.Driveway = {
              coordinates = "0.162,0.205,0.393,0.177,0.796,0.586,0.122,0.79";
              loitering_time = 3;
            };
	  };

	  sidedoor	= mkCam 3 640 360 { enabled = false; }; # temp disable due to hikvision issue

	  backdoor	= mkCam 4 640 360 {
            motion.mask = [ "0,0,1,0,1,0.078,0,0.063" ];
            zones = {
	      Back_Patio = {
                coordinates = "0.145,0.408,0.61,0.161,0.82,0.275,0.601,0.507,0.918,0.752,0.856,1,0,1,0,0.401";
                loitering_time = 0;
              };
		Backyard = {
		  coordinates = "1,0.141,0.684,0.024,0.632,0.164,0.824,0.276,0.611,0.506,0.922,0.745,1,0.41";
		  loitering_time = 0;
		};
	      };
          };
       };
       };
  };

  # Device access for the Coral and GPU, plus the camera password kept out of the Nix store
  systemd.services.frigate.serviceConfig = {
    SupplementaryGroups = [ "coral" "video" "render" ];
    EnvironmentFile = "/etc/nixos/secrets/frigate.env";
  };

  # Audiobookshelf
  services.audiobookshelf = {
    enable = true;
    port = 8696;
    #changing this dataDir from the default seems to break audiobookshelf?
    #dataDir = "/metadata/audiobookshelf";
    group = "media";
  };

  # The Arr Suite
  services.deluge.enable = true;   	# Deluge - torrent download client with WebUI (port 8112)
  services.qbittorrent = { 		# qBittorrent - replacing Deluge
  	enable = true;
	webuiPort = 10088;
	openFirewall = true;
	group = "media";
	profileDir = "/metadata/qbittorrent/";
	serverConfig = {

	  LegalNotice.Accepted = true;

	  BitTorrent = {
	    MergeTrackersEnabled = true;
	    Session = {
	      AddTorrentStopped = false;
	      AnonymousModeEnabled = true;
	      GlobalMaxInactiveSeedingMinutes = 14400;
	      GlobalMaxRatio = 1;
	      GlobalMaxSeedingMinutes = 14400;
	      ProxyPeerConnections = true;
	      ShareLimitAction = "Remove";
	      DefaultSavePath = "/media/downloads/complete";
	      TempPathEnabled = true;
	      TempPath = "/media/downloads/incomplete";
	      TorrentExportDirectory = "/media/downloads/torrentfiles";
	    };
	  };

	  Network = {
	    Proxy = {
	      Type = "SOCKS5";
	      Port = 1080; # or "@Variant(\0\0\0\x85\x4\x38)"
	      AuthEnabled = true;
	      HostnameLookupEnabled = true;
	      IP = "nl.socks.nordhold.net";
	      Username = "xi62thGLWnipoh7DQbSPo4Rr";
	      Password = "8HMghrneJQZ7yk945QNCwo33";
	      Profiles = {
	        BitTorrent = true;
		Misc = true;
		RSS = true;
	      };

	    };
	  };

	  Preferences = {

	    WebUI = {
	      Username = "adam";
	      Password_PBKDF2 = "Hvm9vw0bwRAVzlyCJJ3Jrw==:rLhYkJko/mTNc5eHsnKkr+JKd+2LtYQ1oEmeTnmoYBEC6PwrN0wAkhubEexw3IJbft3o4/0bOtBOZk8tqQQB0Q==";

	      AlternativeUIEnabled = true;
	      RootFolder = "${pkgs.vuetorrent}/share/vuetorrent";

	    };

	    General.Locale = "en";

	  };
	};
  }; 	
  services.sabnzbd.enable = true;  	# SABnzbd - usenet download client 
  services.prowlarr.enable = true; 	# Prowlarr - torrent and usernet indexer and download manager
  services.flaresolverr.enable = true; 	# Flaresolverr - a proxy server to resolve Cloudflare's DDoS protection challenages
  services.sonarr.enable = true; 	# Sonarr - Series (TV/Anime/Shows) automatic downloader
  services.radarr.enable = true; 	# Radarr - Movies/Films automatic downloader
  services.lidarr.enable = true; 	# Lidarr - Music automatic downloader
  services.readarr.enable = true; 	# Readarr - Books automatic downloader
  services.bazarr.enable = true;   	# Bazarr - Subtitle automatic downloader for Sonarr & Radarr
  services.jellyseerr.enable = true;  	# Overseerr - A beautiful request media web app

  # Custom-vendored Arr companions (see ./vendor/{dualarr,courarr}/)
  services.courarr.enable = true;	# Courarr - AniList/TMDB import lists for Sonarr & Radarr
  services.dualarr.enable = true;	# Dualarr - dual-audio upgrades for anime in Sonarr

  # Arr apps TODO to add later
  services.calibre-web.enable = false;	# Calibre - eBook manager webui
  services.calibre-server.enable = false;# Calibre - eBook manager daemon

  #LazyLibrarian

  # Arr apps not available on nixos yet
  #services.tdarr.enable = false;  	# Tdarr - automatic transcoder
  #services.mylar3.enable = false;  	# Mylar3 - Comics downloader
  #services.speakarr.enable = false;  	# Speakarr - ebooks AND audiobooks fetcher (it might replace readarr...?)

  # Arr apps I will not use but should be aware of if other's break
  #services.ombi.enable = false;   	# Ombi - simple request movies/tv shows web app

  services.flaresolverr.openFirewall = true;
  
  services.deluge = {
    group = "media";
    dataDir = "/metadata/deluge"; 
    web.enable = true; # IMPORTANT NOTE: There are 2 different services for deluge. deluged.service - the daemon and delugeweb.service
  };

  services.sabnzbd = {
    group = "media";
    configFile = "/metadata/sabnzbd/sabnzbd.ini";
  };

  services.sonarrSequentialSeasonMonitor.enable = true;
  services.sonarr = {
    dataDir = "/metadata/sonarr";
    group = "media";
  };
  services.radarr = {
    dataDir = "/metadata/radarr";
    group = "media";
  };
  services.lidarr = {
    dataDir = "/metadata/lidarr";
    group = "media";
  };
  services.readarr = {
    dataDir = "/metadata/readarr";
    group = "media";
  };
  services.bazarr = {
    group = "media";
  };

  services.courarr = {
    dataDir = "/metadata/courarr";
    group = "media";
    port = 6161;
  };

  services.dualarr = {
    dataDir = "/metadata/dualarr";
    group = "media";
    port = 6162;
    # Check files: same library Sonarr uses (read-only). Path mapping in Dualarr UI if needed.
    mediaPaths = [ "/media" ];
  };


  # Samba network shares
  services.samba = {
    enable = true;
    openFirewall = true;
    settings = {
      global = {
        "security" = "user";
      };
      "public" = {
        "path" = "/media";
	"browseable" = "yes";
	"read only" = "yes";
	"guest ok" = "yes";
	"comment" = "Public nyx.home samba share";
      };
      "private" = {
        "path" = "/media";
	"browseable" = "yes";
	"read only" = "no";
	"guest ok" = "no";
	"create mask" = "0644";
	"directory mask" = "0755";
	"force user" = "plex";
	"force group" = "media";
      };
    };
  };

  # Nextcloud
  services.nextcloud = {
    enable = true;
    hostName = "cloud.nyx.home";

    package = pkgs.nextcloud32;

    database.createLocally = true;

    maxUploadSize = "16G";
    https = true;

    extraApps = with config.services.nextcloud.package.packages.apps; {
      inherit calendar contacts mail notes onlyoffice tasks;
    };

    settings = {
      overwriteprotocol = "https"; 
      default_phone_region = "AU";
    };

    config = {
      dbtype = "pgsql";
      adminuser = "adam";
      adminpassFile = "/metadata/nextcloud/admin-pass";
    };

    home = "/metadata/nextcloud";
  };

  services.onlyoffice = {
    enable = false;
    hostname = "office.nyx.home";
  };

  # Plex
  services.plex = {
    enable = true;
    openFirewall = true;
    dataDir = "/metadata/plex";
    group = "media";
    extraPlugins = [
      (builtins.path {
        name = "Audnexus.bundle";
	path = pkgs.fetchFromGitHub {
	  owner = "djdembeck";
	  repo = "Audnexus.bundle";
	  rev = "v1.3.2";
	  sha256 = "sha256-BpwyedIjkXS+bHBsIeCpSoChyWCX5A38ywe71qo3tEI=";
	};
      })
    ];
    extraScanners = [
      (pkgs.fetchFromGitHub {
        owner = "ZeroQI";
	repo = "Absolute-Series-Scanner";
	rev = "048e8001a525ba1c04afda2aa2005feb74709eb8";
	sha256 = "sha256-+j4BiGjB3vAmMYjALI+4SNyj1zlriKE0qaCNQOlmpuY=";
      })
    ];
  };

  # Jellyfin — native module. openFirewall=false avoids UDP/1900 clash with Plex DLNA.
  # https://jellyfin.nyx.home → 127.0.0.1:8096  (libraries: /media, group=media)
  services.jellyfin = {
    enable = true;
    openFirewall = false;
    group = "media";
  };

  # Emby — not in nixpkgs; official image via podman, localhost:8097 only (no host net / DLNA fight).
  # https://emby.nyx.home → 127.0.0.1:8097
  # If 502: ssh nyx → systemctl status podman-emby; journalctl -u podman-emby -n 80 --no-pager
  users.users.emby = {
    isSystemUser = true;
    group = "media";
    home = "/var/lib/emby";
    createHome = true;
  };
  systemd.tmpfiles.rules = [
    "d /var/lib/emby 0750 emby media -"
  ];
  virtualisation.podman.enable = true;
  virtualisation.oci-containers = {
    backend = "podman";
    containers.emby = {
      image = "emby/embyserver:latest";
      autoStart = true;
      ports = [ "127.0.0.1:8097:8096" ];
      volumes = [
        "/var/lib/emby:/config"
        "/media:/media:ro"
      ];
      environment = {
        UID = toString config.users.users.emby.uid;
        GID = toString config.users.groups.media.gid;
        GIDLIST = toString config.users.groups.media.gid;
      };
      # Keep the unit retrying after image-pull / first-boot races
      extraOptions = [ "--pull=missing" ];
    };
  };

  # Scrutiny Hard Drive health monitor
  services.scrutiny = {
    enable = true;
    settings.web.listen.port = 8111;
    openFirewall = false;
    collector.enable = true;
  };

  # Adguard Home for DNS management
  services.adguardhome = {
    enable = true;
    port = 5353;
    openFirewall = false;
    #extraArgs = [ "--web-addr 0.0.0.0:5353" ];
    settings = {
      users = [
        {
	  name = "adam";
          password = "$2y$10$Z5gGWWiPccqszk1eV29uv.pNYiuaaDFeaIW2VCXg2UmBrZmPa85zy"; # secure pass
	}
      ];
    };
  };

  # Vaultwarden Password Manager
  services.vaultwarden = {
    enable = true;
    config = {
      ROCKET_ADDRESS = "0.0.0.0";
      ROCKET_PORT = 8222;
    };
  };

  networking.firewall = 
    { 
      enable = true;
      allowedTCPPorts = [
        53 # adguard
	80 # nginx
	443 # nginx
	32469 # plex DLNA server
      ];
      allowedUDPPorts = [
        53 # adguard
        1900 # plex DLNA server
      ];
    };

  networking = {
    interfaces.enp65s0f0.ipv4.addresses = [
      {
        address = "192.168.0.3";
        prefixLength = 24;
      }
    ];
    defaultGateway = "192.168.0.1";
    nameservers = [ "1.1.1.1" "8.8.8.8" ];
    hosts = { 
      "192.168.0.1" = [ "router.home" ];
      "192.168.0.3" = [ "nyx.home" "cloud.nyx.home" ]; 
    };
  };

  # Copy the NixOS configuration file and link it from the resulting system
  # (/run/current-system/configuration.nix). This is useful in case you
  # accidentally delete configuration.nix.
  system.copySystemConfiguration = true;

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nixpkgs.config.allowUnfree = true;

  # This option defines the first version of NixOS you have installed on this particular machine,
  # and is used to maintain compatibility with application data (e.g. databases) created on older NixOS versions.
  #
  # Most users should NEVER change this value after the initial install, for any reason,
  # even if you've upgraded your system to a new NixOS release.
  #
  # This value does NOT affect the Nixpkgs version your packages and OS are pulled from,
  # so changing it will NOT upgrade your system - see https://nixos.org/manual/nixos/stable/#sec-upgrading for how
  # to actually do that.
  #
  # This value being lower than the current NixOS release does NOT mean your system is
  # out of date, out of support, or vulnerable.
  #
  # Do NOT change this value unless you have manually inspected all the changes it would make to your configuration,
  # and migrated your data accordingly.
  #
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "24.05"; # Did you read the comment?

}

