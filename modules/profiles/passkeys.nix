# Cross-platform Passkeys & FIDO2/WebAuthn support (macOS / Linux / Android / iOS).
# Provisions FIDO2 hardware key udev rules, Bitwarden Desktop (Polkit / Touch ID unlock
# + built-in SSH agent), pure-Rust `rbw` CLI, and declarative Bitwarden extensions in
# both Firefox and Google Chrome so passkeys work out of the box on first boot.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.passkeys;

  basePkgs =
    if config.my.isAurora then
      import pkgs.path {
        system = pkgs.stdenv.hostPlatform.system;
        config.allowUnfree = true;
      }
    else
      pkgs;
in
{
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      # --- Core FIDO2 / WebAuthn Hardware Key Support (YubiKey, Nitrokey, SoloKey) ---
      {
        services.udev.packages = [ pkgs.yubikey-personalization ];
        environment.systemPackages = [ pkgs.libfido2 ];
      }

      # --- Bitwarden Cross-Platform Passkey Vault + CLI + Browser Extensions ---
      (lib.mkIf cfg.bitwarden.enable {
        environment.systemPackages = [
          basePkgs.bitwarden-desktop
          basePkgs.rbw
        ];

        # Auto-install Bitwarden extension in Firefox and disable built-in password prompts
        # so Bitwarden handles passwords & passkeys cleanly without double popups.
        programs.firefox.policies = lib.mkIf config.programs.firefox.enable {
          PasswordManagerEnabled = lib.mkDefault false;
          OfferToSaveLogins = lib.mkDefault false;
          ExtensionSettings."{446900e4-71c2-419f-a6a7-df9c091e268b}" = {
            installation_mode = "force_installed";
            install_url = "https://addons.mozilla.org/firefox/downloads/latest/bitwarden-password-manager/latest.xpi";
          };
        };

        # Auto-install Bitwarden extension in Google Chrome / Chromium (also enables
        # Bluetooth caBLE hybrid QR passkeys alongside synced Bitwarden passkeys).
        programs.chromium = lib.mkIf (config.my.browsers.chrome.enable || config.programs.chromium.enable) {
          extensions = [
            "nngceckbapebfimnlniiiahkandclblb" # Bitwarden Password Manager
          ];
          extraOpts = {
            PasswordManagerEnabled = lib.mkDefault false;
          };
        };

        # Ensure native Wayland HiDPI rendering for Bitwarden Desktop (Electron).
        environment.sessionVariables.NIXOS_OZONE_WL = lib.mkDefault "1";
      })
    ]
  );
}
