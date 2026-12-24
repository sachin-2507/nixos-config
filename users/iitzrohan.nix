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
}
