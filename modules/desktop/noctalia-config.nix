# Single-source composable Noctalia v5 configuration generator.
# Driven cleanly by `my.*` host options (notchBar, barMode, dockMode, dockPinned,
# palette, wallpaper, laptop, ambientDisplay, antigravity, gaming) with zero TOML duplication.
{
  config,
  lib,
  pkgs,
}:
let
  cfg = config.my.desktop.niriNoctalia;
  isLaptop = config.my.hardware.laptop;
  hasAmbient = config.my.ambientDisplay.enable;
  cont = config.my.continuity;
  hasConnect =
    cont.enable
    || cont.localsend.enable
    || cont.valent.enable
    || cont.tailscale.enable
    || cont.syncthing.enable
    || cont.lanMouse.enable
    || cont.airplay.enable
    || cont.androidMirror.enable
    || config.my.passkeys.bitwarden.enable;
  tomlFormat = pkgs.formats.toml { };

  wallpaperName = baseNameOf (toString cfg.wallpaper);

  effectiveDockPinned =
    if cfg.dockPinned != null then
      cfg.dockPinned
    else
      lib.optional config.programs.firefox.enable "firefox"
      ++ lib.optional config.my.browsers.chrome.enable "google-chrome"
      ++ lib.optional config.my.antigravity.enable "antigravity-hub"
      ++ lib.optional config.my.dev.zed.enable "dev.zed.Zed"
      ++ [
        "com.system76.CosmicTerm"
        "com.system76.CosmicFiles"
        "com.system76.CosmicStore"
      ]
      ++ lib.optional config.my.gaming.enable "steam";

  barEnd =
    [
      "privacy"
      "tray"
      "notifications"
    ]
    ++ lib.optional hasConnect "aurora/controls:connect"
    ++ [
      "bluetooth"
      "network"
      "volume"
    ]
    ++ lib.optional isLaptop "battery"
    ++ lib.optional cfg.notchBar "clock"
    ++ [ "session" ];
