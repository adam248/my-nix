# Local PXE / iPXE netboot server for clients on the shared ethernet link.
#
# Approach (matches NixOS manual "Booting from the netboot media (PXE)"):
#   serve bzImage + initrd + an iPXE script with the correct kernel cmdline.
# https://nixos.org/manual/nixos/stable/#sec-booting-from-pxe
#
# Pixiecore (services.pixiecore) is intentionally NOT used here: on this host
# NM shared-mode dnsmasq already owns DHCP/TFTP on enp74s0, and pixiecore's
# UDP/69 conflicts with that. Wiki pixiecore examples are fine on a normal LAN
# with dhcpNoBind; this direct-cable share needs dnsmasq + HTTP instead.
# https://wiki.nixos.org/wiki/Netboot
# https://search.nixos.org/options?query=services.pixiecore
#
# Prerequisites (configured in configuration.nix, not here):
#   - networking.networkmanager ensureProfiles shared-enp74s0 (10.42.0.1/24)
#   - networking.nat enp74s0 -> uplink (optional online menus)

{
  config,
  pkgs,
  lib,
  ...
}:

let
  # Gateway / next-server address NM shared mode assigns on enp74s0.
  pxeListenAddr = "10.42.0.1";

  installer = import "${pkgs.path}/nixos" {
    # Flake eval is pure — builtins.currentSystem is unset.
    system = pkgs.stdenv.hostPlatform.system;
    configuration =
      { config, lib, modulesPath, ... }:
      {
        imports = [ "${modulesPath}/installer/netboot/netboot-minimal.nix" ];
        # Smaller image = less RAM on the PXE client.
        netboot.squashfsCompression = "zstd -Xcompression-level 19";
        # Classic stage-1; systemd-initrd + root=fstab failed to find a root FS.
        boot.initrd.systemd.enable = lib.mkForce false;
        boot.kernelParams = [
          "boot.shell_on_fail"
          "loglevel=7"
        ];
        hardware.enableRedistributableFirmware = lib.mkForce true;
        services.openssh.enable = true;
        users.users.root.initialHashedPassword = lib.mkForce "";
        boot.zfs.forceImportRoot = false;
        system.stateVersion = config.system.nixos.release;
      };
  };

  nb = installer.config.system.build;

  # Drop root=* — netboot mounts squashfs from the initrd, not a disk/ISO.
  kernelCmdline = builtins.concatStringsSep " " (
    builtins.filter (p: !(lib.hasPrefix "root=" p)) installer.config.boot.kernelParams
  );

  # HTTP tree: bzImage, initrd, boot.ipxe (same role as release.nix netboot.ipxe).
  httpRoot = pkgs.runCommand "pxe-nixos-netboot" { } ''
    mkdir -p "$out"
    cp "${nb.kernel}/${installer.config.system.boot.loader.kernelFile}" "$out/bzImage"
    cp "${nb.netbootRamdisk}/initrd" "$out/initrd"
    cat > "$out/boot.ipxe" <<EOF
#!ipxe
echo Loading NixOS netboot installer from ${pxeListenAddr} ...
kernel http://${pxeListenAddr}/bzImage init=${nb.toplevel}/init initrd=initrd ${kernelCmdline}
initrd http://${pxeListenAddr}/initrd
boot
EOF
  '';

  netbootXyzSnp = pkgs.fetchurl {
    url = "https://boot.netboot.xyz/ipxe/netboot.xyz-snp.efi";
    hash = "sha256-bULD85JEyPOL+Qwa7cUg7DJiD5fsyc3uiJnk65V7IXU=";
  };

  menuIpxe = pkgs.writeText "menu.ipxe" ''
    #!ipxe
    set menu-timeout 20000

    :start
    menu Local PXE on nxbx-dsktp
    item --gap --  --------------------------------
    item nixos     NixOS netboot installer (local)
    item --gap --  --------------------------------
    item xyz       netboot.xyz online menu (needs internet)
    item shell     iPXE shell
    item reboot    Reboot
    choose --timeout ''${menu-timeout} --default nixos selected || goto nixos
    goto ''${selected}

    :nixos
    chain http://${pxeListenAddr}/boot.ipxe || goto failed
    goto start

    :xyz
    chain --autofree https://boot.netboot.xyz/menu.ipxe || chain --autofree http://boot.netboot.xyz/menu.ipxe || goto start
    goto start

    :shell
    shell
    goto start

    :reboot
    reboot

    :failed
    echo Boot failed — is pxe-http running on nxbx-dsktp?
    sleep 10
    goto start
  '';

  localVars = pkgs.writeText "local-vars.ipxe" ''
    #!ipxe
  '';

  tftpRoot = pkgs.runCommand "pxe-tftp-root" { } ''
    mkdir -p "$out"
    cp ${netbootXyzSnp} "$out/netboot.xyz.efi"
    cp ${menuIpxe} "$out/menu.ipxe"
    cp ${localVars} "$out/local-vars.ipxe"
  '';
in
{
  # iPXE firmware + menu via NM shared-mode dnsmasq TFTP/DHCP on enp74s0.
  environment.etc."NetworkManager/dnsmasq-shared.d/pxe-netboot.conf".text = ''
    log-dhcp
    enable-tftp
    tftp-root=${tftpRoot}
    dhcp-match=set:efi64,option:client-arch,7
    dhcp-match=set:efi64,option:client-arch,9
    dhcp-boot=tag:efi64,netboot.xyz.efi,${pxeListenAddr}
  '';

  # HTTP for bzImage / initrd / boot.ipxe (after iPXE chainloads).
  systemd.services.pxe-http = {
    description = "HTTP server for local NixOS netboot PXE";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    serviceConfig = {
      Type = "simple";
      Restart = "on-failure";
      RestartSec = "3s";
      ExecStart = "${pkgs.darkhttpd}/bin/darkhttpd ${httpRoot} --addr 0.0.0.0 --port 80";
    };
  };

  # Do not enable services.pixiecore alongside this module (TFTP/DHCP clash).
  services.pixiecore.enable = lib.mkDefault false;

  networking.firewall = {
    allowedUDPPorts = [
      53 # DNS (NM shared dnsmasq)
      67 # DHCP
      69 # TFTP (iPXE)
    ];
    allowedTCPPorts = [
      80 # pxe-http
    ];
  };
}
