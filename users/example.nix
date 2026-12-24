# Example user definition.
# Copy to `users/<username>.nix`, replace `alice` & `description`, and list
# `"<username>"` in your host's `users = [ ... ];` in `flake.nix`.
#
# Note: `podman` (when `my.containers.enable = true`) and `networkmanager`
# (on standard Linux desktops) are added automatically by the modules.
{ pkgs, ... }:
{
  users.users.alice = {
    isNormalUser = true;
    description = "Alice Example";
    extraGroups = [
      "wheel"
    ];
    autoSubUidGidRange = true;

    # Optional per-user packages (isolated from other users on the same machine):
    packages = with pkgs; [
      # ripgrep
      # fd
    ];
  };
}
