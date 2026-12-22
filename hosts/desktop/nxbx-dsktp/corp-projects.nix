{
  config,
  pkgs,
  ...
}:
# Corporate CIFS share on the fleet mesh peer 10.66.0.2.
# Password lives in sops: secrets/corp-projects.yaml
# Edit: nix develop -c sops hosts/desktop/nxbx-dsktp/secrets/corp-projects.yaml
let
  share = "//10.66.0.2/corp-projects";
  mountPoint = "/mnt/corp-projects";
  credentialsFile = config.sops.templates."corp-projects-credentials".path;
  ensure = pkgs.writeShellApplication {
    name = "corp-projects-ensure";
    runtimeInputs = with pkgs; [
      bash
      coreutils
      util-linux
      systemd
      gnugrep
    ];
    text = ''
      set -euo pipefail

      mount_unit=$(systemd-escape --path --suffix=mount ${mountPoint})
      automount_unit=$(systemd-escape --path --suffix=automount ${mountPoint})

      cifs_mounted() {
        findmnt -n -t cifs --mountpoint ${mountPoint} >/dev/null 2>&1
      }

      mounted_ok() {
        cifs_mounted && timeout 5 ls ${mountPoint} >/dev/null 2>&1
      }

      if mounted_ok; then
        exit 0
      fi

      if cifs_mounted; then
        echo "corp-projects: stale CIFS mount at ${mountPoint}; unmounting"
        umount -l ${mountPoint} || true
      fi

      if [[ ! -s ${credentialsFile} ]] || ! grep -qE '^password=.+' ${credentialsFile} \
        || grep -qx 'password=REPLACE_WITH_SOPS' ${credentialsFile}; then
        echo "corp-projects: set corp-projects-password with sops before mounting" >&2
        exit 1
      fi

      if ! timeout 3 bash -c 'exec 3<>/dev/tcp/10.66.0.2/445'; then
        echo "corp-projects: 10.66.0.2:445 not reachable; will retry"
        exit 0
      fi

      echo "corp-projects: share reachable; remounting ${mountPoint}"
      systemctl reset-failed "$mount_unit" "$automount_unit" || true
      systemctl start "$automount_unit"
      # Use the systemd mount unit. Calling mount(8) on the autofs path
      # makes mount.cifs chdir into a failed automount and return ENODEV.
      if ! systemctl start "$mount_unit"; then
        echo "corp-projects: CIFS mount failed" >&2
        systemctl reset-failed "$mount_unit" || true
        systemctl start "$automount_unit" || true
        exit 1
      fi

      if mounted_ok; then
        echo "corp-projects: mounted ${share} at ${mountPoint}"
        exit 0
      fi

      echo "corp-projects: mount attempt did not produce a usable share" >&2
      exit 1
    '';
  };
in
{
  boot.supportedFilesystems = [ "cifs" ];
  environment.systemPackages = [ pkgs.cifs-utils ];

  sops.secrets.corp-projects-password = { };

  sops.templates."corp-projects-credentials" = {
    content = ''
      username=adam
      password=${config.sops.placeholder.corp-projects-password}
    '';
    mode = "0400";
  };

  systemd.tmpfiles.rules = [
    "d /mnt/corp-projects 0755 adam users -"
  ];

  fileSystems.${mountPoint} = {
    device = share;
    fsType = "cifs";
    options = [
      "credentials=${credentialsFile}"
      "uid=1000"
      "gid=100"
      "vers=3.0"
      "nofail"
      "noauto"
      "x-systemd.automount"
      "_netdev"
      "x-systemd.mount-timeout=30s"
      "x-systemd.after=wireguard-wg0.service"
      "x-systemd.after=run-secrets.d.mount"
    ];
  };

  systemd.services.corp-projects-ensure = {
    description = "Mount //10.66.0.2/corp-projects if the share is reachable";
    after = [
      "network-online.target"
      "wireguard-wg0.service"
      "run-secrets.d.mount"
    ];
    wants = [
      "network-online.target"
      "wireguard-wg0.service"
    ];
    unitConfig.ConditionPathExists = credentialsFile;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${ensure}/bin/corp-projects-ensure";
    };
  };

  systemd.timers.corp-projects-ensure = {
    description = "Check corp-projects CIFS share every 15 minutes";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "15min";
      Persistent = true;
      Unit = "corp-projects-ensure.service";
    };
  };
}
