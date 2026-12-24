# Official Google Chrome (native aarch64-linux & x86_64-linux, zero Qt).
# Tuned for macOS-grade Wayland ergonomics: HiDPI, VA-API hardware decode,
# 2-finger touchpad swipe back/forward, GTK4 dark theme sync, GNOME Keyring integration,
# Widevine DRM, and Bluetooth caBLE hybrid QR passkeys (iPhone iCloud & Android).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.browsers.chrome;

  # Evaluate from unoverlaid nixpkgs on Aurora so it fetches cleanly without rebuilding deps.
  basePkgs =
    if config.my.isAurora then
      import pkgs.path {
        system = pkgs.stdenv.hostPlatform.system;
        config.allowUnfree = true;
      }
    else
      pkgs;

  chromeBase = basePkgs.google-chrome.override {
    commandLineArgs = lib.concatStringsSep " " [
      "--ozone-platform-hint=auto"
      "--ozone-platform=wayland"
      "--enable-features=TouchpadOverscrollHistoryNavigation,AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,WaylandWindowDecorations"
      "--enable-gpu-rasterization"
      "--enable-zero-copy"
      "--ignore-gpu-blocklist"
      "--gtk-version=4"
      "--password-store=gnome-libsecret"
    ];
  };

  # Unset NIXOS_OZONE_WL for Chrome so nixpkgs's wrapper does not auto-inject
  # `--enable-wayland-ime=true` (which freezes typing inside Wayland extension popups
  # on Niri when no IME daemon is running) or duplicate `--enable-features`.
  chromePkg = pkgs.symlinkJoin {
    name = "google-chrome-${chromeBase.version}";
    paths = [ chromeBase ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for b in google-chrome google-chrome-stable; do
        rm -f "$out/bin/$b"
        makeWrapper "${chromeBase}/bin/$b" "$out/bin/$b" \
          --unset NIXOS_OZONE_WL
      done
      for f in google-chrome.desktop com.google.Chrome.desktop; do
        if [ -e "$out/share/applications/$f" ]; then
          rm -f "$out/share/applications/$f"
          substitute "${chromeBase}/share/applications/$f" "$out/share/applications/$f" \
            --replace-fail "${chromeBase}/bin/google-chrome-stable" "$out/bin/google-chrome-stable"
        fi
      done
    '';
  };
in
{
  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ chromePkg ];

    # Managed policies shared cleanly with /etc/opt/chrome/policies/managed/.
    programs.chromium = {
      enable = true;
      extraOpts = {
        MetricsReportingEnabled = lib.mkDefault false;
        DefaultBrowserSettingEnabled = lib.mkDefault false;
        PromotionalTabsEnabled = lib.mkDefault false;
        BackgroundModeEnabled = lib.mkDefault false;
        BrowserSignin = lib.mkDefault 1;
        HardwareAccelerationModeEnabled = lib.mkDefault true;
        AutofillCreditCardEnabled = lib.mkDefault false;
      };
    };
  };
}
