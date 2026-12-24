# Apple Silicon Ambient Display Service (macOS-style Auto-Brightness + True Tone).
# Reads `aop-sensors-als` lux & color temperature directly from sysfs using a single
# zero-dependency gawk daemon, adjusts backlight silently via systemd-logind D-Bus
# (respecting manual F1/F2 overrides with adaptive decay), and drives True Tone via
# Noctalia's wlr-gamma-control-v1 -> Niri DRM CTM pipeline.
#
# Runtime flags (controlled by the Noctalia `aurora/controls` plugin or CLI):
#   ~/.local/state/aurora-controls/auto_brightness  ("1" default / "0" disabled)
#   ~/.local/state/aurora-controls/true_tone        ("1" default / "0" disabled)
#   ~/.local/state/aurora-controls/reset_offset     (presence triggers offset reset)
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.ambientDisplay;

  auroraAmbient = pkgs.writeShellApplication {
    name = "aurora-ambient";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
      pkgs.noctalia
      pkgs.systemd
    ];
    text = ''
      # Locate Apple Silicon ambient light + color temperature IIO sensor dynamically.
      als_dir=""
      for d in /sys/bus/iio/devices/iio:device*; do
        if [ -r "$d/name" ] && [ "$(cat "$d/name")" = "aop-sensors-als" ]; then
          als_dir="$d"
          break
        fi
      done

      bl_dir="/sys/class/backlight/apple-panel-bl"
      if [ -z "$als_dir" ] || [ ! -d "$bl_dir" ]; then
        echo "aurora-ambient: aop-sensors-als or apple-panel-bl not present; exiting cleanly."
        exit 0
      fi

      state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/aurora-controls"
      mkdir -p "$state_dir"

      exec gawk -v als_dir="$als_dir" -v bl_dir="$bl_dir" -v state_dir="$state_dir" '
      function read_num(path,    v, ok) {
        ok = (getline v < path)
        close(path)
        if (ok <= 0) return -1
        return v + 0
      }

      function read_flag(path, default_val,    v, ok) {
        ok = (getline v < path)
        close(path)
        if (ok <= 0) return default_val
        gsub(/[[:space:]]/, "", v)
        if (v == "0" || v == "false") return 0
        if (v == "1" || v == "true") return 1
        return default_val
      }

      function file_exists(path,    v, ok) {
        ok = (getline v < path)
        close(path)
        return (ok >= 0)
      }

      function clamp(x, lo, hi) {
        if (x < lo) return lo
        if (x > hi) return hi
        return x
      }

      function base_brightness(lux, max_b,    b) {
        if (lux < 0) lux = 0
        # Calibrated for Apple Liquid Retina XDR (0..600):
        # ~24 dark, ~160 dim room, ~220-250 indoor desk, ~340 sunny window, ~560-600 outdoor.
        b = 24.0 + 42.0 * log(lux + 1.0)
        if (lux > 1000.0) {
          b += 180.0 * (1.0 - exp(-(lux - 1000.0) / 6000.0))
        }
        b = b * (max_b / 600.0)
        return clamp(b, int(max_b * 0.04), max_b)
      }

      function set_bl(val) {
        system("busctl call org.freedesktop.login1 /org/freedesktop/login1/session/auto " \
               "org.freedesktop.login1.Session SetBrightness ssu backlight apple-panel-bl " int(val) " >/dev/null 2>&1")
      }

      function check_nightlight_active(    cmd, f, e) {
        cmd = "noctalia msg config-get nightlight.force 2>/dev/null"
        cmd | getline f
        close(cmd)
        gsub(/[[:space:]]/, "", f)
        if (f == "true") return 1

        cmd = "noctalia msg config-get nightlight.enabled 2>/dev/null"
        cmd | getline e
        close(cmd)
        gsub(/[[:space:]]/, "", e)
        if (e == "true") return 1
        return 0
      }

      BEGIN {
        max_b = read_num(bl_dir "/max_brightness")
        if (max_b <= 0) exit 0

        lux_path   = als_dir "/in_illuminance_input"
        ct_path    = als_dir "/in_colortemp_input"
        bl_path    = bl_dir "/actual_brightness"
        ab_flag    = state_dir "/auto_brightness"
        tt_flag    = state_dir "/true_tone"
        reset_flag = state_dir "/reset_offset"

        lux_ema = read_num(lux_path)
        if (lux_ema < 0) lux_ema = 100.0
        ct_ema = read_num(ct_path)
        if (ct_ema < 2000 || ct_ema > 10000) ct_ema = 5000.0

        cur_b = read_num(bl_path)
        if (cur_b < 0) cur_b = base_brightness(lux_ema, max_b)

        # Start gently from current brightness as initial offset so startup never jolts the screen.
        manual_offset = cur_b - base_brightness(lux_ema, max_b)
        anchor_lux = (lux_ema > 1.0 ? lux_ema : 1.0)
        last_written = cur_b
        last_k = -1
        tt_cleared = 0
        nl_tick = 0
        prev_time = systime()

        while (1) {
          now = systime()
          dt = now - prev_time
          prev_time = now

          lux = read_num(lux_path)
          ct  = read_num(ct_path)
          actual = read_num(bl_path)

          ab_enabled = read_flag(ab_flag, 1)
          tt_enabled = read_flag(tt_flag, 1)

          if (lux >= 0 && actual >= 0) {
            # Reset manual offset cleanly after suspend/resume or explicit plugin reset.
            if (dt > 15 || file_exists(reset_flag)) {
              if (file_exists(reset_flag)) system("rm -f \"" reset_flag "\"")
              lux_ema = lux
              if (ct >= 2000 && ct <= 10000) ct_ema = ct
              manual_offset = 0.0
              anchor_lux = (lux_ema > 1.0 ? lux_ema : 1.0)
              last_written = actual
            } else {
              lux_ema = 0.25 * lux + 0.75 * lux_ema
              if (lux >= 2.0 && ct >= 2000 && ct <= 10000) {
                ct_ema = 0.12 * ct + 0.88 * ct_ema
              }
            }

            if (ab_enabled) {
              base = base_brightness(lux_ema, max_b)

              # Detect manual F1/F2 or slider adjustment (macOS adaptive offset model).
              if (last_written >= 0 && ((actual - last_written) >= 5 || (last_written - actual) >= 5)) {
                manual_offset = actual - base
                anchor_lux = (lux_ema > 1.0 ? lux_ema : 1.0)
                last_written = actual
              } else if (manual_offset != 0.0) {
                # Decay offset faster when ambient lighting shifts significantly (>2x change),
                # and gently over ~30-45 min in steady lighting.
                if (lux_ema > anchor_lux * 2.0 || lux_ema < anchor_lux * 0.5) {
                  manual_offset *= 0.85
                } else {
                  manual_offset *= 0.9992
                }
                if (manual_offset > -1.5 && manual_offset < 1.5) manual_offset = 0.0
              }

              target = int(clamp(base + manual_offset, int(max_b * 0.04), max_b) + 0.5)
              diff = target - actual
              if (diff >= 8 || diff <= -8) {
                steps = 4
                for (s = 1; s <= steps; s++) {
                  v = int(actual + (diff * s) / steps + 0.5)
                  set_bl(v)
                  last_written = v
                  if (s < steps) system("sleep 0.06")
                }
              }
            } else {
              # While Auto-Brightness is paused, track actual so re-enabling starts smoothly.
              last_written = actual
              manual_offset = 0.0
            }
          }

          # True Tone: check Noctalia Night Light state every 5 ticks (~10s).
          if (nl_tick <= 0) {
            nl_active = check_nightlight_active()
            nl_tick = 5
          } else {
            nl_tick--
          }

          if (!tt_enabled || nl_active) {
            if (!tt_cleared) {
              system("noctalia msg nightlight-temperature-clear >/dev/null 2>&1")
              tt_cleared = 1
              last_k = -1
            }
          } else {
            tt_cleared = 0
            # Subtle macOS True Tone white point: 5400K (warm indoor) -> 6500K (daylight).
            frac = clamp((ct_ema - 2500.0) / 4000.0, 0.0, 1.0)
            tt_k = int((5400.0 + frac * 1100.0) / 50.0 + 0.5) * 50
            if (last_k < 0 || (tt_k - last_k) >= 100 || (last_k - tt_k) >= 100) {
              system("noctalia msg nightlight-temperature-set " tt_k " >/dev/null 2>&1")
              last_k = tt_k
            }
          }

          system("sleep 2")
        }
      }
      '
    '';
  };

  auroraAmbientToggle = pkgs.writeShellApplication {
    name = "aurora-ambient-toggle";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.noctalia
    ];
    text = ''
      state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/aurora-controls"
      mkdir -p "$state_dir"
      cur="1"
      if [ -r "$state_dir/true_tone" ] && [ "$(tr -d '[:space:]' < "$state_dir/true_tone")" = "0" ]; then
        cur="0"
      fi
      if [ "$cur" = "1" ]; then
        printf '0\n' > "$state_dir/true_tone"
        printf '0\n' > "$state_dir/auto_brightness"
        noctalia msg nightlight-temperature-clear >/dev/null 2>&1 || true
        noctalia msg osd-show sun-off "True Tone & Auto-Brightness Off" >/dev/null 2>&1 || true
      else
        printf '1\n' > "$state_dir/true_tone"
        printf '1\n' > "$state_dir/auto_brightness"
        noctalia msg osd-show sun "True Tone & Auto-Brightness On" >/dev/null 2>&1 || true
      fi
    '';
  };
  ambientNiriBind = pkgs.writeText "ambient.kdl" ''
    // Apple Silicon ambient display shortcut (included by ~/.config/niri/config.kdl)
    binds {
        Mod+Shift+T hotkey-overlay-title="Toggle True Tone & Auto-Brightness" { spawn "aurora-ambient-toggle"; }
    }
  '';
in
{
  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      auroraAmbient
      auroraAmbientToggle
    ];

    systemd.user.tmpfiles.users = lib.mkIf config.my.desktop.niriNoctalia.enable (
      lib.genAttrs config.my.users (_: {
        rules = [
          "d %h/.config/niri 0755 - - -"
          "L+ %h/.config/niri/ambient.kdl - - - - ${ambientNiriBind}"
        ];
      })
    );

    systemd.user.services.aurora-ambient = {
      description = "Apple Silicon Ambient Auto-Brightness & True Tone";
      partOf = [ "graphical-session.target" ];
      after = [
        "graphical-session.target"
        "noctalia.service"
      ];
      wantedBy = [ "graphical-session.target" ];
      serviceConfig = {
        ExecStart = "${auroraAmbient}/bin/aurora-ambient";
        ExecStopPost = "-${pkgs.noctalia}/bin/noctalia msg nightlight-temperature-clear";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
