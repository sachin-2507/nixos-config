# Aurora Silicon NixOS integration (Apple Silicon Macs only).
{
  config,
  lib,
  pkgs,
  ...
}:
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

    # Keep Apple Center Stage / camera framing under Aurora `minimal`.
    aurora.cameraDenoise.framing.enable = lib.mkIf useMinimal (mkAuroraDefault true);

    # Expose Apple Secure Enclave + Touch ID as a hardware FIDO2/U2F passkey & SSH key
    # whenever the passkeys profile is enabled on Apple Silicon.
    aurora.fido.enable = lib.mkIf config.my.passkeys.enable (mkAuroraDefault true);

    # Provide a boot-stable path for Apple Silicon's SoC die temperature sensor so
    # desktop monitors (e.g. Noctalia sysmon) never break if thermal_zoneN renumbers.
    services.udev.extraRules = ''
      ACTION=="add|change", SUBSYSTEM=="thermal", ATTR{type}=="macsmc_soc_die", RUN+="${pkgs.coreutils}/bin/ln -sfn /sys%p/temp /run/aurora-soc-temp"
    '';

    system.activationScripts.auroraSocTemp = ''
      for z in /sys/class/thermal/thermal_zone*; do
        if [ -r "$z/type" ] && [ "$(cat "$z/type")" = "macsmc_soc_die" ] && [ -r "$z/temp" ]; then
          ${pkgs.coreutils}/bin/ln -sfn "$(${pkgs.coreutils}/bin/readlink -f "$z/temp")" /run/aurora-soc-temp
          break
        fi
      done
    '';
  };
}
