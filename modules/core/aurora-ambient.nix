# Apple Silicon True Tone Service (Ambient White Point).
# Reads `aop-sensors-als` color temperature directly from sysfs using a lightweight
# zero-dependency gawk daemon and drives subtle macOS-style True Tone white point
# via Noctalia's wlr-gamma-control-v1 -> Niri DRM CTM pipeline (yielding automatically
# whenever Noctalia Night Light is active).
#
# Display auto-brightness is intentionally left 100% to Aurora Silicon's native
# `aurora-display-light.service` so the two services never compete over `apple-panel-bl`.
#
# Runtime flag (controlled by the Noctalia `aurora/controls` plugin or Mod+Shift+T):
#   ~/.local/state/aurora-controls/true_tone  ("1" default / "0" disabled)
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
    ];
    text = ''
      # Locate Apple Silicon ambient color-temperature IIO sensor dynamically.
      als_dir=""
      for d in /sys/bus/iio/devices/iio:device*; do
        if [ -r "$d/name" ] && [ "$(cat "$d/name")" = "aop-sensors-als" ]; then
          als_dir="$d"
          break
        fi
      done

      if [ -z "$als_dir" ] || [ ! -r "$als_dir/in_colortemp_input" ]; then
        echo "aurora-ambient: aop-sensors-als color-temperature sensor not present; exiting cleanly."
        exit 0
      fi

      state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/aurora-controls"
      mkdir -p "$state_dir"

      exec gawk -v als_dir="$als_dir" -v state_dir="$state_dir" '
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

      function clamp(x, lo, hi) {
        if (x < lo) return lo
        if (x > hi) return hi
        return x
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
        lux_path = als_dir "/in_illuminance_input"
        ct_path  = als_dir "/in_colortemp_input"
        tt_flag  = state_dir "/true_tone"

        ct_ema = read_num(ct_path)
        if (ct_ema < 2000 || ct_ema > 10000) ct_ema = 5000.0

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
          tt_enabled = read_flag(tt_flag, 1)

          if (ct >= 2000 && ct <= 10000) {
            # Re-anchor immediately after suspend/resume; otherwise smooth gently.
            if (dt > 15) {
              ct_ema = ct
            } else if (lux < 0 || lux >= 2.0) {
              ct_ema = 0.12 * ct + 0.88 * ct_ema
            }
          }

          # Check Noctalia Night Light state every 5 ticks (~10s).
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
        noctalia msg nightlight-temperature-clear >/dev/null 2>&1 || true
        noctalia msg osd-show sun-off "True Tone Off" >/dev/null 2>&1 || true
      else
        printf '1\n' > "$state_dir/true_tone"
        noctalia msg osd-show sun "True Tone On" >/dev/null 2>&1 || true
      fi
    '';
  };

  ambientNiriBind = pkgs.writeText "ambient.kdl" ''
    // Apple Silicon True Tone shortcut (included by ~/.config/niri/config.kdl)
    binds {
        Mod+Shift+T hotkey-overlay-title="Toggle True Tone" { spawn "aurora-ambient-toggle"; }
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
      description = "Apple Silicon True Tone (Ambient White Point)";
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
