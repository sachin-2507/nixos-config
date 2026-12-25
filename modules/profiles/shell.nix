# Modern Pure-Rust/Go Terminal Ergonomics & Cross-Device Synced Shell History.
# Zero GTK, zero Qt; wired declaratively into bash for every user in `my.users`.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.shell.modern;

  starshipConfig = pkgs.writeText "starship.toml" ''
    # Obsidian + Sapphire minimal prompt matching Noctalia v5
    add_newline = false
    format = "$directory$git_branch$git_status$nix_shell$cmd_duration$character"

    [character]
    success_symbol = "[❯](bold #8ab4f8)"
    error_symbol = "[❯](bold #f87171)"

    [directory]
    style = "bold #8ab4f8"
    truncation_length = 3
    truncation_symbol = "…/"

    [git_branch]
    format = " [$symbol$branch]($style)"
    symbol = " "
    style = "bold #c4b5fd"

    [git_status]
    format = "([$all_status$ahead_behind]($style) )"
    style = "#fbbf24"

    [nix_shell]
    format = " [❄ $name]($style)"
    style = "#67e8f9"

    [cmd_duration]
    min_time = 2000
    format = " [$duration]($style)"
    style = "#94a3b8"
  '';

  atuinConfig = pkgs.writeText "atuin-config.toml" ''
    # Encrypted cross-device shell history (`atuin register` or `atuin login` to sync)
    auto_sync = true
    sync_frequency = "5m"
    search_mode = "fuzzy"
    filter_mode = "global"
    filter_mode_shell_up_key_binding = "directory"
    style = "compact"
    inline_height = 18
    show_preview = true
    enter_accept = true
  '';
in
{
  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      starship
      atuin
      zoxide
      fzf
      ripgrep
      fd
      eza
      bat
      mosh
      onefetch
      dysk
      dust
    ];

    programs.bash.interactiveShellInit = ''
      # Modern Rust shell integrations (guarded so non-interactive subshells stay clean)
      if command -v starship >/dev/null 2>&1; then
        eval "$(starship init bash)"
      fi
      if command -v zoxide >/dev/null 2>&1; then
        eval "$(zoxide init bash)"
      fi
      if command -v atuin >/dev/null 2>&1; then
        eval "$(atuin init bash)"
      fi
      if command -v fzf >/dev/null 2>&1; then
        eval "$(fzf --bash)"
      fi

      alias ls='eza --icons=auto --group-directories-first'
      alias ll='eza -la --icons=auto --group-directories-first --git'
      alias lt='eza --tree --level=2 --icons=auto'
      alias cat='bat --paging=never --style=plain'
    '';

    systemd.user.tmpfiles.users = lib.genAttrs config.my.users (_: {
      rules = [
        "d %h/.config 0755 - - -"
        "L+ %h/.config/starship.toml - - - - ${starshipConfig}"
        "d %h/.config/atuin 0755 - - -"
        "C %h/.config/atuin/config.toml 0644 - - - ${atuinConfig}"
      ];
    });
  };
}
