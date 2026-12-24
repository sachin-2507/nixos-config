# Aurora Silicon NixOS integration & minimal-profile desktop defaults.
{ config, lib, ... }:
let
  useMinimal = config.my.desktop.niriNoctalia.enable;
  # Beats Aurora's `lib.mkDefault` (1000) while still letting individual host files
  # override cleanly with normal priority (100).
  mkAuroraDefault = lib.mkOverride 900;
in
{
  config = lib.mkIf config.my.isAurora {
    # First-boot PAM disk-rekey hooks are done after initial installation.
    aurora.firstboot.passwordHooks = mkAuroraDefault false;

    # Teach `sudo aurora-update` to update this host's flake repo directly.
    aurora.update.flake = mkAuroraDefault "${config.my.flakeDir}#${config.my.hostName}";

    # Disable HDMI-CEC TV daemon by default (removes the last Qt6/v4l-utils closure).
    # Override with `aurora.cec.enable = true;` in a host file if you use TV HDMI-CEC.
    aurora.cec.enable = mkAuroraDefault false;

    # When running Niri + Noctalia, switch Aurora to `minimal` so zero GNOME/KDE
    # packages are pulled in, while preserving Aurora's Apple Silicon stack.
    aurora.desktop = lib.mkIf useMinimal (lib.mkForce "minimal");

    # Explicitly keep Aurora's non-DE desktop conveniences under `minimal`.
    programs.firefox.enable = lib.mkIf useMinimal (mkAuroraDefault true);
    services.power-profiles-daemon.enable = lib.mkIf useMinimal (mkAuroraDefault true);
    services.printing.enable = lib.mkIf useMinimal (mkAuroraDefault true);
    services.udisks2.enable = lib.mkIf useMinimal (mkAuroraDefault true);
    services.fwupd.enable = lib.mkIf useMinimal (mkAuroraDefault true);
    boot.plymouth.enable = lib.mkIf useMinimal (mkAuroraDefault true);
    aurora.cameraDenoise.framing.enable = lib.mkIf useMinimal (mkAuroraDefault true);

    zramSwap = lib.mkIf (useMinimal && config.swapDevices == [ ]) {
      enable = mkAuroraDefault true;
      memoryPercent = mkAuroraDefault 100;
      memoryMax = mkAuroraDefault (8 * 1024 * 1024 * 1024);
    };

    systemd.user.slices.app.sliceConfig = lib.mkIf useMinimal {
      ManagedOOMMemoryPressure = mkAuroraDefault "kill";
      ManagedOOMSwap = mkAuroraDefault "kill";
    };
  };
}
