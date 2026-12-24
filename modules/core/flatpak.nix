# Declarative Flathub remote and Flatpak application provisioning.
# Works seamlessly alongside Aurora's aurora-flatpak-gl.service and on standard Linux.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.flatpak;
  appList = lib.concatStringsSep "\n" cfg.apps;
  syncScript = pkgs.writeShellApplication {
    name = "flatpak-apps-sync";
    runtimeInputs = [ config.services.flatpak.package ];
    text = ''
      # Ensure Flathub remote exists (idempotent; no-op when already configured).
      if ! flatpak remotes --system --columns=name | grep -qx 'flathub'; then
        flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
      fi

      # Install any missing declared apps (checks locally first so offline boots stay fast).
      while IFS= read -r app; do
        [ -n "$app" ] || continue
        if ! flatpak info --system "$app" >/dev/null 2>&1; then
          flatpak install --system --noninteractive -y flathub "$app" || true
        fi
      done <<'EOF'
      ${appList}
      EOF
    '';
  };
in
{
  config = lib.mkIf cfg.enable {
    services.flatpak.enable = lib.mkDefault true;

    systemd.services.flatpak-apps-sync = {
      description = "Ensure Flathub remote and declared Flatpak apps are installed";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ] ++ lib.optional config.my.isAurora "aurora-flatpak-gl.service";
      restartTriggers = [ syncScript ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        TimeoutStartSec = 300;
        ExecStart = "${syncScript}/bin/flatpak-apps-sync";
      };
    };
  };
}
