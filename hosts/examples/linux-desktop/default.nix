# Example host: Standard Linux Desktop PC (x86_64-linux).
# Copy this folder to `hosts/<your-host>/`, copy `/etc/nixos/hardware-configuration.nix`
# beside it, and register it in `flake.nix` with `mkLinuxHost`.
{ ... }:
{
  # Standard NixOS boot & stateVersion (customize to match your installation)
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  system.stateVersion = "25.11";

  my = {
    hardware = {
      laptop = false;
      powerKey = "poweroff";
    };

    desktop.niriNoctalia = {
      enable = true;
      notchBar = false;
      barMode = "always"; # Desktop monitors have plenty of space; override as desired
      dockMode = "smart";
      hostNiriConfig = ./niri.kdl;
    };

    browsers.chrome.enable = true;
    passkeys.enable = true;
    continuity.enable = true;
    shell.modern.enable = true;
    dev.enable = true;

    flatpak = {
      enable = true;
      apps = [
        "com.github.tchx84.Flatseal"
      ];
    };

    antigravity.enable = true;
    gaming.enable = true; # Enables Steam + 32-bit Vulkan + Gamescope WSI + GameMode + MangoHud
    containers.enable = true;
    ambientDisplay.enable = false;
  };
}
