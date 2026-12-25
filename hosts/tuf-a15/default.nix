# Host configuration: ASUS TUF Gaming A15 (FA506QM)
# CPU: AMD Ryzen 7 5800H | GPUs: AMD Cezanne (05:00.0) + NVIDIA RTX 3060 Mobile (01:00.0)
# Wi-Fi: MediaTek MT7921 (mt7921e) | Ethernet: Realtek RTL8168 (r8169)
# Replaces Bazzite alongside existing Windows installation (shared 2 GB EFI on nvme0n1p1).
{
  config,
  lib,
  pkgs,
  ...
}:
{
  # --- Bootloader (systemd-boot on existing 2 GB EFI; auto-detects Windows Boot Manager) ---
  # Note: Disable Secure Boot in ASUS BIOS before booting NixOS (or add lanzaboote later).
  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = 10;
  };
  boot.loader.efi.canTouchEfiVariables = true;

  # Needed by Monitor app's evdev/uinput remote input helper
  boot.kernelModules = [ "uinput" ];

  system.stateVersion = "25.11";

  # --- Regional & Keyboard Preferences (carried over from Bazzite) ---
  time.timeZone = "Asia/Kolkata";
  # Keep Windows dual-boot clock in sync (Windows defaults to local time RTC)
  time.hardwareClockInLocalTime = true;
  i18n.defaultLocale = "en_US.UTF-8";
  services.xserver.xkb.layout = "us";

  # --- Hardware: Firmware, AMD CPU, NVIDIA RTX 3060 Mobile PRIME Offload, ASUS TUF ---
  hardware.enableRedistributableFirmware = true;
  hardware.cpu.amd.updateMicrocode = lib.mkDefault true;

  services.xserver.videoDrivers = [
    "amdgpu"
    "nvidia"
  ];

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement = {
      enable = true;
      finegrained = true;
    };
    # RTX 3060 Mobile (Ampere 10de:2520) supports the open kernel module (matches Bazzite)
    open = true;
    nvidiaSettings = false;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
    prime = {
      offload = {
        enable = true;
        enableOffloadCmd = true;
      };
      amdgpuBusId = "PCI:5:0:0";
      nvidiaBusId = "PCI:1:0:0";
    };
  };

  # ASUS TUF controls (fan profiles, keyboard backlight, 80% battery charge limit via `asusctl -c 80`)
  services.asusd.enable = true;

  # --- Compatibility Symlink & Device Permissions for Monitor App ---
  # ~20 user scripts/units from Bazzite reference /var/home/sachin
  systemd.tmpfiles.rules = [
    "L+ /var/home - - - - /home"
  ];

  services.udev.extraRules = ''
    # Screen brightness control for Monitor app (replaces Bazzite's /etc/udev/rules.d/90-backlight.rules)
    ACTION=="add", SUBSYSTEM=="backlight", RUN+="${pkgs.coreutils}/bin/chown sachin:video /sys/class/backlight/%k/brightness", RUN+="${pkgs.coreutils}/bin/chmod 660 /sys/class/backlight/%k/brightness"
    # Allow Monitor app's evdev/uinput remote input helper without root
    KERNEL=="uinput", GROUP="input", MODE="0660", OPTIONS+="static_node=uinput"
  '';

  # Trust Tailscale interface so phone can reach Monitor (:7070) & Why On Earth (:7171)
  # while keeping those ports closed on public Wi-Fi/LAN.
  networking.firewall.trustedInterfaces = [ "tailscale0" ];

  # --- Containers: Real Docker (for ClickFlow) + Rootless Podman/Distrobox (no dockerCompat clash) ---
  virtualisation.docker.enable = true;
  virtualisation.podman = {
    enable = true;
    dockerCompat = false;
    defaultNetwork.settings.dns_enabled = true;
  };

  # --- Extra Packages for Sachin's Services, Projects & Tools ---
  environment.systemPackages = with pkgs; [
    # Runtime for Why On Earth dashboard (port 7171)
    nodejs_24
    # Runtime for Monitor app (PyGObject + dbus-python + venv support)
    (python3.withPackages (
      ps: with ps; [
        pygobject3
        dbus-python
        pip
        virtualenv
      ]
    ))
    gobject-introspection
    uv
    # Backup, containers & system utilities
    restic
    distrobox
    docker-compose
    mission-center
    brightnessctl
    ffmpeg
    libarchive
    jq
    curl
    wget
    unzip
    zip
  ];

  # --- Brother's Modular `my.*` Feature Toggles ---
  my = {
    timezone.auto = false;

    hardware = {
      laptop = true;
      powerKey = "lock";
      lidSwitch = "suspend";
      lidSwitchExternalPower = "ignore";
      lidSwitchDocked = "ignore";
    };

    desktop.niriNoctalia = {
      enable = true;
      notchBar = false;
      barMode = "smart";
      dockMode = "smart";
      idleSleep = false; # No screen blanking, dimming, or automatic sleep
      wallpaper = ./CheetahLove-UHD.jpg;
      hostNiriConfig = ./niri.kdl;
    };

    browsers.chrome.enable = true;
    antigravity.enable = true;
    dev.enable = true;
    shell.modern.enable = true;

    # Keep SSH_AUTH_SOCK untouched so ~/.ssh/oci_ed25519 & oracle_vps_ed25519 work natively
    passkeys.enable = false;

    # Gaming disabled for now (flip to `true` anytime to enable Steam/GameMode/Gamescope/MangoHud)
    gaming.enable = false;

    # Real Docker is configured above directly to avoid Podman dockerCompat conflict
    containers.enable = false;
    ambientDisplay.enable = false;

    # Selective Continuity: Tailscale, LocalSend, Valent (GSConnect replacement), scrcpy, rclone
    continuity = {
      enable = false;
      tailscale.enable = true;
      localsend.enable = true;
      valent.enable = true;
      androidMirror.enable = true;
      cloudMount.enable = true;
      syncthing.enable = false;
      lanMouse.enable = false;
      airplay.enable = false;
      iosUsb.enable = false;
    };

    # Flatpak apps carried over from Bazzite (Chrome, Firefox, Antigravity, Mission Center are native above)
    flatpak = {
      enable = true;
      apps = [
        "com.github.tchx84.Flatseal"
        "com.discordapp.Discord"
        "dev.vencord.Vesktop"
        "com.obsproject.Studio"
        "org.blender.Blender"
        "com.rustdesk.RustDesk"
        "org.jdownloader.JDownloader"
        "io.github.flattool.Warehouse"
      ];
    };
  };
}
