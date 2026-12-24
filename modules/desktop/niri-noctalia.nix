# Pure-Wayland Zero-Qt Desktop: Niri + Noctalia v5 + Noctalia Greeter + COSMIC Apps.
# Deploys shared + per-host dotfiles, Obsidian palette, live COSMIC templates,
# Helix/btop seeds, and XDG MIME defaults declaratively to every user in `my.users`.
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

  # On Aurora Apple Silicon hosts, backport upstream niri-wm/niri#4629 (DRM CTM
  # gamma fallback for appledrm, which exposes CTM and no GAMMA_LUT) when nixpkgs
  # ships Niri 26.04. Automatically hands off to stock cached Niri once updated.
  niriPkg =
    if config.my.isAurora && lib.versionOlder pkgs.niri.version "26.05" then
      pkgs.niri.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./niri-v26.04-apple-ctm.patch ];
      })
    else
      pkgs.niri;

  noctaliaConfig =
    if cfg.notchBar then
      ../../dotfiles/noctalia/config-notch.toml
    else
      ../../dotfiles/noctalia/config-standard.toml;

  # Toggle top bar cleanly between Smart Auto-Hide and Pinned Mode.
  # On notched MacBooks, eDP-1 already reserves a 37px top strut in Niri so the bar
  # pins in-place with reserve_space=false (no double gap, zero window reflow).
  noctaliaToggleBarMode = pkgs.writeShellApplication {
    name = "noctalia-toggle-bar-mode";
    runtimeInputs = [ pkgs.noctalia ];
    text = ''
      current=$(noctalia msg config-get bar.default.smart_auto_hide 2>/dev/null | tr -d '[:space:]')
      if [ "$current" = "true" ]; then
        noctalia msg config-set bar.default.smart_auto_hide false >/dev/null
        noctalia msg config-set bar.default.auto_hide false >/dev/null
        noctalia msg config-set bar.default.reserve_space ${if cfg.notchBar then "false" else "true"} >/dev/null
        noctalia msg config-set bar.default.background_opacity 1.0 >/dev/null
        noctalia msg osd-show pin "Bar Pinned" >/dev/null
      else
        noctalia msg config-set bar.default.reserve_space false >/dev/null
        noctalia msg config-set bar.default.auto_hide false >/dev/null
        noctalia msg config-set bar.default.smart_auto_hide true >/dev/null
        noctalia msg config-set bar.default.background_opacity 0.94 >/dev/null
        noctalia msg osd-show pinned-off "Bar Auto-Hide" >/dev/null
      fi
    '';
  };

  # Extend Noctalia's Caffeine toggle (which inhibits `idle`) to also inhibit
  # `handle-lid-switch:sleep` so locking and closing the lid keeps the machine awake
  # while Caffeine is ON (just like macOS Caffeinate / Amphetamine).
  # Respects ~/.local/state/aurora-controls/caffeine_lid ("1" default / "0" disabled).
  noctaliaCaffeineLid = pkgs.writeShellApplication {
    name = "noctalia-caffeine-lid";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.systemd
    ];
    text = ''
      inhibitor_pid=""
      flag_file="''${XDG_STATE_HOME:-$HOME/.local/state}/aurora-controls/caffeine_lid"

      cleanup() {
        if [ -n "$inhibitor_pid" ] && kill -0 "$inhibitor_pid" 2>/dev/null; then
          kill "$inhibitor_pid" 2>/dev/null || true
          wait "$inhibitor_pid" 2>/dev/null || true
        fi
        inhibitor_pid=""
      }
      trap cleanup EXIT INT TERM

      lid_guard_enabled() {
        if [ -r "$flag_file" ] && [ "$(tr -d '[:space:]' < "$flag_file")" = "0" ]; then
          return 1
        fi
        return 0
      }

      sync_state() {
        if lid_guard_enabled && systemd-inhibit --list --json=short --no-pager 2>/dev/null \
            | grep -q '"who":"noctalia"[^}]*"what":"idle"[^}]*"why":"Caffeine"'; then
          if [ -z "$inhibitor_pid" ] || ! kill -0 "$inhibitor_pid" 2>/dev/null; then
            systemd-inhibit \
              --what=handle-lid-switch:sleep \
              --who="Noctalia Caffeine (Lid)" \
              --why="Keep awake on lid close while Caffeine is active" \
              --mode=block \
              sleep infinity &
            inhibitor_pid=$!
          fi
        else
          cleanup
        fi
      }

      trap sync_state USR1
      sync_state
      # Event-driven watch on systemd-logind BlockInhibited property (0% CPU while idle).
      busctl monitor --system \
        --match "type='signal',sender='org.freedesktop.login1',path='/org/freedesktop/login1',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'" \
        2>/dev/null | while IFS= read -r line; do
          case "$line" in
            *BlockInhibited*) sync_state ;;
          esac
        done
    '';
  };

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
      package = niriPkg;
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

    # Event-driven bridge: makes Noctalia Caffeine also prevent lid-close suspend.
    systemd.user.services.noctalia-caffeine-lid = {
      description = "Inhibit lid-close suspend while Noctalia Caffeine is active";
      partOf = [ "graphical-session.target" ];
      after = [
        "graphical-session.target"
        "noctalia.service"
      ];
      wantedBy = [ "graphical-session.target" ];
      serviceConfig = {
        ExecStart = "${noctaliaCaffeineLid}/bin/noctalia-caffeine-lid";
        Restart = "on-failure";
        RestartSec = 3;
      };
    };

    environment.systemPackages =
      (with pkgs; [
        # On-demand XWayland bridge for Niri (needed for Steam & Proton/X11 games)
        xwayland-satellite
        # Pure native Wayland media viewers (zero GTK, zero Qt)
        imv
        mpv
        # Fallback SVG icon theme + tiny CSS-only GTK3 theme for Noctalia dynamic GTK3/4 sync
        adwaita-icon-theme
        adw-gtk3
        # Notch/bar mode toggle helper (Smart Auto-Hide <-> Pinned)
        noctaliaToggleBarMode
      ])
      ++ (with cosmicPkgs; [
        # Pure Rust/Iced COSMIC apps (100% cached, zero Qt)
        cosmic-term
        cosmic-files
        cosmic-edit
        cosmic-store
      ]);

    # Declaratively provision dotfiles, palettes, templates, and default apps for every user.
    systemd.user.tmpfiles.users = lib.genAttrs config.my.users (_: {
      rules = [
        # --- Niri ---
        "d %h/.config/niri 0755 - - -"
        "L+ %h/.config/niri/config.kdl - - - - ${../../dotfiles/niri/config.kdl}"

        # --- Noctalia v5 config, Obsidian custom palette & live COSMIC user templates ---
        "d %h/.config/noctalia 0755 - - -"
        "L+ %h/.config/noctalia/config.toml - - - - ${noctaliaConfig}"
        "d %h/.config/noctalia/palettes 0755 - - -"
        "L+ %h/.config/noctalia/palettes/Obsidian.json - - - - ${../../dotfiles/noctalia/palettes/Obsidian.json}"
        "d %h/.config/noctalia/wallpapers 0755 - - -"
        "L+ %h/.config/noctalia/wallpapers/obsidian.jpg - - - - ${../../dotfiles/noctalia/wallpapers/obsidian.jpg}"
        "d %h/.config/noctalia/plugins/controls 0755 - - -"
        "L+ %h/.config/noctalia/plugins/catalog.toml - - - - ${../../dotfiles/noctalia/plugins/catalog.toml}"
        "L+ %h/.config/noctalia/plugins/controls/plugin.toml - - - - ${../../dotfiles/noctalia/plugins/controls/plugin.toml}"
        "L+ %h/.config/noctalia/plugins/controls/panel.luau - - - - ${../../dotfiles/noctalia/plugins/controls/panel.luau}"
        "L+ %h/.config/noctalia/plugins/controls/shortcut-truetone.luau - - - - ${../../dotfiles/noctalia/plugins/controls/shortcut-truetone.luau}"
        "L+ %h/.config/noctalia/plugins/controls/shortcut-panel.luau - - - - ${../../dotfiles/noctalia/plugins/controls/shortcut-panel.luau}"
        "d %h/.config/noctalia/templates/cosmic 0755 - - -"
        "L+ %h/.config/noctalia/templates/cosmic/v2-palette.ron - - - - ${../../dotfiles/noctalia/templates/cosmic/v2-palette.ron}"
        "L+ %h/.config/noctalia/templates/cosmic/v2-background.ron - - - - ${../../dotfiles/noctalia/templates/cosmic/v2-background.ron}"
        "L+ %h/.config/noctalia/templates/cosmic/v2-accent.ron - - - - ${../../dotfiles/noctalia/templates/cosmic/v2-accent.ron}"
        "L+ %h/.config/noctalia/templates/cosmic/v2-primary.ron - - - - ${../../dotfiles/noctalia/templates/cosmic/v2-primary.ron}"
        "L+ %h/.config/noctalia/templates/cosmic/v2-secondary.ron - - - - ${../../dotfiles/noctalia/templates/cosmic/v2-secondary.ron}"
        "L+ %h/.config/noctalia/templates/cosmic/term-schemes.ron - - - - ${../../dotfiles/noctalia/templates/cosmic/term-schemes.ron}"

        # --- COSMIC apps static UX polish (colors are live-rendered by Noctalia templates above) ---
        "d %h/.config/cosmic/com.system76.CosmicTheme.Mode/v1 0755 - - -"
        "L+ %h/.config/cosmic/com.system76.CosmicTheme.Mode/v1/is_dark - - - - ${../../dotfiles/cosmic/is_dark}"
        "d %h/.config/cosmic/com.system76.CosmicTheme.Dark/v2 0755 - - -"
        "L+ %h/.config/cosmic/com.system76.CosmicTheme.Dark/v2/font - - - - ${../../dotfiles/cosmic/v2-font}"
        "L+ %h/.config/cosmic/com.system76.CosmicTheme.Dark/v2/mono_font - - - - ${../../dotfiles/cosmic/v2-mono-font}"
        "L+ %h/.config/cosmic/com.system76.CosmicTheme.Dark/v2/frosted_windows - - - - ${../../dotfiles/cosmic/v2-frosted-windows}"
        "L+ %h/.config/cosmic/com.system76.CosmicTheme.Dark/v2/frosted_system_interface - - - - ${../../dotfiles/cosmic/v2-frosted-windows}"
        "d %h/.config/cosmic/com.system76.CosmicTk/v1 0755 - - -"
        "L+ %h/.config/cosmic/com.system76.CosmicTk/v1/show_minimize - - - - ${../../dotfiles/cosmic/tk-show-minimize}"
        "L+ %h/.config/cosmic/com.system76.CosmicTk/v1/show_maximize - - - - ${../../dotfiles/cosmic/tk-show-maximize}"
        "L+ %h/.config/cosmic/com.system76.CosmicTk/v1/header_size - - - - ${../../dotfiles/cosmic/tk-header-size}"
        "d %h/.config/cosmic/com.system76.CosmicTerm/v1 0755 - - -"
        "L+ %h/.config/cosmic/com.system76.CosmicTerm/v1/show_headerbar - - - - ${../../dotfiles/cosmic/term-show-headerbar}"
        "L+ %h/.config/cosmic/com.system76.CosmicTerm/v1/syntax_theme_dark - - - - ${../../dotfiles/cosmic/term-syntax-theme-dark}"
        "L+ %h/.config/cosmic/com.system76.CosmicTerm/v1/font_name - - - - ${../../dotfiles/cosmic/term-font-name}"
        "L+ %h/.config/cosmic/com.system76.CosmicTerm/v1/font_size - - - - ${../../dotfiles/cosmic/term-font-size}"
        "L+ %h/.config/cosmic/com.system76.CosmicTerm/v1/tab_new_inherit_working_directory - - - - ${../../dotfiles/cosmic/term-inherit-cwd}"

        # --- Writable seed configs for Helix & btop (populated if absent so Noctalia hooks can update) ---
        "d %h/.config/helix 0755 - - -"
        "C %h/.config/helix/config.toml 0644 - - - ${../../dotfiles/helix/config.toml}"
        "d %h/.config/btop 0755 - - -"
        "C %h/.config/btop/btop.conf 0644 - - - ${../../dotfiles/btop/btop.conf}"

        # --- mpv hardware decode & XDG default apps ---
        "d %h/.config/mpv 0755 - - -"
        "L+ %h/.config/mpv/mpv.conf - - - - ${mpvConfig}"
        "L+ %h/.config/mimeapps.list - - - - ${../../dotfiles/xdg/mimeapps.list}"

        # --- Keep launcher clean (hide daemon/web-UI/TUI entries; apps & CLI remain intact) ---
        "d %h/.local/share/applications 0755 - - -"
        "L+ %h/.local/share/applications/dev.noctalia.Noctalia.desktop - - - - ${../../dotfiles/xdg/hidden.desktop}"
        "L+ %h/.local/share/applications/cups.desktop - - - - ${../../dotfiles/xdg/hidden.desktop}"
        "L+ %h/.local/share/applications/Helix.desktop - - - - ${../../dotfiles/xdg/hidden.desktop}"
        "L+ %h/.local/share/applications/btop.desktop - - - - ${../../dotfiles/xdg/hidden.desktop}"
      ]
      ++ lib.optional (cfg.hostNiriConfig != null)
        "L+ %h/.config/niri/host.kdl - - - - ${cfg.hostNiriConfig}";
    });
  };
}
