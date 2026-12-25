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

  # Build per-user tmpfiles rules for declarative Git identity, SSH signing & public key.
  # Private keys stay encrypted in Bitwarden; only public keys & Git config live in the store.
  mkUserGitRules =
    username: gitCfg:
    let
      effectiveSigningKey =
        if gitCfg.signingKey != null then
          gitCfg.signingKey
        else if gitCfg.signingFormat == "ssh" && gitCfg.sshPublicKey != null then
          "~/.ssh/id_ed25519.pub"
        else
          null;

      hasUserGitConfig =
        gitCfg.userName != null || gitCfg.userEmail != null || effectiveSigningKey != null;

      userGitConfig = pkgs.writeText "git-config-${username}" (
        lib.optionalString hasUserGitConfig (
          "[user]\n"
          + lib.optionalString (gitCfg.userName != null) "\tname = ${gitCfg.userName}\n"
          + lib.optionalString (gitCfg.userEmail != null) "\temail = ${gitCfg.userEmail}\n"
          + lib.optionalString (effectiveSigningKey != null) "\tsigningkey = ${effectiveSigningKey}\n"
        )
        + lib.optionalString (effectiveSigningKey != null) (
          "\n[gpg]\n"
          + "\tformat = ${gitCfg.signingFormat}\n"
          + lib.optionalString
            (gitCfg.signingFormat == "ssh" && gitCfg.sshPublicKey != null && gitCfg.userEmail != null)
            ("\n[gpg \"ssh\"]\n" + "\tallowedSignersFile = ~/.ssh/allowed_signers\n")
          + lib.optionalString gitCfg.signCommits "\n[commit]\n\tgpgsign = true\n\n[tag]\n\tgpgsign = true\n"
        )
      );

      sshPublicKeyFile = pkgs.writeText "id_ed25519-${username}.pub" "${gitCfg.sshPublicKey}\n";
      allowedSignersFile = pkgs.writeText "allowed_signers-${username}" "${gitCfg.userEmail} ${gitCfg.sshPublicKey}\n";
    in
    lib.optionals hasUserGitConfig [
      "d %h/.config/git 0755 - - -"
      "L+ %h/.config/git/config - - - - ${userGitConfig}"
    ]
    ++ lib.optionals (gitCfg.sshPublicKey != null) (
      [
        "d %h/.ssh 0700 - - -"
        "L+ %h/.ssh/id_ed25519.pub - - - - ${sshPublicKeyFile}"
      ]
      ++ lib.optional (gitCfg.userEmail != null)
        "L+ %h/.ssh/allowed_signers - - - - ${allowedSignersFile}"
    );

  activeUserGit = lib.filterAttrs (u: _: builtins.elem u config.my.users) config.my.userGit;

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

    # --- 4. GnuPG & Wayland/GCR4 Pinentry (Zero Qt, Zero GTK2) ---
    # SSH auth stays strictly with Bitwarden's SSH agent (enableSSHSupport = false).
    (lib.mkIf cfg.gpg.enable {
      environment.systemPackages = [ pkgs.gnupg ];
      programs.gnupg.agent = {
        enable = true;
        enableSSHSupport = false;
        pinentryPackage = pkgs.pinentry-gnome3;
      };
    })

    # --- 5. Declarative Multi-User Git Identity, SSH Signing & Public Keys ---
    # Each user in `my.userGit.<username>` gets isolated ~/.config/git/config & ~/.ssh/*.pub.
    (lib.mkIf (activeUserGit != { }) {
      systemd.user.tmpfiles.users = lib.mapAttrs (username: gitCfg: {
        rules = mkUserGitRules username gitCfg;
      }) activeUserGit;
    })
  ];
}
