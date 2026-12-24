# Imports all modular NixOS options, core modules, desktops, and profiles.
# Hosts enable features declaratively through `my.*` options.
{ ... }:
{
  imports = [
    ./options.nix
    ./core/common.nix
    ./core/aurora.nix
    ./core/aurora-ambient.nix
    ./core/flatpak.nix
    ./desktop/niri-noctalia.nix
    ./profiles/antigravity.nix
    ./profiles/gaming.nix
    ./profiles/containers.nix
  ];
}
