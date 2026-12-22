{ pkgs, ... }:
# Full-duplex sync between the corporate CIFS share and the local villa copy.
# Unison is the bidirectional engine. `repeat=watch+1` uses inotify for local
# edits and a 1s rescan because remote CIFS updates do not emit inotify events.
let
  corpRoot = "/mnt/corp-projects";
  localRoot = "/home/adam/villa/projects/elvantis-projects";
  stateDir = "/home/adam/.local/state/corp-projects-sync";
  runner = pkgs.writeShellApplication {
    name = "corp-projects-sync";
    runtimeInputs = with pkgs; [
      coreutils
      util-linux
      unison
    ];
    text = ''
      set -euo pipefail
      mkdir -p ${localRoot} ${stateDir}

      cifs_ready() {
        findmnt -n -t cifs --mountpoint ${corpRoot} >/dev/null 2>&1 \
          && timeout 5 ls ${corpRoot} >/dev/null 2>&1
      }

      wait_for_cifs() {
        echo "corp-projects-sync: waiting for CIFS mount at ${corpRoot}"
        until cifs_ready; do
          sleep 1
        done
      }

      # Unison -mountpoint wants a path relative to a replica, not the replica
      # root itself. Keep Unison alive only while the CIFS mount is present so
      # an empty unmounted directory cannot look like a mass delete.
      while true; do
        wait_for_cifs
        echo "corp-projects-sync: mounted; starting Unison watch+1s scan"
        unison -silent \
          ${corpRoot} ${localRoot} \
          -auto \
          -batch \
          -times \
          -perms 0 \
          -dontchmod \
          -ignoreinodenumbers \
          -prefer newer \
          -repeat watch+1 \
          -retry 3 \
          -logfile ${stateDir}/unison.log \
          -ignore 'Path .archived' &
        unison_pid=$!

        while kill -0 "$unison_pid" 2>/dev/null; do
          if ! cifs_ready; then
            echo "corp-projects-sync: CIFS mount disappeared; stopping Unison"
            kill "$unison_pid" 2>/dev/null || true
            wait "$unison_pid" || true
            break
          fi
          sleep 1
        done

        wait "$unison_pid" || true
        sleep 1
      done
    '';
  };
in
{
  environment.systemPackages = [ pkgs.unison ];

  systemd.tmpfiles.rules = [
    "d ${localRoot} 0755 adam users -"
    "d ${stateDir} 0755 adam users -"
  ];

  systemd.services.corp-projects-sync = {
    description = "Full-duplex Unison sync of corp-projects and elvantis-projects";
    wantedBy = [ "multi-user.target" ];
    after = [
      "network-online.target"
      "corp-projects-ensure.service"
    ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "simple";
      User = "adam";
      Group = "users";
      ExecStart = "${runner}/bin/corp-projects-sync";
      Restart = "always";
      RestartSec = 2;
      Nice = 5;
    };
  };
}
