# Rootless Podman (Docker CLI + socket compat), Distrobox, and pure-TUI podman-tui.
# Automatically grants `podman` group membership to every user in `my.users`.
{ config, lib, pkgs, ... }:
{
  config = lib.mkIf config.my.containers.enable {
    virtualisation.podman = {
      enable = true;
      dockerCompat = true;
      dockerSocket.enable = true;
      defaultNetwork.settings.dns_enabled = true;
      autoPrune.enable = true;
    };

    users.users = lib.genAttrs config.my.users (_: {
      extraGroups = [ "podman" ];
    });

    environment.systemPackages = with pkgs; [
      distrobox
      podman-tui
    ];
  };
}
