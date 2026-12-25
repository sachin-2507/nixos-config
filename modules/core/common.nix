# Shared core settings for every host (Apple Silicon and standard Linux).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.my) hostName flakeDir isAurora;
  hw = config.my.hardware;
  hasFlatpak = config.my.flatpak.enable;
  hasNoctalia = config.my.desktop.niriNoctalia.enable;

  # Strip enlightenment.efl from fastfetch-unwrapped on Aurora so Aurora's
  # Mesa/libinput overlay never triggers a local EFL compilation.
  fastfetchPkg =
    if isAurora then
      pkgs.fastfetch.override {
        fastfetch-unwrapped = pkgs.fastfetch-unwrapped.overrideAttrs (old: {
          buildInputs = lib.filter (p: (p.pname or "") != "efl") (old.buildInputs or [ ]);
        });
      }
    else
      pkgs.fastfetch;

  # Interactive first-time setup wizard for fresh Macs and Linux machines.
  # Checks live state first and only prompts for one-time items not yet configured.
  onboardScript = pkgs.writeShellApplication {
    name = "nixos-onboard";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      echo "=== First-Time Machine Onboarding (${hostName}) ==="
      echo ""

      step_done() { printf "  [OK]   %s\n" "$1"; }
      step_todo() { printf "  [TODO] %s\n" "$1"; }
      # Drain any buffered keypresses left in TTY stdin by prior interactive tools
      # (e.g. pressing Enter during `gh auth login`) so the next prompt never auto-skips.
      drain_stdin() {
        while read -r -t 0; do
          read -r -n 10000 -t 0.01 _ || break
        done
      }

      # 1. Touch ID / Fingerprint enrollment (when fprintd hardware is present)
      if command -v fprintd-list >/dev/null 2>&1 && fprintd-list "$USER" >/dev/null 2>&1; then
        if fprintd-list "$USER" 2>/dev/null | grep -qE '^\s+- '; then
          step_done "Touch ID / Fingerprint already enrolled"
        else
          step_todo "Touch ID / Fingerprint not enrolled yet"
          drain_stdin
          read -r -p "    Enroll your finger now? [Y/n] " ans
          if [ "''${ans:-Y}" != "n" ] && [ "''${ans:-Y}" != "N" ]; then
            fprintd-enroll || true
            echo ""
          fi
        fi
      fi

      # 2. Tailscale mesh login
      if command -v tailscale >/dev/null 2>&1; then
        ts_ip="$(tailscale ip -4 2>/dev/null | head -n1 || true)"
        if [ -n "$ts_ip" ]; then
          step_done "Tailscale connected ($ts_ip)"
        else
          step_todo "Tailscale not signed in"
          drain_stdin
          read -r -p "    Sign in to Tailscale now? [Y/n] " ans
          if [ "''${ans:-Y}" != "n" ] && [ "''${ans:-Y}" != "N" ]; then
            tailscale up || true
            echo ""
          fi
        fi
      fi

      # 3. GitHub CLI authentication
      if command -v gh >/dev/null 2>&1; then
        if gh auth status >/dev/null 2>&1; then
          step_done "GitHub CLI (gh) authenticated"
        else
          step_todo "GitHub CLI (gh) not signed in"
          drain_stdin
          read -r -p "    Run 'gh auth login' now? [Y/n] " ans
          if [ "''${ans:-Y}" != "n" ] && [ "''${ans:-Y}" != "N" ]; then
            gh auth login || true
            echo ""
          fi
        fi
      fi

      # 4. Atuin cross-device encrypted shell history sync
      if command -v atuin >/dev/null 2>&1; then
        if atuin status 2>/dev/null | grep -qi "Username:"; then
          step_done "Atuin shell history sync connected"
        else
          step_todo "Atuin cross-device shell history not signed in"
          drain_stdin
          read -r -p "    Log in to existing Atuin account (l), register new (r), or skip (s)? [l/r/S] " ans
          case "''${ans:-s}" in
            l|L) atuin login || true; echo "" ;;
            r|R) atuin register || true; echo "" ;;
          esac
        fi
      fi

      echo ""
      echo "=== Remaining One-Time GUI Sign-Ins (Press Mod+Shift+K for Connect Hub) ==="
      echo "  • Bitwarden: Sign in -> Security -> 'Unlock with system authentication' (Touch ID)"
      echo "  • Firefox / Google Chrome: Sign in to Sync (Bitwarden extension is already installed)"
      echo "  • Valent: Pair your Android / iOS phone (KDE Connect app on same Wi-Fi)"
    '';
  };

  # Clean one-screen health dashboard (`ujust status`).
  statusScript = pkgs.writeShellApplication {
    name = "nixos-status";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.systemd
    ];
    text = ''
      echo "=== ${hostName} Status ==="
      printf "  Generation : %s\n" "$(readlink /nix/var/nix/profiles/system | sed 's/system-//;s/-link//')"
      if [ -r /sys/power/mem_sleep ]; then
        printf "  Sleep Mode : %s\n" "$(cat /sys/power/mem_sleep)"
      fi
      if command -v powerprofilesctl >/dev/null 2>&1; then
        printf "  Power Prof : %s\n" "$(powerprofilesctl get 2>/dev/null || echo unknown)"
      fi
      if [ -r "$HOME/.local/state/aurora-controls/lid_mode" ]; then
        printf "  Lid Mode   : %s\n" "$(cat "$HOME/.local/state/aurora-controls/lid_mode")"
      elif [ -d /sys/class/power_supply/macsmc-battery ]; then
        printf "  Lid Mode   : caffeine (default)\n"
      fi
      printf "  SSH Agent  : %s\n" "''${SSH_AUTH_SOCK:-unset}"
      if command -v tailscale >/dev/null 2>&1; then
        ts_ip="$(tailscale ip -4 2>/dev/null | head -n1 || true)"
        printf "  Tailscale  : %s\n" "''${ts_ip:-disconnected}"
      fi
      echo ""
      echo "=== Services ==="
      for u in noctalia aurora-display-light aurora-ambient noctalia-caffeine-lid bitwarden; do
        if systemctl --user list-unit-files "$u.service" 2>/dev/null | grep -q "$u.service"; then
          printf "  user/%-24s %s\n" "$u" "$(systemctl --user is-active "$u.service" 2>/dev/null || true)"
        fi
      done
      if command -v valent >/dev/null 2>&1; then
        printf "  user/%-24s %s\n" "valent (xdg-autostart)" "$(systemctl --user is-active app-ca.andyholmes.Valent-autostart@autostart.service 2>/dev/null || true)"
      fi
      for s in aurora-fido tailscaled avahi-daemon usbmuxd power-profiles-daemon automatic-timezoned; do
        if systemctl list-unit-files "$s.service" 2>/dev/null | grep -q "$s.service"; then
          printf "  sys/%-25s %s\n" "$s" "$(systemctl is-active "$s.service" 2>/dev/null || true)"
        fi
      done
    '';
  };

  # Generate a host-aware system justfile deployed to ~/.config/just/justfile
  # and invoked from ANY directory via `ujust <recipe>` (or `just -g <recipe>`).
  justfile = pkgs.writeText "justfile" (
    ''
      # Bazzite-style ujust recipes for ${hostName} (${flakeDir})
      # Run from ANY directory with `ujust <recipe>` (or `just -g <recipe>`).

      [private]
      default:
          @just --justfile {{justfile()}} --list

      # Test local config changes without touching the bootloader
      test:
          sudo nixos-rebuild test --flake ${flakeDir}#${hostName}

      # Build and activate local config changes permanently
      switch:
          sudo nixos-rebuild switch --flake ${flakeDir}#${hostName}
          systemd-tmpfiles --user --create
    ''
    + lib.optionalString hasNoctalia (
      "    @if systemctl --user is-active --quiet noctalia; then noctalia msg config-reload >/dev/null 2>&1 || true; fi\n"
      + "    @if command -v display-refresh >/dev/null 2>&1; then display-refresh restore >/dev/null 2>&1 || true; fi\n"
    )
    + ''

      # Roll back to the previous NixOS generation
      rollback:
          sudo nixos-rebuild switch --rollback

      # First-time interactive machine setup (Touch ID, Tailscale, gh, Atuin)
      onboard:
          @${onboardScript}/bin/nixos-onboard

      # Show one-screen system, service, Tailscale, power & SSH agent status
      status:
          @${statusScript}/bin/nixos-status

      # Safely clean old Nix generations (keeping last 5 / 7 days)${lib.optionalString hasFlatpak " and unused Flatpaks"}
      clean:
          nh clean all --keep 5 --keep-since 7d
    ''
    + lib.optionalString hasFlatpak "    flatpak uninstall --unused -y\n"
    + ''

      # Inspect uncommitted changes in the NixOS config repo
      diff:
          git -C ${flakeDir} status -s
          git -C ${flakeDir} diff
    ''
    + lib.optionalString hasNoctalia ''

      # Force-sync current Noctalia theme and wallpaper to the login greeter
      sync-greeter:
          noctalia msg templates-apply
          noctalia msg greeter-sync

      # List connected monitors, modes, scales, and VRR status
      displays:
          niri msg outputs
    ''
    + (
      if isAurora then
        ''

          # Update Aurora NixOS (verified channel-testing + Stage 2)${lib.optionalString hasFlatpak " and Flatpak apps"}
          update:
              sudo aurora-update
        ''
        + lib.optionalString hasFlatpak "    flatpak update -y\n"
        + ''

          # Set macOS as the one-time boot target for the next reboot
          boot-macos:
              sudo aurora-bless --set-boot-macos --next --yes
              sudo aurora-bless --get-boot --next

          # Quick Apple Silicon hardware & power check
          check-hw:
              @echo "=== Power Profile ==="
              powerprofilesctl
              @echo "=== Sleep Mode ==="
              cat /sys/power/mem_sleep
        ''
        + lib.optionalString hw.laptop (
          "    @echo \"=== Battery Charge Thresholds ===\"\n"
          + "    @for f in status capacity charge_control_start_threshold charge_control_end_threshold charge_behaviour; do \\\n"
          + "        printf \"  %s: %s\\n\" \"$f\" \"$(cat /sys/class/power_supply/macsmc-battery/$f)\"; \\\n"
          + "    done\n"
        )
        + "    @echo \"=== AVD VA-API Hardware Video Decode ===\"\n"
        + "    env -u LIBVA_DRIVER_NAME vainfo --display drm | head -n 30\n"
      else
        ''

          # Update flake inputs and rebuild NixOS${lib.optionalString hasFlatpak " + Flatpak apps"}
          update:
              nix flake update --flake ${flakeDir}
              sudo nixos-rebuild switch --flake ${flakeDir}#${hostName}
        ''
        + lib.optionalString hasFlatpak "    flatpak update -y\n"
    )
  );

  # Bazzite-style global `ujust` command (works from any directory, keeps ~/ spotless).
  ujustPkg = pkgs.writeShellApplication {
    name = "ujust";
    runtimeInputs = [ pkgs.just ];
    text = ''
      exec just --justfile "${justfile}" --working-directory "$PWD" "$@"
    '';
  };
