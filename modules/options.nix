# Central declaration of custom `my.*` feature toggles and host/user metadata.
{ config, lib, ... }:
let
  inherit (lib) mkEnableOption mkOption types;
in
{
  options.my = {
    hostName = mkOption {
      type = types.str;
      description = "System hostname and flake configuration name.";
    };

    isAurora = mkOption {
      type = types.bool;
      default = false;
      description = "Whether this host runs Aurora Silicon NixOS on Apple Silicon.";
    };

    primaryUser = mkOption {
      type = types.str;
      description = "Primary user owning the local flake repository.";
    };

    users = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "List of human user accounts enabled on this host.";
    };

    flakeDir = mkOption {
      type = types.str;
      description = "Absolute path to this flake repository on the host.";
    };

    timezone.auto = mkOption {
      type = types.bool;
      default = true;
      description = "Automatically detect and update system timezone via geoclue2 + systemd-timedated.";
    };

    hardware = {
      laptop = mkOption {
        type = types.bool;
        default = false;
        description = "Enable laptop power/lid management (logind lid rules and Caffeine/Clamshell lid guard).";
      };

      powerKey = mkOption {
        type = types.enum [
          "lock"
          "suspend"
          "poweroff"
          "ignore"
        ];
        default = if config.my.hardware.laptop then "lock" else "poweroff";
        description = "Action taken by systemd-logind on short power-button press.";
      };

      lidSwitch = mkOption {
        type = types.enum [
          "suspend"
          "ignore"
          "lock"
          "poweroff"
        ];
        default = "suspend";
        description = "Default systemd-logind action when closing the laptop lid on battery.";
      };

      lidSwitchExternalPower = mkOption {
        type = types.enum [
          "suspend"
          "ignore"
          "lock"
          "poweroff"
        ];
        default = "suspend";
        description = "Default systemd-logind action when closing the laptop lid on AC power.";
      };

      lidSwitchDocked = mkOption {
        type = types.enum [
          "ignore"
          "suspend"
          "lock"
        ];
        default = "ignore";
        description = "Default systemd-logind action when closing the laptop lid with an external display attached.";
      };
    };

    desktop.niriNoctalia = {
      enable = mkEnableOption "Pure-Wayland Zero-Qt desktop (Niri + Noctalia v5 + COSMIC apps)";

      notchBar = mkOption {
        type = types.bool;
        default = false;
        description = "Use the 37px notch-aware Noctalia top bar (empty center) and bottom OSDs.";
      };

      barMode = mkOption {
        type = types.enum [
          "smart"
          "always"
          "hidden"
        ];
        default = "smart";
        description = "Default Top Bar visibility mode (smart auto-hide, always visible, or hidden).";
      };

      dockMode = mkOption {
        type = types.enum [
          "smart"
          "always"
          "hidden"
        ];
        default = "smart";
        description = "Default Bottom Dock visibility mode (smart auto-hide, always visible, or hidden).";
      };

      dockPinned = mkOption {
        type = types.nullOr (types.listOf types.str);
        default = null;
        description = "Optional custom list of desktop IDs pinned to the dock (null = auto-derived from enabled profiles).";
      };

      palette = mkOption {
        type = types.str;
        default = "Obsidian";
        description = "Default Noctalia custom color palette name.";
      };

      wallpaper = mkOption {
        type = types.path;
        default = ../dotfiles/noctalia/wallpapers/obsidian.jpg;
        description = "Default wallpaper path synced to desktop and Noctalia Greeter.";
      };

      hostNiriConfig = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = "Optional per-host Niri KDL snippet symlinked to ~/.config/niri/host.kdl.";
      };
    };

    flatpak = {
      enable = mkEnableOption "Declarative Flathub remote and Flatpak app sync";

      apps = mkOption {
        type = types.listOf types.str;
        default = [ "com.github.tchx84.Flatseal" ];
        description = "Flathub application IDs ensured installed automatically.";
      };
    };

    antigravity.enable = mkEnableOption "Google Antigravity desktop application";
    gaming.enable = mkEnableOption "Steam, GameMode, Gamescope, MangoHud, and GPU/VA-API tools";
    containers.enable = mkEnableOption "Rootless Podman (Docker compat), Distrobox, and podman-tui";
    ambientDisplay.enable = mkEnableOption "Apple Silicon ALS auto-brightness (adaptive macOS offset) and True Tone";
  };
}
