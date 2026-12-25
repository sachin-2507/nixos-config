# User definition for `iitzrohan`.
# Preserves the existing mutable password in /etc/shadow while declaring
# groups and subordinate UID/GID ranges (required for rootless Podman & Distrobox).
{ ... }:
{
  users.users.iitzrohan = {
    isNormalUser = true;
    description = "Rohan Thakur";
    extraGroups = [
      "wheel"
    ];
    autoSubUidGidRange = true;
  };

  # Declarative Git identity & SSH commit signing via Bitwarden Touch ID SSH Agent.
  # Private key lives encrypted inside Bitwarden; only the public key is stored here.
  my.userGit.iitzrohan = {
    userName = "Rohan Thakur";
    userEmail = "t.rohan1903@gmail.com";
    signingFormat = "ssh";
    signCommits = true;
    sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILnCgxPfIWu81YddgImAbyMRrpgUg/nic5jDJULaY8JA t.rohan1903@gmail.com";
  };
}