in
{
  networking.hostName = hostName;
  nixpkgs.config.allowUnfree = lib.mkDefault true;

  # Automatic timezone detection via geoclue2 (BeaconDB) + systemd-timedated.
  services.automatic-timezoned.enable = config.my.timezone.auto;

  # Declarative systemd-logind power-button and (on laptops) lid-switch handling.
  # Uses priority 900 so it overrides distro `mkDefault` (e.g. Aurora sep.nix) while still
  # letting individual host files override `services.logind.settings.Login.*` directly.
  # LidSwitchIgnoreInhibited=no lets runtime inhibitors (Caffeine / Stay Awake mode) work cleanly.
  services.logind.settings.Login = {
    HandlePowerKey = lib.mkOverride 900 hw.powerKey;
    HandlePowerKeyLongPress = lib.mkOverride 900 "poweroff";
  }
  // lib.optionalAttrs hw.laptop {
    HandleLidSwitch = lib.mkOverride 900 hw.lidSwitch;
    HandleLidSwitchExternalPower = lib.mkOverride 900 hw.lidSwitchExternalPower;
    HandleLidSwitchDocked = lib.mkOverride 900 hw.lidSwitchDocked;
    LidSwitchIgnoreInhibited = lib.mkOverride 900 "no";
  };

  # Keep the system lean: drop offline NixOS HTML manual and duplicate `nano` (we use `helix`).
  documentation.nixos.enable = lib.mkDefault false;
  programs.nano.enable = lib.mkDefault false;

  # Cap persistent journal disk usage and reduce NVMe flush frequency (especially on Btrfs).
  services.journald.settings.Journal = {
    SystemMaxUse = lib.mkDefault "200M";
    MaxRetentionSec = lib.mkDefault "2week";
    SyncIntervalSec = lib.mkDefault "15m";
  };

  # Ensure nix flakes & commands are enabled on non-Aurora hosts too.
  nix.settings.experimental-features = lib.mkDefault [
    "nix-command"
    "flakes"
  ];

  # Prevent Git `dubious ownership` warnings when sudo nixos-rebuild / aurora-update
  # evaluates a user-owned local Git flake repository.
  programs.git = {
    enable = true;
    config.safe.directory = flakeDir;
  };

  # Nix Helper (nh) pointing at this host's flake repo.
  programs.nh = {
    enable = true;
    flake = flakeDir;
  };

  # Crisp system typography across Noctalia, browsers, GTK, and Flutter/Skia apps.
  fonts = {
    fontDir.enable = true;
    packages = with pkgs; [
      adwaita-fonts
      noto-fonts
      noto-fonts-color-emoji
    ];
    fontconfig.defaultFonts = {
      sansSerif = [
        "Adwaita Sans"
        "Noto Sans"
      ];
      serif = [
        "Noto Serif"
        "DejaVu Serif"
      ];
      monospace = [
        "Adwaita Mono"
        "Noto Sans Mono"
      ];
      emoji = [ "Noto Color Emoji" ];
    };
  };

  # Expose NixOS system fonts at /usr/share/fonts so native Flutter/Skia apps
  # (e.g. LocalSend) whose SkFontMgr hardcodes /usr/share/fonts/ render text cleanly.
  systemd.tmpfiles.rules = [
    "L+ /usr/share/fonts - - - - /run/current-system/sw/share/X11/fonts"
  ];

  # Core CLI tools (zero GTK, zero Qt).
  environment.systemPackages = with pkgs; [
    just
    ujustPkg
    gh
    btop
    fastfetchPkg
    wl-clipboard
    helix
  ];

  programs.bash.interactiveShellInit = ''
    alias neofetch='fastfetch'
  '';

  # Deploy generated justfile cleanly inside ~/.config/just/justfile (native `just -g` path),
  # remove any legacy ~/justfile symlink, and deploy the Obsidian/Sapphire fastfetch config.
  systemd.user.tmpfiles.users = lib.genAttrs config.my.users (_: {
    rules = [
      "r %h/justfile - - - -"
      "d %h/.config/just 0755 - - -"
      "L+ %h/.config/just/justfile - - - - ${justfile}"
      "d %h/.config/fastfetch 0755 - - -"
      "L+ %h/.config/fastfetch/config.jsonc - - - - ${../../dotfiles/fastfetch/config.jsonc}"
    ];
  });
}
