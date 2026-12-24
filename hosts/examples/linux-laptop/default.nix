# Example host: Standard Linux Laptop (x86_64-linux or aarch64-linux).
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
      laptop = true;
      powerKey = "lock";
      lidSwitch = "suspend";
      lidSwitchExternalPower = "suspend";
      lidSwitchDocked = "ignore";
    };

    desktop.niriNoctalia = {
      enable = true;
      notchBar = false;
      barMode = "smart";
      dockMode = "smart";
      # hostNiriConfig = ./niri.kdl;
    };

    browsers.chrome.enable = false;
    passkeys.enable = true;
    continuity.enable = true;
    shell.modern.enable = true;

    flatpak = {
      enable = true;
      apps = [
        "com.github.tchx84.Flatseal"
      ];
    };

    antigravity.enable = false;
    gaming.enable = false;
    containers.enable = true;
    ambientDisplay.enable = false;
  };
}
