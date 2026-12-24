# Pure-Wayland Zero-Qt Desktop: Niri + Noctalia v5 + Noctalia Greeter + COSMIC Apps.
# Deploys shared + per-host dotfiles declaratively to every user in `my.users`.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.desktop.niriNoctalia;

  # On Aurora hosts, evaluate standalone COSMIC Rust/Iced apps from the exact same
  # pinned nixpkgs without Aurora's hardware overlay so they fetch 100% pre-built
  # from cache.nixos.org (matching glibc 2.44 and loading /run/opengl-driver at runtime).
  cosmicPkgs =
    if config.my.isAurora then
      import pkgs.path {
        system = pkgs.stdenv.hostPlatform.system;
      }
    else
      pkgs;

  noctaliaConfig =
    if cfg.notchBar then
      ../../dotfiles/noctalia/config-notch.toml
    else
      ../../dotfiles/noctalia/config-standard.toml;

  mpvConfig = pkgs.writeText "mpv.conf" (
    if config.my.isAurora then
      ''
        # Apple Silicon AVD hardware video decode via libva-v4l2-request-avd
        hwdec=vaapi
        vo=gpu-next
        gpu-context=wayland
      ''
    else
      ''
        hwdec=auto-safe
        vo=gpu-next
        gpu-context=wayland
      ''
  );
in
{
  config = lib.mkIf cfg.enable {
    # --- Compositor: Niri (pure Rust / Wayland scrollable tiling) ---
    programs.niri = {
      enable = true;
      useNautilus = false;
    };

    # --- Desktop Shell: Noctalia v5 (pure C++ / Cairo / Wayland, zero GTK, zero Qt) ---
    programs.noctalia = {
      enable = true;
      systemd.enable = true;
      recommendedServices.enable = true;
    };

    # --- Login Greeter: Noctalia Greeter on greetd (zero GTK, zero Qt) ---
    services.displayManager.noctalia-greeter = {
      enable = true;
      passwordlessSyncUsers = config.my.users;
    };

    # Unlock GNOME Keyring on password login at noctalia-greeter.
    # greetd substacks `login`, so Aurora's pam_aurora_touchid re-arm runs automatically.
    security.pam.services.greetd.enableGnomeKeyring = true;

    # Ensure basic desktop utilities & services exist on non-Aurora hosts too.
    services.udisks2.enable = lib.mkDefault true;

    environment.systemPackages =
      (with pkgs; [
        # On-demand XWayland bridge for Niri (needed for Steam & Proton/X11 games)
        xwayland-satellite
        # Pure native Wayland media viewers (zero GTK, zero Qt)
        imv
        mpv
        # Fallback SVG icon theme for COSMIC apps, Noctalia, and Flatpaks
        adwaita-icon-theme
      ])
      ++ (with cosmicPkgs; [
        # Pure Rust/Iced COSMIC apps (100% cached, zero Qt)
        cosmic-term
        cosmic-files
        cosmic-edit
        cosmic-store
      ]);

    # Declaratively link dotfiles for every configured human user via systemd user tmpfiles.
    systemd.user.tmpfiles.users = lib.genAttrs config.my.users (_: {
      rules = [
        "d %h/.config/niri 0755 - - -"
        "L+ %h/.config/niri/config.kdl - - - - ${../../dotfiles/niri/config.kdl}"
        "d %h/.config/noctalia 0755 - - -"
        "L+ %h/.config/noctalia/config.toml - - - - ${noctaliaConfig}"
        "d %h/.config/cosmic/com.system76.CosmicTheme.Mode/v1 0755 - - -"
        "L+ %h/.config/cosmic/com.system76.CosmicTheme.Mode/v1/is_dark - - - - ${../../dotfiles/cosmic/is_dark}"
        "d %h/.config/mpv 0755 - - -"
        "L+ %h/.config/mpv/mpv.conf - - - - ${mpvConfig}"
      ]
      ++ lib.optional (cfg.hostNiriConfig != null)
        "L+ %h/.config/niri/host.kdl - - - - ${cfg.hostNiriConfig}";
    });
  };
}
