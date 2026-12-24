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

  chromePkg = basePkgs.google-chrome.override {
    commandLineArgs = lib.concatStringsSep " " [
      "--ozone-platform-hint=auto"
      "--ozone-platform=wayland"
      "--enable-wayland-ime"
      "--enable-features=TouchpadOverscrollHistoryNavigation,AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,WaylandWindowDecorations"
      "--enable-gpu-rasterization"
      "--enable-zero-copy"
      "--ignore-gpu-blocklist"
      "--gtk-version=4"
      "--password-store=gnome-libsecret"
    ];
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
