# Apple Silicon True Tone Service (Ambient White Point).
# Reads `aop-sensors-als` color temperature directly from sysfs in a zero-fork pure-Bash
# daemon (no periodic `sleep`/`gawk`/`noctalia msg` subprocess churn) and drives subtle
# macOS-style True Tone white point via Noctalia's wlr-gamma-control-v1 -> Niri DRM CTM
# pipeline (yielding automatically whenever Noctalia Night Light is active).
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
      pkgs.noctalia
    ];
    text = ''
      # Locate Apple Silicon ambient color-temperature IIO sensor dynamically.
      als_dir=""
      for d in /sys/bus/iio/devices/iio:device*; do
        if [ -r "$d/name" ]; then
          IFS= read -r dev_name < "$d/name" || dev_name=""
          if [ "$dev_name" = "aop-sensors-als" ]; then
            als_dir="$d"
            break
          fi
        fi
      done

      if [ -z "$als_dir" ] || [ ! -r "$als_dir/in_colortemp_input" ]; then
        echo "aurora-ambient: aop-sensors-als color-temperature sensor not present; exiting cleanly."
        exit 0
      fi

      state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/aurora-controls"
      mkdir -p "$state_dir"

      # Zero-fork sleep channel: `read -t 4 -u 3` sleeps inside Bash without spawning
      # `sleep`, and `aurora-ambient-toggle` can write a byte to wake the loop immediately.
      wake_fifo="''${XDG_RUNTIME_DIR:-/tmp}/aurora-ambient.wake"
      rm -f "$wake_fifo"
      mkfifo -m 600 "$wake_fifo"
      exec 3<>"$wake_fifo"
      trap 'exec 3>&-; rm -f "$wake_fifo"' EXIT

      lux_path="$als_dir/in_illuminance_input"
      ct_path="$als_dir/in_colortemp_input"
      tt_flag="$state_dir/true_tone"
      noctalia_state="''${XDG_STATE_HOME:-$HOME/.local/state}/noctalia/settings.toml"
      noctalia_cfg="''${XDG_CONFIG_HOME:-$HOME/.config}/noctalia/config.toml"

      read_int() {
        local path="$1" fallback="$2" raw="" int_part=""
        if [ -r "$path" ]; then
          IFS= read -r raw < "$path" || true
          raw="''${raw//[[:space:]]/}"
          int_part="''${raw%%.*}"
          if [[ "$int_part" =~ ^-?[0-9]+$ ]]; then
            REPLY="$int_part"
            return 0
          fi
        fi
        REPLY="$fallback"
      }

      read_flag() {
        local path="$1" fallback="$2" raw=""
        if [ -r "$path" ]; then
          IFS= read -r raw < "$path" || true
          raw="''${raw//[[:space:]]/}"
          case "$raw" in
            0|false) REPLY=0; return 0 ;;
            1|true)  REPLY=1; return 0 ;;
          esac
        fi
        REPLY="$fallback"
      }

      # Pure-Bash check of Noctalia's [nightlight] section without spawning `noctalia msg`.
      check_nightlight_file() {
        local file="$1" in_sec=0 line=""
        [ -r "$file" ] || return 1
        while IFS= read -r line || [ -n "$line" ]; do
          line="''${line%%#*}"
          line="''${line#"''${line%%[![:space:]]*}"}"
          line="''${line%"''${line##*[![:space:]]}"}"
          case "$line" in
            "[nightlight]") in_sec=1 ;;
            "["*"]")        in_sec=0 ;;
            *)
              if (( in_sec )); then
                case "$line" in
                  "force = true"|"force=true"|"enabled = true"|"enabled=true")
                    return 0
                    ;;
                esac
              fi
              ;;
          esac
        done < "$file"
        return 1
      }

      nightlight_active() {
        check_nightlight_file "$noctalia_state" || check_nightlight_file "$noctalia_cfg"
      }

      read_int "$ct_path" 5000
      ct_ema="$REPLY"
      if (( ct_ema < 2000 || ct_ema > 10000 )); then
        ct_ema=5000
      fi

      last_k=-1
      tt_cleared=0
      printf -v prev_time '%(%s)T' -1

      while true; do
        printf -v now '%(%s)T' -1
        dt=$(( now - prev_time ))
        prev_time="$now"

        read_int "$lux_path" -1
        lux="$REPLY"
        read_int "$ct_path" -1
        ct="$REPLY"
        read_flag "$tt_flag" 1
        tt_enabled="$REPLY"

        if (( ct >= 2000 && ct <= 10000 )); then
          # Re-anchor immediately after suspend/resume; otherwise smooth gently.
          if (( dt > 15 )); then
            ct_ema="$ct"
          elif (( lux < 0 || lux >= 2 )); then
            ct_ema=$(( (12 * ct + 88 * ct_ema + 50) / 100 ))
          fi
        fi

        if (( ! tt_enabled )) || nightlight_active; then
          if (( ! tt_cleared )); then
            noctalia msg nightlight-temperature-clear >/dev/null 2>&1 || true
            tt_cleared=1
            last_k=-1
          fi
        else
          tt_cleared=0
          # Subtle macOS True Tone white point: 5400K (warm indoor) -> 6500K (daylight).
          clamped="$ct_ema"
          if (( clamped < 2500 )); then clamped=2500; fi
          if (( clamped > 6500 )); then clamped=6500; fi
          raw_k=$(( 5400 + ((clamped - 2500) * 1100) / 4000 ))
          tt_k=$(( ((raw_k + 25) / 50) * 50 ))
          diff=$(( tt_k - last_k ))
          if (( diff < 0 )); then diff=$(( -diff )); fi
          if (( last_k < 0 || diff >= 100 )); then
            noctalia msg nightlight-temperature-set "$tt_k" >/dev/null 2>&1 || true
            last_k="$tt_k"
          fi
        fi

        # Zero-fork 4-second wait (wakes immediately if signaled via wake_fifo).
        IFS= read -r -t 4 -u 3 || true
      done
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
      wake_fifo="''${XDG_RUNTIME_DIR:-/tmp}/aurora-ambient.wake"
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
      # Wake the daemon immediately if running (bounded so it can never hang).
      if [ -p "$wake_fifo" ]; then
        timeout 0.2 tee "$wake_fifo" <<< "" >/dev/null 2>&1 || true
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
