# Shared core settings for every host (Apple Silicon and standard Linux).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.my) hostName flakeDir isAurora;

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

      # Safely clean old Nix generations (keeping last 5 / 7 days) and unused Flatpaks
      clean:
          nh clean all --keep 5 --keep-since 7d
          flatpak uninstall --unused -y

      # Inspect uncommitted changes in the NixOS config repo
      diff:
          git -C ${flakeDir} status -s
          git -C ${flakeDir} diff
    ''
    + (
      if isAurora then
        ''

          # Update Aurora NixOS (verified channel-testing + Stage 2) and Flatpak apps
          update:
              sudo aurora-update
              flatpak update -y

          # Set macOS as the one-time boot target for the next reboot
          boot-macos:
              sudo aurora-bless --set-boot-macos --next

          # Quick Apple Silicon hardware & power check
          check-hw:
              @echo "=== Power Profile ==="
              powerprofilesctl
              @echo "=== Sleep Mode ==="
              cat /sys/power/mem_sleep
              @echo "=== Battery Charge Thresholds ==="
              @for f in status capacity charge_control_start_threshold charge_control_end_threshold charge_behaviour; do \
                  printf "  %s: %s\n" "$f" "$(cat /sys/class/power_supply/macsmc-battery/$f)"; \
              done
              @echo "=== AVD VA-API Hardware Video Decode ==="
              env -u LIBVA_DRIVER_NAME vainfo --display drm | head -n 30
        ''
      else
        ''

          # Update flake inputs, rebuild NixOS, and update Flatpak apps
          update:
              nix flake update --flake ${flakeDir}
              sudo nixos-rebuild switch --flake ${flakeDir}#${hostName}
              flatpak update -y
        ''
    )
  );
in
{
  networking.hostName = hostName;
  nixpkgs.config.allowUnfree = true;

  # Automatic timezone detection via geoclue2 (BeaconDB) + systemd-timedated.
  services.automatic-timezoned.enable = true;

  # macOS-style power button & lid behavior (works natively with Noctalia lockscreen).
  # LidSwitchIgnoreInhibited=no allows Caffeine to keep the laptop awake on lid close.
  services.logind.settings.Login = {
    HandlePowerKey = "lock";
    HandlePowerKeyLongPress = "poweroff";
    HandleLidSwitch = "suspend";
    HandleLidSwitchExternalPower = "suspend";
    HandleLidSwitchDocked = "ignore";
    LidSwitchIgnoreInhibited = "no";
  };

  # Keep the system lean: drop offline NixOS HTML manual and duplicate `nano` (we use `helix`).
  documentation.nixos.enable = false;
  programs.nano.enable = false;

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
