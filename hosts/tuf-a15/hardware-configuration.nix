# PLACEHOLDER — WILL BE REPLACED DURING NIXOS INSTALLATION!
#
# During NixOS live-ISO install (after mounting the new NixOS root on /mnt
# and the existing 2 GB EFI partition nvme0n1p1 on /mnt/boot WITHOUT formatting p1):
#
#   nixos-generate-config --root /mnt --show-hardware-config \
#     > /mnt/home/sachin/nixos-config/hosts/tuf-a15/hardware-configuration.nix
#
# Do not keep this placeholder on a real installed system.
{ lib, modulesPath, ... }:
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "btrfs";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/EFI";
    fsType = "vfat";
  };

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
