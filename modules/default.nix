# Imports all cross-platform NixOS options, core modules, desktops, and profiles.
# Hosts enable features declaratively through `my.*` options.
# (Aurora-specific options live in `./core/aurora.nix`, imported only by `mkAuroraHost`.)
{ ... }:
{
  imports = [
    ./options.nix
    ./core/common.nix
    ./core/workstation.nix
    ./core/aurora-ambient.nix
    ./core/flatpak.nix
    ./desktop/niri-noctalia.nix
    ./profiles/chrome.nix
    ./profiles/passkeys.nix
    ./profiles/continuity.nix
    ./profiles/shell.nix
    ./profiles/dev.nix
    ./profiles/antigravity.nix
    ./profiles/gaming.nix
    ./profiles/containers.nix
  ];
}
