# Pure-Wayland Zero-Qt Desktop: Niri + Noctalia v5 + Noctalia Greeter + COSMIC Apps.
# Deploys shared + per-host dotfiles, composable Noctalia config, Obsidian palette,
# live COSMIC templates, Helix/btop seeds, and XDG MIME defaults declaratively to `my.users`.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.desktop.niriNoctalia;
  isLaptop = config.my.hardware.laptop;
  hasAmbient = config.my.ambientDisplay.enable;
  cont = config.my.continuity;
  hasConnect =
    cont.enable
    || cont.localsend.enable
    || cont.valent.enable
    || cont.tailscale.enable
    || cont.syncthing.enable
    || cont.lanMouse.enable
    || cont.airplay.enable
    || cont.androidMirror.enable
    || config.my.passkeys.bitwarden.enable;
  wallpaperName = baseNameOf (toString cfg.wallpaper);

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

  noctaliaConfig = import ./noctalia-config.nix {
    inherit config lib pkgs;
  };

  # Auto-size the native System & Connect floating panel to match enabled tabs/cards.
  systemTabHeight =
    290
    + (if hasAmbient then 220 else 0)
    + (if isLaptop then 165 else 105)
    + (if hasConnect then 40 else 0);

  panelHeight = if hasConnect then lib.max systemTabHeight 650 else systemTabHeight;

  controlsPluginToml = pkgs.writeText "plugin.toml" ''
    id = "aurora/controls"
    name = "System & Connect"
    version = "1.1.0"
    plugin_api = 43
    author = "aurora"
    license = "MIT"
    dependencies = []
    tags = ["system", "controls", "continuity"]
    icon = "adjustments-horizontal"
    description = "Native Obsidian hub for Auto-Brightness, True Tone, Bar/Dock, Lid Close, Idle Sleep, and Cross-Device Connect & Sync."

    [[widget]]
    id = "connect"
    entry = "widget-connect.luau"

    [[shortcut]]
    id = "true_tone"
    entry = "shortcut-truetone.luau"

    [[shortcut]]
    id = "panel_open"
    entry = "shortcut-panel.luau"

    [[panel]]
    id = "panel"
    entry = "panel.luau"
    width = 460
    height = ${toString panelHeight}
    placement = "attached"
    position = "center"
  '';

  # Event-driven 3-mode laptop lid-switch guard (standard systemd-inhibit, zero root):
  #   ~/.local/state/aurora-controls/lid_mode:
  #     "caffeine" (default) -> inhibit lid-close + sleep while Noctalia Caffeine is ON
  #     "ignore"             -> always inhibit lid-close (clamshell / downloads stay awake)
  #     "suspend"            -> never inhibit lid-close (always suspend on lid close)
  noctaliaCaffeineLid = pkgs.writeShellApplication {
    name = "noctalia-caffeine-lid";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.glib
      pkgs.gnugrep
      pkgs.systemd
    ];
    text = ''
      inhibitor_pid=""
      inhibitor_scope=""
      state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/aurora-controls"
      mode_file="$state_dir/lid_mode"
      legacy_file="$state_dir/caffeine_lid"

      cleanup() {
        if [ -n "$inhibitor_pid" ] && kill -0 "$inhibitor_pid" 2>/dev/null; then
          kill "$inhibitor_pid" 2>/dev/null || true
          wait "$inhibitor_pid" 2>/dev/null || true
        fi
        inhibitor_pid=""
        inhibitor_scope=""
      }
      trap cleanup EXIT INT TERM

      read_mode() {
        if [ -r "$mode_file" ]; then
          m="$(tr -d '[:space:]' < "$mode_file")"
          case "$m" in
            caffeine|suspend|ignore) echo "$m"; return ;;
          esac
        fi
        if [ -r "$legacy_file" ] && [ "$(tr -d '[:space:]' < "$legacy_file")" = "0" ]; then
          echo "suspend"
          return
        fi
        echo "caffeine"
      }

      set_scope() {
        want="$1"
        if [ "$want" = "$inhibitor_scope" ]; then
          if [ -z "$want" ] || ( [ -n "$inhibitor_pid" ] && kill -0 "$inhibitor_pid" 2>/dev/null ); then
            return
          fi
        fi
        cleanup
        case "$want" in
          caffeine)
            systemd-inhibit \
              --what=handle-lid-switch:sleep \
              --who="Noctalia Caffeine (Lid)" \
              --why="Keep awake on lid close while Caffeine is active" \
              --mode=block \
              sleep infinity &
            inhibitor_pid=$!
            inhibitor_scope="caffeine"
            ;;
          lid)
            systemd-inhibit \
              --what=handle-lid-switch \
              --who="Noctalia Lid-Guard" \
              --why="Stay awake on lid close" \
              --mode=block \
              sleep infinity &
            inhibitor_pid=$!
            inhibitor_scope="lid"
            ;;
        esac
      }

      sync_state() {
        mode="$(read_mode)"
        case "$mode" in
          ignore)
            set_scope "lid"
            ;;
          suspend)
            set_scope ""
            ;;
          *)
            if systemd-inhibit --list --json=short --no-pager 2>/dev/null \
                | grep -q '"who":"noctalia"[^}]*"what":"idle"[^}]*"why":"Caffeine"'; then
              set_scope "caffeine"
            else
              set_scope ""
            fi
            ;;
        esac
      }

      trap sync_state USR1
      sync_state
      # Event-driven unprivileged D-Bus watch on systemd-logind (0% CPU while idle).
      # Uses process substitution so `read` runs in the main shell and responds to SIGUSR1 immediately.
      while IFS= read -r line; do
        case "$line" in
          *BlockInhibited*) sync_state ;;
        esac
      done < <(gdbus monitor --system --dest org.freedesktop.login1 --object-path /org/freedesktop/login1 2>/dev/null)
    '';
  };

  # Copy selected file/folder paths cleanly to the Wayland clipboard (used by COSMIC Files).
  copyPathScript = pkgs.writeShellApplication {
    name = "cosmic-copy-path";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.noctalia
      pkgs.wl-clipboard
    ];
    text = ''
      [ "$#" -gt 0 ] || exit 0
      printf '%s\n' "$@" | wl-copy
      if [ "$#" -eq 1 ]; then
        noctalia msg osd-show copy "Path Copied" >/dev/null 2>&1 || true
      else
        noctalia msg osd-show copy "$# Paths Copied" >/dev/null 2>&1 || true
      fi
    '';
  };

  # Declarative, profile-aware right-click context actions for COSMIC Files (native RON config).
  mkContextAction =
    {
      name,
      selection,
      command,
      confirm ? false,
    }:
    ''
      (
          name: "${name}",
          confirm: ${if confirm then "true" else "false"},
          selection: ${selection},
          steps: [
              "${command}",
          ],
      ),
    '';

  cosmicContextActions = pkgs.writeText "cosmic-files-context-actions" (
    "[\n"
    + lib.concatStrings (
      lib.optional cont.localsend.enable (mkContextAction {
        name = "Send via LocalSend";
        selection = "Files";
        command = "localsend_app %F";
      })
      ++ lib.optional cont.valent.enable (mkContextAction {
        name = "Send via Valent (Phone)";
        selection = "Files";
        command = "valent %U";
      })
      ++ lib.optional cont.tailscale.enable (mkContextAction {
        name = "Send via Taildrop";
        selection = "Files";
        command = "taildrop-send %F";
      })
      ++ lib.optional config.my.dev.zed.enable (mkContextAction {
        name = "Open in Zed";
        selection = "Any";
        command = "zeditor %F";
      })
      ++ lib.optional config.my.antigravity.enable (mkContextAction {
        name = "Open in Antigravity";
        selection = "Folders";
        command = "antigravity %F";
      })
      ++ [
        (mkContextAction {
          name = "Copy Path";
          selection = "Any";
          command = "cosmic-copy-path %F";
        })
      ]
    )
    + "]\n"
  );

  # Portable Niri display refresh rate & ProMotion VRR helper (`display-refresh`).
  # Auto-detects the primary output (prefers internal eDP-*, otherwise first monitor)
  # and its native resolution's highest & 60 Hz modes from `niri msg -j outputs`.
  # Modes:
  #   max — Locked highest Hz with on-demand VRR (smooth desktop + VRR for video/games)
  #   vrr — Always-on adaptive VRR / ProMotion (scales refresh down when idle)
  #   60  — Capped 60 Hz (maximum battery endurance)
  displayRefreshScript = pkgs.writeShellApplication {
    name = "display-refresh";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      niriPkg
    ];
    text = ''
      state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/aurora-controls"
      state_file="$state_dir/display_refresh"
      cmd="''${1:-status}"

      read_saved() {
        local val=""
        if [ -r "$state_file" ]; then
          IFS= read -r val < "$state_file" || true
          val="''${val//[[:space:]]/}"
        fi
        case "$val" in
          max|vrr|60) printf '%s' "$val" ;;
          *) printf 'max' ;;
        esac
      }

      fmt_mhz() {
        local mhz="$1"
        printf '%d.%03d' "$(( mhz / 1000 ))" "$(( mhz % 1000 ))"
      }

      probe_output() {
        local json=""
        json="$(niri msg -j outputs 2>/dev/null || true)"
        [ -n "$json" ] || return 1
        printf '%s' "$json" | jq -r '
          (
            (keys_unsorted | map(select(startswith("eDP-"))) | first)
            // (keys_unsorted | first)
          ) as $name
          | if $name == null then empty else
              .[$name] as $o
              | ($o.modes[$o.current_mode // 0]
                  // ($o.modes | map(select(.is_preferred)) | first)
                  // $o.modes[0]) as $cur
              | if $cur == null then empty else
                  ($o.modes | map(select(.width == $cur.width and .height == $cur.height))) as $same
                  | ($same | max_by(.refresh_rate).refresh_rate) as $max_r
                  | ($same
                      | map(select(.refresh_rate >= 55000 and .refresh_rate <= 65000))
                      | sort_by((.refresh_rate - 60000) | if . < 0 then -. else . end)
                      | first | .refresh_rate // 0) as $r60
                  | "\($name)\t\($cur.width)\t\($cur.height)\t\($cur.refresh_rate)\t\($max_r)\t\($r60)\t\(if $o.vrr_supported then 1 else 0 end)\t\(if $o.vrr_enabled then 1 else 0 end)"
                end
            end
        '
      }

      case "$cmd" in
        status)
          info="$(probe_output || true)"
          if [ -z "$info" ]; then
            printf '0\t\t60\t0\t0\tmax\n'
            exit 0
          fi
          IFS=$'\t' read -r out_name _w _h cur_mhz max_mhz mhz_60 vrr_sup vrr_en <<< "$info"
          max_hz=$(( (max_mhz + 500) / 1000 ))
          cur_hz=$(( (cur_mhz + 500) / 1000 ))
          has_60=0
          if (( mhz_60 > 0 && max_hz > 65 )); then
            has_60=1
          fi
          supported=0
          if (( vrr_sup == 1 || has_60 == 1 )); then
            supported=1
          fi
          saved="$(read_saved)"
          active="max"
          if (( has_60 == 1 && cur_hz <= 65 )); then
            active="60"
          elif (( vrr_sup == 1 && vrr_en == 1 )); then
            if [ "$saved" = "max" ]; then
              active="max"
            else
              active="vrr"
            fi
          fi
          printf '%d\t%s\t%d\t%d\t%d\t%s\n' "$supported" "$out_name" "$max_hz" "$vrr_sup" "$has_60" "$active"
          ;;

        set)
          mode="''${2:-max}"
          case "$mode" in
            max|vrr|60) ;;
            *)
              echo "Usage: display-refresh set <max|vrr|60>" >&2
              exit 2
              ;;
          esac
          info="$(probe_output || true)"
          [ -n "$info" ] || exit 1
          IFS=$'\t' read -r out_name w h _cur_mhz max_mhz mhz_60 vrr_sup _vrr_en <<< "$info"
          max_rate="$(fmt_mhz "$max_mhz")"
          rate_60=""
          if (( mhz_60 > 0 )); then
            rate_60="$(fmt_mhz "$mhz_60")"
          fi

          mkdir -p "$state_dir"
          printf '%s\n' "$mode" > "$state_file"

          case "$mode" in
            max)
              niri msg output "$out_name" mode "''${w}x''${h}@''${max_rate}"
              if (( vrr_sup == 1 )); then
                niri msg output "$out_name" vrr --on-demand on
              fi
              ;;
            vrr)
              niri msg output "$out_name" mode "''${w}x''${h}@''${max_rate}"
              if (( vrr_sup == 1 )); then
                niri msg output "$out_name" vrr on
              fi
              ;;
            60)
              if (( vrr_sup == 1 )); then
                niri msg output "$out_name" vrr off
              fi
              if [ -n "$rate_60" ]; then
                niri msg output "$out_name" mode "''${w}x''${h}@''${rate_60}"
              fi
              ;;
          esac
          ;;

        restore)
          saved="$(read_saved)"
          if [ "$saved" = "max" ]; then
            exit 0
          fi
          exec "$0" set "$saved"
          ;;

        *)
          echo "Usage: display-refresh <status|set <max|vrr|60>|restore>" >&2
          exit 2
          ;;
      esac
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

    # --- Hybrid Wayland Portals (Obsidian COSMIC FileChooser + Niri ScreenCast) ---
    # Routes every Open/Save/Import dialog across Firefox, Chrome, Bitwarden, Zed,
    # Antigravity, and Flatpaks through native Rust/Iced xdg-desktop-portal-cosmic,
    # while keeping xdg-desktop-portal-gnome for Niri's Mutter ScreenCast interface.
    xdg.portal = {
      extraPortals = [ cosmicPkgs.xdg-desktop-portal-cosmic ];
      config.niri."org.freedesktop.impl.portal.FileChooser" = lib.mkForce "cosmic";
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

    # Event-driven 3-mode laptop lid guard (only enabled on laptops).
    systemd.user.services.noctalia-caffeine-lid = lib.mkIf isLaptop {
      description = "Manage lid-close suspend inhibition for Noctalia (Caffeine Guard / Stay Awake)";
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

    # Restore persisted ProMotion / refresh rate override once at login (0 bytes RAM after exit).
    systemd.user.services.niri-display-refresh = {
      description = "Restore persisted Niri display refresh rate / VRR mode";
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${displayRefreshScript}/bin/display-refresh restore";
      };
    };

    environment.systemPackages =
      (with pkgs; [
        # On-demand XWayland bridge for Niri (needed for Steam & Proton/X11 games)
        xwayland-satellite
        # Pure native Wayland media viewers & PipeWire screen recorder (zero Qt)
        imv
        mpv
        kooha
        # Fallback SVG icon theme + tiny CSS-only GTK3 theme for Noctalia dynamic GTK3/4 sync
        adwaita-icon-theme
        adw-gtk3
        copyPathScript
        displayRefreshScript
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
        # --- Niri & Screenshots directory ---
        "d %h/.config/niri 0755 - - -"
        "L+ %h/.config/niri/config.kdl - - - - ${../../dotfiles/niri/config.kdl}"
        "d %h/Pictures/Screenshots 0755 - - -"

        # --- Noctalia v5 config, Obsidian custom palette & live COSMIC user templates ---
        "d %h/.config/noctalia 0755 - - -"
        "L+ %h/.config/noctalia/config.toml - - - - ${noctaliaConfig}"
        "d %h/.config/noctalia/palettes 0755 - - -"
        "L+ %h/.config/noctalia/palettes/Obsidian.json - - - - ${../../dotfiles/noctalia/palettes/Obsidian.json}"
        "d %h/.config/noctalia/wallpapers 0755 - - -"
        "L+ %h/.config/noctalia/wallpapers/${wallpaperName} - - - - ${cfg.wallpaper}"
        "L+ %h/.config/noctalia/wallpapers/sapphire-silk.jpg - - - - ${../../dotfiles/noctalia/wallpapers/sapphire-silk.jpg}"
        "L+ %h/.config/noctalia/wallpapers/midnight-titanium.jpg - - - - ${../../dotfiles/noctalia/wallpapers/midnight-titanium.jpg}"
        "d %h/.config/noctalia/plugins/controls 0755 - - -"
        "L+ %h/.config/noctalia/plugins/catalog.toml - - - - ${../../dotfiles/noctalia/plugins/catalog.toml}"
        "L+ %h/.config/noctalia/plugins/controls/plugin.toml - - - - ${controlsPluginToml}"
        "L+ %h/.config/noctalia/plugins/controls/widget-connect.luau - - - - ${../../dotfiles/noctalia/plugins/controls/widget-connect.luau}"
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
        "d %h/.config/cosmic/com.system76.CosmicFiles/v1 0755 - - -"
        "L+ %h/.config/cosmic/com.system76.CosmicFiles/v1/context_actions - - - - ${cosmicContextActions}"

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
