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

  # Evaluate GTK/GL-adjacent desktop packages from unoverlaid nixpkgs on Aurora
  # so they fetch 100% pre-built from cache.nixos.org without local rebuilds.
  basePkgs =
    if config.my.isAurora then
      import pkgs.path {
        system = pkgs.stdenv.hostPlatform.system;
        config.allowUnfree = true;
      }
    else
      pkgs;

  # Smart 1-click Android screen mirror launcher (scrcpy over USB or Wi-Fi ADB).
  androidMirrorScript = pkgs.writeShellApplication {
    name = "android-mirror";
    runtimeInputs = [
      basePkgs.android-tools
      basePkgs.scrcpy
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

  androidMirrorDesktop = pkgs.makeDesktopItem {
    name = "android-mirror";
    desktopName = "Android Mirror (scrcpy)";
    comment = "Mirror and control your Android phone over USB or Wi-Fi";
    exec = "${androidMirrorScript}/bin/android-mirror";
    icon = "phone";
    categories = [
      "Utility"
      "Network"
    ];
    terminal = false;
  };
in
{
  config = lib.mkMerge [
    # --- 1. LocalSend (AirDrop across macOS / Linux / iOS / Android) ---
    (lib.mkIf cfg.localsend.enable {
      programs.localsend = {
        enable = true;
        package = basePkgs.localsend;
        openFirewall = true;
      };
    })

    # --- 2. Valent (Zero-Qt KDE Connect client for Android & iOS) ---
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

      # Run Valent in background at login for seamless clipboard, notifications & SMS.
      systemd.user.services.valent = {
        description = "Valent Phone Sync (KDE Connect protocol)";
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        wantedBy = [ "graphical-session.target" ];
        serviceConfig = {
          ExecStart = "${basePkgs.valent}/bin/valent --gapplication-service";
          Restart = "on-failure";
          RestartSec = 5;
        };
      };
    })

    # --- 3. Tailscale (Private WireGuard Mesh VPN + Zero-sudo UI Control) ---
    (lib.mkIf cfg.tailscale.enable {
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
      environment.systemPackages = [ basePkgs.lan-mouse ];
      networking.firewall.allowedUDPPorts = [ 4242 ];

      # On-demand daemon toggled from Noctalia's Connect tab (0% RAM when off).
      systemd.user.services.lan-mouse = {
        description = "lan-mouse Universal Control Daemon";
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        serviceConfig = {
          ExecStart = "${basePkgs.lan-mouse}/bin/lan-mouse --daemon";
          Restart = "on-failure";
          RestartSec = 3;
        };
      };
    })

    # --- 6. UxPlay (On-Demand AirPlay 2 Receiver for iPhone / iPad / macOS) ---
    (lib.mkIf cfg.airplay.enable {
      environment.systemPackages = [ basePkgs.uxplay ];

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
          ExecStart = "${basePkgs.uxplay}/bin/uxplay -n ${hostName} -nh -p -vs waylandsink";
          Restart = "on-failure";
          RestartSec = 3;
        };
      };
    })

    # --- 7. Android Screen Mirroring (scrcpy + ADB; USB permissions handled by systemd uaccess) ---
    (lib.mkIf cfg.androidMirror.enable {
      environment.systemPackages = [
        basePkgs.android-tools
        basePkgs.scrcpy
        androidMirrorScript
        androidMirrorDesktop
      ];
    })

    # --- 8. iPhone / iPad USB-C Access in COSMIC Files ---
    (lib.mkIf cfg.iosUsb.enable {
      services.usbmuxd.enable = true;
      services.gvfs = {
        enable = true;
        package = basePkgs.gvfs;
      };
      environment.systemPackages = [
        basePkgs.libimobiledevice
        basePkgs.ifuse
      ];
    })

    # --- 9. On-Demand Cloud Drive Mounts (rclone) ---
    (lib.mkIf cfg.cloudMount.enable {
      environment.systemPackages = [ pkgs.rclone ];
    })
  ];
}
