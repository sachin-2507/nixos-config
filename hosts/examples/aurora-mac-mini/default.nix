# Example host: Apple Silicon Mac Desktop (Mac Mini / Mac Studio, aarch64-linux).
# Copy this folder to `hosts/<your-host>/`, copy `/etc/nixos/machine.nix` beside it,
# and register it in `flake.nix` with `mkAuroraHost`.
{ ... }:
{
  my = {
    hardware = {
      laptop = false;
      powerKey = "poweroff";
    };

    desktop.niriNoctalia = {
      enable = true;
      notchBar = false; # Standard 34px bar with centered clock & top OSDs
      barMode = "smart";
      dockMode = "smart";
      # hostNiriConfig = ./niri.kdl; # Optional monitor mode/scale overrides
    };

    browsers.chrome.enable = true;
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
    gaming.enable = true;
    containers.enable = true;
    ambientDisplay.enable = false; # Desktop Macs have no built-in ALS/backlight panel
  };
}
