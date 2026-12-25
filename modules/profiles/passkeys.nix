# Cross-platform Passkeys & FIDO2/WebAuthn support (macOS / Linux / Android / iOS).
# Provisions FIDO2 hardware key udev rules, Bitwarden Desktop (Polkit / Touch ID unlock,
# managed systemd background autostart, safe first-run dark/SSH-agent defaults, and
# SSH_AUTH_SOCK integration), pure-Rust `rbw` CLI, and declarative Bitwarden extensions
# in both Firefox and Google Chrome so passkeys work out of the box on first boot.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.passkeys;
  bw = cfg.bitwarden;

  # Pass --gtk-version=4 to Bitwarden's Electron 45 runtime so native Wayland
  # file pickers (Choose File / Import / Export / Attachments) route cleanly
  # through xdg-desktop-portal-gtk on Niri (matching Google Chrome).
  bitwardenPkg = pkgs.symlinkJoin {
    name = "bitwarden-desktop-${pkgs.bitwarden-desktop.version}";
    paths = [ pkgs.bitwarden-desktop ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      rm -f "$out/bin/bitwarden"
      makeWrapper "${pkgs.bitwarden-desktop}/bin/bitwarden" "$out/bin/bitwarden" \
        --add-flags "--gtk-version=4"
    '';
  };

  # Safely seed non-secret Bitwarden global defaults (Dark Theme + SSH Agent) on first run
  # without ever overwriting existing user preferences or encrypted vault state.
  bitwardenSeedScript = pkgs.writeShellApplication {
    name = "bitwarden-seed-defaults";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      pkgs.procps
    ];
    text = ''
      cfg_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/Bitwarden"
      data_file="$cfg_dir/data.json"

      # Never modify data.json while Bitwarden Desktop is actively running.
      if pgrep -x bitwarden >/dev/null 2>&1; then
        exit 0
      fi

      mkdir -p "$cfg_dir"
      chmod 700 "$cfg_dir"

      if [ ! -f "$data_file" ]; then
        printf '{}\n' > "$data_file"
        chmod 600 "$data_file"
      fi

      tmp="$(mktemp "$cfg_dir/.data.json.XXXXXX")"
      trap 'rm -f "$tmp"' EXIT

      if jq \
        --argjson ssh ${if bw.sshAgent then "true" else "false"} \
        '.global_theming_selection //= "dark"
         | .global_desktopSettings_sshAgentEnabled //= $ssh' \
        "$data_file" > "$tmp" 2>/dev/null; then
        chmod 600 "$tmp"
        mv "$tmp" "$data_file"
      fi
    '';
  };

  bitwardenEnvConf = pkgs.writeText "60-bitwarden-ssh.conf" ''
    SSH_AUTH_SOCK=''${HOME}/.bitwarden-ssh-agent.sock
  '';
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
      (lib.mkIf bw.enable {
        environment.systemPackages = [
          bitwardenPkg
          pkgs.rbw
        ];

        # Disable GNOME's gcr-ssh-agent socket so it does not clobber SSH_AUTH_SOCK
        # after ~/.config/environment.d/60-bitwarden-ssh.conf sets Bitwarden's agent.
        services.gnome.gcr-ssh-agent.enable = lib.mkIf bw.sshAgent (lib.mkOverride 900 false);

        # Seed safe global preferences before Bitwarden starts on login.
        systemd.user.services.bitwarden-seed = {
          description = "Seed safe Bitwarden Desktop global defaults (dark theme, SSH agent)";
          partOf = [ "graphical-session.target" ];
          before = [ "bitwarden.service" ];
          wantedBy = [ "graphical-session.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${bitwardenSeedScript}/bin/bitwarden-seed-defaults";
          };
        };

        # Declarative background autostart using the live Nix store path (never goes stale
        # after garbage collection, unlike Bitwarden's self-written ~/.config/autostart file).
        systemd.user.services.bitwarden = lib.mkIf bw.autostart {
          description = "Bitwarden Desktop Vault & SSH Agent";
          partOf = [ "graphical-session.target" ];
          after = [
            "graphical-session.target"
            "bitwarden-seed.service"
          ];
          wants = [ "bitwarden-seed.service" ];
          wantedBy = [ "graphical-session.target" ];
          serviceConfig = {
            ExecStart = "${bitwardenPkg}/bin/bitwarden --autostart";
            Restart = "on-failure";
            RestartSec = 5;
          };
        };

        # Wire SSH_AUTH_SOCK & OpenSSH IdentityAgent to Bitwarden's Touch ID SSH agent.
        programs.ssh.extraConfig = lib.mkIf bw.sshAgent ''
          Host *
            IdentityAgent ~/.bitwarden-ssh-agent.sock
        '';

        programs.bash.interactiveShellInit = lib.mkIf bw.sshAgent ''
          if [ -S "$HOME/.bitwarden-ssh-agent.sock" ]; then
            export SSH_AUTH_SOCK="$HOME/.bitwarden-ssh-agent.sock"
          fi
        '';

        systemd.user.tmpfiles.users = lib.genAttrs config.my.users (_: {
          rules =
            # Remove Bitwarden's self-generated autostart entry (which pins an old /nix/store path)
            lib.optional bw.autostart "r %h/.config/autostart/bitwarden.desktop - - - -"
            ++ lib.optionals bw.sshAgent [
              "d %h/.config/environment.d 0755 - - -"
              "L+ %h/.config/environment.d/60-bitwarden-ssh.conf - - - - ${bitwardenEnvConf}"
            ];
        });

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
