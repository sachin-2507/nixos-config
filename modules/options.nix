# Central declaration of custom `my.*` feature toggles and host/user metadata.
{ lib, ... }:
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

    desktop.niriNoctalia = {
      enable = mkEnableOption "Pure-Wayland Zero-Qt desktop (Niri + Noctalia v5 + COSMIC apps)";

      notchBar = mkOption {
        type = types.bool;
        default = false;
        description = "Use the 37px notch-aware Noctalia top bar (empty center) and bottom OSDs.";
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
    ambientDisplay.enable = mkOption {
      type = types.bool;
      default = false;
      description = "Enable Apple Silicon ALS auto-brightness (adaptive macOS offset) and True Tone.";
    };
  };
}
