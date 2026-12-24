# Shared core settings for every host (Apple Silicon and standard Linux).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.my) hostName flakeDir isAurora;
  hw = config.my.hardware;
  hasFlatpak = config.my.flatpak.enable;

  # Strip enlightenment.efl from fastfetch-unwrapped on Aurora so Aurora's
  # Mesa/libinput overlay never triggers a local EFL compilation.
  fastfetchPkg =
    if isAurora then
      pkgs.fastfetch.override {
        fastfetch-unwrapped = pkgs.fastfetch-unwrapped.overrideAttrs (old: {
          buildInputs = lib.filter (p: (p.pname or "") != "efl") (old.buildInputs or [ ]);
        });
      }
    else
      pkgs.fastfetch;

  # Generate a host-aware ~/justfile (ujust-style ergonomics) deployed to every user.
  justfile = pkgs.writeText "justfile" (
    ''
      # ujust-inspired shortcuts for ${hostName} (${flakeDir})

      default:
          @just --list

      # Test local config changes without touching the bootloader
      test:
          sudo nixos-rebuild test --flake ${flakeDir}#${hostName}

      # Build and activate local config changes permanently
      switch:
          sudo nixos-rebuild switch --flake ${flakeDir}#${hostName}

      # Roll back to the previous NixOS generation
      rollback:
          sudo nixos-rebuild switch --rollback

      # Safely clean old Nix generations (keeping last 5 / 7 days)${lib.optionalString hasFlatpak " and unused Flatpaks"}
      clean:
          nh clean all --keep 5 --keep-since 7d
    ''
    + lib.optionalString hasFlatpak "    flatpak uninstall --unused -y\n"
    + ''

      # Inspect uncommitted changes in the NixOS config repo
      diff:
          git -C ${flakeDir} status -s
          git -C ${flakeDir} diff
    ''
    + (
      if isAurora then
        ''

          # Update Aurora NixOS (verified channel-testing + Stage 2)${lib.optionalString hasFlatpak " and Flatpak apps"}
          update:
              sudo aurora-update
        ''
        + lib.optionalString hasFlatpak "    flatpak update -y\n"
        + ''

          # Set macOS as the one-time boot target for the next reboot
          boot-macos:
              sudo aurora-bless --set-boot-macos --next

          # Quick Apple Silicon hardware & power check
          check-hw:
              @echo "=== Power Profile ==="
              powerprofilesctl
              @echo "=== Sleep Mode ==="
              cat /sys/power/mem_sleep
        ''
        + lib.optionalString hw.laptop (
          "    @echo \"=== Battery Charge Thresholds ===\"\n"
          + "    @for f in status capacity charge_control_start_threshold charge_control_end_threshold charge_behaviour; do \\\n"
          + "        printf \"  %s: %s\\n\" \"$f\" \"$(cat /sys/class/power_supply/macsmc-battery/$f)\"; \\\n"
          + "    done\n"
        )
        + "    @echo \"=== AVD VA-API Hardware Video Decode ===\"\n"
        + "    env -u LIBVA_DRIVER_NAME vainfo --display drm | head -n 30\n"
      else
        ''

          # Update flake inputs and rebuild NixOS${lib.optionalString hasFlatpak " + Flatpak apps"}
          update:
              nix flake update --flake ${flakeDir}
              sudo nixos-rebuild switch --flake ${flakeDir}#${hostName}
        ''
        + lib.optionalString hasFlatpak "    flatpak update -y\n"
    )
  );
in
{
  networking.hostName = hostName;
  nixpkgs.config.allowUnfree = lib.mkDefault true;

  # Automatic timezone detection via geoclue2 (BeaconDB) + systemd-timedated.
  services.automatic-timezoned.enable = config.my.timezone.auto;

  # Declarative systemd-logind power-button and (on laptops) lid-switch handling.
  # Uses priority 900 so it overrides distro `mkDefault` (e.g. Aurora sep.nix) while still
  # letting individual host files override `services.logind.settings.Login.*` directly.
  # LidSwitchIgnoreInhibited=no lets runtime inhibitors (Caffeine / Stay Awake mode) work cleanly.
  services.logind.settings.Login = {
    HandlePowerKey = lib.mkOverride 900 hw.powerKey;
    HandlePowerKeyLongPress = lib.mkOverride 900 "poweroff";
  }
  // lib.optionalAttrs hw.laptop {
    HandleLidSwitch = lib.mkOverride 900 hw.lidSwitch;
    HandleLidSwitchExternalPower = lib.mkOverride 900 hw.lidSwitchExternalPower;
    HandleLidSwitchDocked = lib.mkOverride 900 hw.lidSwitchDocked;
    LidSwitchIgnoreInhibited = lib.mkOverride 900 "no";
  };

  # Keep the system lean: drop offline NixOS HTML manual and duplicate `nano` (we use `helix`).
  documentation.nixos.enable = lib.mkDefault false;
  programs.nano.enable = lib.mkDefault false;

  # Ensure nix flakes & commands are enabled on non-Aurora hosts too.
  nix.settings.experimental-features = lib.mkDefault [
    "nix-command"
    "flakes"
  ];

  # Prevent Git `dubious ownership` warnings when sudo nixos-rebuild / aurora-update
  # evaluates a user-owned local Git flake repository.
  programs.git = {
    enable = true;
    config.safe.directory = flakeDir;
  };

  # Nix Helper (nh) pointing at this host's flake repo.
  programs.nh = {
    enable = true;
    flake = flakeDir;
  };

  # Crisp system fonts across all desktop environments.
  fonts.packages = with pkgs; [
    adwaita-fonts
    noto-fonts
    noto-fonts-color-emoji
  ];

  # Core CLI tools (zero GTK, zero Qt).
  environment.systemPackages = with pkgs; [
    just
    gh
    btop
    fastfetchPkg
    wl-clipboard
    helix
  ];

  # Deploy generated ~/justfile automatically for every configured user.
  systemd.user.tmpfiles.users = lib.genAttrs config.my.users (_: {
    rules = [
      "L+ %h/justfile - - - - ${justfile}"
    ];
  });
}
