# Modular Developer IDE & Polyglot Toolchain Profile.
# Provisions Zed Editor (pure Rust + Vulkan GPUI, live Noctalia theme sync),
# mise + nix-ld + nix-direnv (so downloaded Node/Python/Go/Bun/LSP binaries run natively
# on NixOS), and Git/Nix CLI tooling (gh, lazygit, delta, nixd, nixfmt). Zero Qt.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.dev;

  zedSettings = pkgs.writeText "zed-settings.json" (
    builtins.toJSON {
      theme = {
        mode = "dark";
        dark = "Noctalia";
        light = "One Light";
      };
      ui_font_family = "Adwaita Sans";
      ui_font_size = 14;
      buffer_font_family = "Adwaita Mono";
      buffer_font_size = 13.5;
      telemetry = {
        diagnostics = false;
        metrics = false;
      };
      auto_update = false;
      terminal = {
        font_family = "Adwaita Mono";
        font_size = 13;
      };
      languages = {
        Nix = {
          language_servers = [ "nixd" ];
          formatter = {
            external = {
              command = "nixfmt";
            };
          };
        };
      };
    }
  );
in
{
  config = lib.mkMerge [
    # --- 1. Zed Editor (Pure Rust + Vulkan/GPUI, 120 Hz Wayland, Zero Qt) ---
    (lib.mkIf cfg.zed.enable {
      environment.systemPackages = [ pkgs.zed-editor ];

      programs.bash.interactiveShellInit = ''
        alias zed='zeditor'
      '';

      systemd.user.tmpfiles.users = lib.genAttrs config.my.users (_: {
        rules = [
          "d %h/.config/zed 0755 - - -"
          "d %h/.config/zed/themes 0755 - - -"
          "C %h/.config/zed/settings.json 0644 - - - ${zedSettings}"
          "d %h/.config/noctalia/templates/zed 0755 - - -"
          "L+ %h/.config/noctalia/templates/zed/noctalia.json - - - - ${../../dotfiles/noctalia/templates/zed/noctalia.json}"
        ];
      });
    })

    # --- 2. mise + nix-ld + nix-direnv (Polyglot Runtimes Native on NixOS) ---
    (lib.mkIf cfg.mise.enable {
      environment.systemPackages = [ pkgs.mise ];

      # Enable nix-ld so pre-built toolchains downloaded by `mise` (Node, Python, Go, Bun,
      # UV, Zed language servers) execute seamlessly on NixOS without linker errors.
      programs.nix-ld = {
        enable = true;
        libraries = with pkgs; [
          stdenv.cc.cc
          zlib
          zstd
          openssl
          curl
          expat
          libffi
          sqlite
          icu
          ncurses
          glib
          xz
          bzip2
          libxml2
        ];
      };

      # Seamless per-project devShells & .envrc integration
      programs.direnv = {
        enable = true;
        nix-direnv.enable = true;
      };

      programs.bash.interactiveShellInit = ''
        if command -v mise >/dev/null 2>&1; then
          eval "$(mise activate bash)"
        fi
      '';
    })

    # --- 3. Git, GitHub CLI & Nix Language Tooling ---
    (lib.mkIf cfg.tools.enable {
      environment.systemPackages = with pkgs; [
        gh
        lazygit
        delta
        nixd
        nixfmt
      ];

      programs.git.config = {
        core.pager = lib.mkDefault "delta";
        interactive.diffFilter = lib.mkDefault "delta --color-only";
        delta = {
          navigate = lib.mkDefault true;
          dark = lib.mkDefault true;
          line-numbers = lib.mkDefault true;
        };
        merge.conflictstyle = lib.mkDefault "zdiff3";
      };
    })
  ];
}
