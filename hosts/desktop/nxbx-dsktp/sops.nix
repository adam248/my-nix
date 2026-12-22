{ ... }:
# Host secret decrypt: SSH host key -> age. User edits with the local age key.
{
  sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
  sops.defaultSopsFile = ./secrets/corp-projects.yaml;
}
