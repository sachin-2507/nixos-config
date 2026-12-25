# Architecture-aware Gaming QoL (Aurora ARM64 Apple Silicon + standard x86_64 Linux).
# Zero Qt (host pkgs.fex omitted; Aurora Steam bundles ARM64EC FEX in Aurora-Proton11-9).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  isArm = pkgs.stdenv.hostPlatform.isAarch64;

  # Aurora's steam-unwrapped ships steam.desktop (Icon=steam) without a bundled icon
  # until Valve's client bootstraps on first run. Provide crisp Steam icons in hicolor.
  steamIcon = pkgs.runCommandLocal "aurora-steam-icon" { } ''
    mkdir -p $out/share/icons/hicolor/scalable/apps $out/share/icons/hicolor/symbolic/apps
    cp -L ${pkgs.morewaita-icon-theme}/share/icons/MoreWaita/scalable/apps/steam.svg \
      $out/share/icons/hicolor/scalable/apps/steam.svg
    cp -L ${pkgs.morewaita-icon-theme}/share/icons/MoreWaita/symbolic/apps/steam-symbolic.svg \
      $out/share/icons/hicolor/symbolic/apps/steam-symbolic.svg
  '';
in
{
  config = lib.mkIf config.my.gaming.enable {
    # On Aurora ARM64: native ARM64 Steam + aurora-play + Aurora-Proton11-9 + steam-hardware.
    # On x86_64 Linux: standard Steam + 32-bit Vulkan + steam-hardware.
    programs.steam = {
      enable = true;
      localNetworkGameTransfers.openFirewall = lib.mkDefault true;
      remotePlay.openFirewall = lib.mkDefault true;
    };

    # On Aurora: inherits Apple Silicon P-core pinning & schedutil defaults automatically.
    # Add all declared users to `gamemode` so gamemoded can apply thread priority/renice limits.
    programs.gamemode.enable = true;
    users.users = lib.genAttrs config.my.users (_: {
      extraGroups = [ "gamemode" ];
    });

    # Gamescope micro-compositor (CAP_SYS_NICE for stutter-free frame pacing; WSI is x86_64 only).
    programs.gamescope = {
      enable = true;
      capSysNice = true;
      enableWsi = !isArm;
    };

    environment.systemPackages =
      (with pkgs; [
        mangohud
        libva-utils
        vulkan-tools
      ])
      ++ lib.optional (config.my.isAurora && isArm) steamIcon;
  };
}
