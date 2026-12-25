# Cross-device Continuity & Sync Suite (macOS / Linux / Android / iOS).
# Every capability is zero-Qt, 100% cached on aarch64/x86_64, individually toggleable,
# and surfaced natively in Noctalia's Connect tab & top-bar indicator.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.continuity;
  inherit (config.my) hostName primaryUser;

  # Evaluate only the two packages whose derivations diverge under Aurora's overlay
  # (valent, gvfs) from unoverlaid nixpkgs so everything fetches 100% pre-built.
  basePkgs =
    if config.my.isAurora then
      import pkgs.path {
        system = pkgs.stdenv.hostPlatform.system;
      }
    else
      pkgs;

  # Smart 1-click Android screen mirror launcher (scrcpy over USB or Wi-Fi ADB).
  androidMirrorScript = pkgs.writeShellApplication {
    name = "android-mirror";
    runtimeInputs = [
      pkgs.android-tools
      pkgs.scrcpy
      pkgs.gnugrep
      pkgs.libnotify
    ];
    text = ''
      if ! adb devices 2>/dev/null | grep -qE '[[:space:]]device$'; then
        notify-send -a "Android Mirror" -i phone "No Android Device Detected" \
          "Plug in via USB with USB Debugging enabled (or run: adb connect <phone-ip>)." || true
        exit 0
      fi
      exec scrcpy \
        --turn-screen-off \
        --stay-awake \
        --window-title "Android Mirror" \
        "$@"
    '';
  };

  # Clean right-click Taildrop sender (used by COSMIC Files context actions or CLI).
  # Sends immediately when one online Tailscale peer exists; opens a compact fzf picker
  # when multiple peers exist, and reports results via desktop notification.
  taildropSendScript = pkgs.writeShellApplication {
    name = "taildrop-send";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      pkgs.libnotify
      pkgs.tailscale
    ];
    text = ''
      if [ "$#" -eq 0 ]; then
        exit 0
      fi

      status_json="$(tailscale status --json 2>/dev/null || true)"
      if [ -z "$status_json" ]; then
        notify-send -a "Taildrop" -i network-offline "Tailscale Disconnected" \
          "Enable Tailscale Mesh in Connect & Sync before sending files." || true
        exit 1
      fi

      peers="$(printf '%s' "$status_json" | jq -r '
        [(.Peer // {}) | to_entries[] | .value | select(.Online == true) | .HostName]
        | unique | .[]
      ' 2>/dev/null || true)"

      if [ -z "$peers" ]; then
        notify-send -a "Taildrop" -i network-offline "No Online Tailscale Devices" \
          "Bring another device online on your Tailnet to receive files." || true
        exit 1
      fi

      peer_count="$(printf '%s\n' "$peers" | wc -l | tr -d '[:space:]')"
      target=""

      if [ "$peer_count" -eq 1 ]; then
        target="$peers"
      elif [ -t 0 ] && command -v fzf >/dev/null 2>&1; then
        target="$(printf '%s\n' "$peers" | fzf --prompt="Send via Taildrop to > " --height=40% --reverse || true)"
      else
        exec cosmic-term -e "$0" "$@"
      fi

      [ -n "$target" ] || exit 0

      if tailscale file cp "$@" "''${target}:"; then
        notify-send -a "Taildrop" -i document-send "Sent via Taildrop" \
          "Delivered $# item(s) to $target." || true
      else
        notify-send -a "Taildrop" -i dialog-error "Taildrop Failed" \
          "Could not send files to $target." || true
        exit 1
      fi
    '';
  };
in
{
  config = lib.mkMerge [
    # --- 1. LocalSend (AirDrop across macOS / Linux / iOS / Android) ---
    (lib.mkIf cfg.localsend.enable {
      programs.localsend = {
        enable = true;
        openFirewall = true;
      };
    })

    # --- 2. Valent (Zero-Qt KDE Connect client for Android & iOS) ---
    # Valent ships its own upstream XDG autostart + D-Bus activation service, so no
    # extra systemd user unit is needed (and avoiding a duplicate avoids bus-name races).
    (lib.mkIf cfg.valent.enable {
      environment.systemPackages = [ basePkgs.valent ];

      networking.firewall = {
        allowedTCPPortRanges = [
          {
            from = 1714;
            to = 1764;
          }
        ];
        allowedUDPPortRanges = [
          {
            from = 1714;
            to = 1764;
          }
        ];
      };
    })

    # --- 3. Tailscale (Private WireGuard Mesh VPN + Zero-sudo UI Control) ---
    (lib.mkIf cfg.tailscale.enable {
      environment.systemPackages = [ taildropSendScript ];

      services.tailscale = {
        enable = true;
        useRoutingFeatures = lib.mkDefault "both";
        openFirewall = true;
      };

      # Grant primary user Tailscale operator privileges so `tailscale up/down`
      # works with one click from Noctalia's Connect tab without sudo prompts.
      systemd.services.tailscale-operator = {
        description = "Configure Tailscale non-root operator for ${primaryUser}";
        after = [ "tailscaled.service" ];
        wants = [ "tailscaled.service" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = pkgs.writeShellScript "tailscale-set-operator" ''
            for _ in 1 2 3 4 5 6 7 8 9 10; do
              [ -S /run/tailscale/tailscaled.sock ] && break
              sleep 0.5
            done
            ${pkgs.tailscale}/bin/tailscale set --operator=${primaryUser} || true
          '';
        };
      };
    })

    # --- 4. Syncthing (E2E Peer-to-Peer Folder Sync; on-demand by default) ---
    (lib.mkIf cfg.syncthing.enable {
      environment.systemPackages = [ pkgs.syncthing ];

      networking.firewall = {
        allowedTCPPorts = [ 22000 ];
        allowedUDPPorts = [
          22000
          21027
        ];
      };

      systemd.user.services.syncthing = {
        description = "Syncthing Peer-to-Peer File Synchronization";
        after = [ "network.target" ];
        wantedBy = lib.optional cfg.syncthing.autostart "default.target";
        serviceConfig = {
          ExecStart = "${pkgs.syncthing}/bin/syncthing serve --no-browser --no-restart";
          Restart = "on-failure";
          RestartSec = 5;
        };
      };
    })

    # --- 5. lan-mouse (Universal Control — Pure-Rust Wayland KVM) ---
    (lib.mkIf cfg.lanMouse.enable {
      environment.systemPackages = [ pkgs.lan-mouse ];
      networking.firewall.allowedUDPPorts = [ 4242 ];

      # On-demand daemon toggled from Noctalia's Connect tab (0% RAM when off).
      systemd.user.services.lan-mouse = {
        description = "lan-mouse Universal Control Daemon";
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        serviceConfig = {
          ExecStart = "${pkgs.lan-mouse}/bin/lan-mouse --daemon";
          Restart = "on-failure";
          RestartSec = 3;
        };
      };
    })

    # --- 6. UxPlay (On-Demand AirPlay 2 Receiver for iPhone / iPad / macOS) ---
    (lib.mkIf cfg.airplay.enable {
      environment.systemPackages = [ pkgs.uxplay ];

      services.avahi = {
        enable = lib.mkDefault true;
        nssmdns4 = lib.mkDefault true;
        openFirewall = lib.mkDefault true;
        settings.publish = {
          disable-publishing = lib.mkDefault false;
          disable-user-service-publishing = lib.mkDefault false;
          publish-addresses = lib.mkDefault true;
        };
      };

      networking.firewall = {
        allowedTCPPorts = [
          7000
          7001
          7100
        ];
        allowedUDPPorts = [
          6000
          6001
          7011
        ];
      };

      # On-demand AirPlay receiver toggled from Noctalia's Connect tab (0% RAM when off).
      systemd.user.services.uxplay-airplay = {
        description = "UxPlay AirPlay 2 Receiver (${hostName})";
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        serviceConfig = {
          ExecStart = "${pkgs.uxplay}/bin/uxplay -n ${hostName} -nh -p -vs waylandsink";
          Restart = "on-failure";
          RestartSec = 3;
        };
      };
    })

    # --- 7. Android Screen Mirroring (scrcpy + ADB; USB permissions handled by systemd uaccess) ---
    # Launch cleanly from Connect & Sync -> Mirror Android (or `android-mirror` CLI) without
    # cluttering the App Launcher with duplicate scrcpy / console entries.
    (lib.mkIf cfg.androidMirror.enable {
      environment.systemPackages = [
        pkgs.android-tools
        pkgs.scrcpy
        androidMirrorScript
      ];
    })

    # Hide utility / duplicate desktop entries already integrated into Noctalia's Connect tab
    # so the App Launcher stays focused on real daily GUI applications.
    (lib.mkIf config.my.desktop.niriNoctalia.enable {
      systemd.user.tmpfiles.users = lib.genAttrs config.my.users (_: {
        rules =
          [ "d %h/.local/share/applications 0755 - - -" ]
          ++ lib.optionals cfg.androidMirror.enable [
            "L+ %h/.local/share/applications/scrcpy.desktop - - - - ${../../dotfiles/xdg/hidden.desktop}"
            "L+ %h/.local/share/applications/scrcpy-console.desktop - - - - ${../../dotfiles/xdg/hidden.desktop}"
          ]
          ++ lib.optional cfg.syncthing.enable
            "L+ %h/.local/share/applications/syncthing-ui.desktop - - - - ${../../dotfiles/xdg/hidden.desktop}"
          ++ lib.optional cfg.lanMouse.enable
            "L+ %h/.local/share/applications/de.feschber.LanMouse.desktop - - - - ${../../dotfiles/xdg/hidden.desktop}";
      });
    })

    # --- 8. iPhone / iPad USB-C Access in COSMIC Files ---
    (lib.mkIf cfg.iosUsb.enable {
      services.usbmuxd.enable = true;
      services.gvfs = {
        enable = true;
        package = basePkgs.gvfs;
      };
      environment.systemPackages = [
        pkgs.libimobiledevice
        pkgs.ifuse
      ];
    })

    # --- 9. On-Demand Cloud Drive Mounts (rclone) ---
    (lib.mkIf cfg.cloudMount.enable {
      environment.systemPackages = [ pkgs.rclone ];
    })
  ];
}