in
tomlFormat.generate "noctalia-config.toml" ({
  bar = {
    order = [ "default" ];
    default = {
      position = "top";
      thickness = if cfg.notchBar then 37 else 34;
      enabled = cfg.barMode != "hidden";
      auto_hide = false;
      smart_auto_hide = cfg.barMode == "smart";
      reserve_space = (!cfg.notchBar) && (cfg.barMode == "always");
      auto_hide_reserve_space = false;
      show_on_workspace_switch = true;
      layer = "auto";
      background_opacity = 0.94;
      border_width = 0.0;
      shadow = false;
      margin_edge = 0;
      margin_ends = 0;
      margin_opposite_edge = 0;
      radius = 0;
      radius_top_left = 0;
      radius_top_right = 0;
      radius_bottom_left = 0;
      radius_bottom_right = 0;
      padding = 10;
      widget_spacing = 8;
      font_weight = 500;
      hover_highlight = true;
      start = [
        "workspaces"
        "taskbar"
        "media"
        "cpu"
        "temp"
        "ram"
        "net_rx"
        "net_tx"
      ];
      center = lib.optional (!cfg.notchBar) "clock";
      end = barEnd;

      dead_zone = {
        click_through = false;
        actions = {
          left = "panel-toggle control-center home";
          right = "panel-toggle aurora/controls:panel";
          scroll_up = "workspace-switch prev";
          scroll_down = "workspace-switch next";
        };
      };
    };
  };

  widget = {
    workspaces = {
      type = "workspaces";
      style = "minimal";
      hide_when_empty = true;
    };
    taskbar = {
      type = "taskbar";
      only_active_workspace = true;
      show_window_title = false;
      taskbar_max_width = if cfg.notchBar then 230.0 else 420.0;
    };
    cpu = {
      type = "sysmon";
      stat = "cpu_usage";
      visualization = "graph";
      show_glyph = true;
      show_value = true;
    };
    temp = {
      type = "sysmon";
      stat = "cpu_temp";
      show_glyph = true;
    };
    ram = {
      type = "sysmon";
      stat = "ram_used";
      show_glyph = true;
    };
    net_rx = {
      type = "sysmon";
      stat = "net_rx";
      show_glyph = true;
      network_speed_compact = true;
      network_speed_decimal_places = 0;
    };
    net_tx = {
      type = "sysmon";
      stat = "net_tx";
      show_glyph = true;
      network_speed_compact = true;
      network_speed_decimal_places = 0;
    };
    privacy = {
      type = "privacy";
      hide_inactive = true;
    };
    media = {
      type = "media";
      hide_when_idle = true;
      hide_when_no_media = true;
      show_progress = true;
      max_length = if cfg.notchBar then 115.0 else 200.0;
      min_length = 0.0;
    };
    notifications = {
      type = "notifications";
      hide_when_no_unread = true;
    };
    bluetooth = {
      type = "bluetooth";
      hide_when_no_connected_device = true;
    };
    network = {
      type = "network";
      show_label = false;
    };
    volume = {
      type = "volume";
      device = "output";
      show_label = false;
    };
    battery = {
      type = "battery";
      display_mode = "graphic";
      label_content = "percent";
    };
    clock = {
      type = "clock";
      format = "{:%a %b %d  %I:%M:%S %p}";
      tooltip_format = "{:%A, %d %B %Y}";
    };
  };

  dock = {
    enabled = cfg.dockMode != "hidden";
    position = "bottom";
    layer = "top";
    auto_hide = false;
    smart_auto_hide = cfg.dockMode == "smart";
    auto_hide_reveal_delay_ms = 120;
    reserve_space = cfg.dockMode == "always";
    margin_edge = 10;
    radius = 16;
    radius_top_left = 16;
    radius_top_right = 16;
    radius_bottom_left = 16;
    radius_bottom_right = 16;
    concave_edge_corners = false;
    background_opacity = 0.92;
    border = "outline_variant";
    border_width = 1.0;
    shadow = true;
    compositor_blur = true;
    icon_size = 44;
    launcher_position = "start";
    launcher_icon = "grid-dots";
    magnification = true;
    magnification_scale = 1.35;
    show_running = true;
    show_dots = true;
    show_instance_count = true;
    pinned = effectiveDockPinned;
  };

  hot_corners = {
    enabled = true;
    delay_ms = 180;
    top_left.action = "none";
    top_right.action = "control-center";
    bottom_left.action = "none";
    bottom_right.action = "none";
  };

  idle = {
    behavior_order = [
      "lock"
      "screen-off"
      "lock-and-suspend"
    ];
    pre_action_fade_seconds = 2.0;
    behavior = {
      lock = {
        action = "lock";
        enabled = cfg.idleSleep;
        timeout = 300.0;
      };
      screen-off = {
        action = "screen_off";
        enabled = cfg.idleSleep;
        timeout = 360.0;
      };
      lock-and-suspend = {
        action = "lock_and_suspend";
        enabled = cfg.idleSleep;
        timeout = 900.0;
      };
    };
  };

  lockscreen = {
    enabled = true;
    fingerprint = true;
    lock_before_suspend = true;
    blurred_desktop = true;
    dnd = true;
  };

  notification = {
    position = "top_right";
    offset_x = 12;
    offset_y = 10;
    width = 350;
    background_opacity = 0.96;
    border = true;
    group_by_app = true;
  };

  osd = {
    position = if cfg.notchBar then "bottom_center" else "top_center";
    position_vertical = if cfg.notchBar then "bottom_center" else "top_center";
    hide_delay_ms = 1200;
  };

  shell = {
    polkit_agent = true;
    setup_wizard_enabled = false;
    time_format = "{:%I:%M:%S %p}";
    niri_overview_type_to_launch_enabled = true;
    niri_overview_close_on_launch_enabled = true;
    popup_borders = true;
    popup_shadows = true;
    greeter_sync.auto_sync = true;
    panel = {
      borders = true;
      shadow = true;
      launcher_placement = "floating";
      launcher_position = "center";
      control_center_placement = "attached";
      session_placement = "attached";
    };
    screenshot = {
      directory = "~/Pictures/Screenshots";
      copy_to_clipboard = true;
      save_to_file = true;
      freeze_screen = true;
      show_region_dimensions = true;
    };
    window_switcher = {
      style = "carousel";
      mru = true;
      show_app_icon = true;
      show_caption = true;
      show_count = true;
    };
  };

  theme = {
    mode = "dark";
    source = "custom";
    custom_palette = cfg.palette;
    terminal_colors = "standard";
    sync_color_scheme = true;
    templates = {
      enable_builtin_templates = true;
      builtin_ids = [
        "niri"
        "gtk3"
        "gtk4"
        "helix"
        "btop"
      ];
      user = {
        cosmic_palette = {
          input_path = "~/.config/noctalia/templates/cosmic/v2-palette.ron";
          output_path = "~/.config/cosmic/com.system76.CosmicTheme.Dark/v2/palette";
        };
        cosmic_background = {
          input_path = "~/.config/noctalia/templates/cosmic/v2-background.ron";
          output_path = "~/.config/cosmic/com.system76.CosmicTheme.Dark/v2/background";
        };
        cosmic_accent = {
          input_path = "~/.config/noctalia/templates/cosmic/v2-accent.ron";
          output_path = "~/.config/cosmic/com.system76.CosmicTheme.Dark/v2/accent";
        };
        cosmic_primary = {
          input_path = "~/.config/noctalia/templates/cosmic/v2-primary.ron";
          output_path = "~/.config/cosmic/com.system76.CosmicTheme.Dark/v2/primary";
        };
        cosmic_secondary = {
          input_path = "~/.config/noctalia/templates/cosmic/v2-secondary.ron";
          output_path = "~/.config/cosmic/com.system76.CosmicTheme.Dark/v2/secondary";
        };
        cosmic_term = {
          input_path = "~/.config/noctalia/templates/cosmic/term-schemes.ron";
          output_path = "~/.config/cosmic/com.system76.CosmicTerm/v1/color_schemes_dark";
        };
      }
      // lib.optionalAttrs config.my.dev.zed.enable {
        zed_theme = {
          input_path = "~/.config/noctalia/templates/zed/noctalia.json";
          output_path = "~/.config/zed/themes/noctalia.json";
        };
      };
    };
  };

  hooks = {
    started = [ "noctalia msg templates-apply" ];
  };

  wallpaper = {
    enabled = true;
    directory = "~/.config/noctalia/wallpapers";
    fill_mode = "crop";
    default.path = "~/.config/noctalia/wallpapers/${wallpaperName}";
  };

  plugins = {
    enabled = [ "aurora/controls" ];
    source = [
      {
        enabled = true;
        kind = "path";
        location = "~/.config/noctalia/plugins";
        name = "local";
      }
      {
        enabled = true;
        kind = "git";
        location = "https://github.com/noctalia-dev/official-plugins";
        name = "official";
      }
      {
        enabled = true;
        kind = "git";
        location = "https://github.com/noctalia-dev/community-plugins";
        name = "community";
      }
    ];
  };

  control_center.shortcuts = [
    { type = "wifi"; }
    { type = "bluetooth"; }
    { type = "caffeine"; }
    { type = "nightlight"; }
    { type = if hasAmbient then "aurora/controls:true_tone" else "power_profile"; }
    { type = "aurora/controls:panel_open"; }
  ];
}
// lib.optionalAttrs config.my.isAurora {
  system.monitor.cpu_temp_sensor_path = "/run/aurora-soc/temp1_input";
})
