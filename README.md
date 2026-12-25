# NixOS Configuration — Pure-Wayland Zero-Qt Multi-Host Flake

A modular, multi-host, multi-user, multi-architecture NixOS flake designed for **Aurora Silicon NixOS** (Apple Silicon Macs, `aarch64-linux`) and standard Linux machines (`x86_64-linux` / `aarch64-linux`).

Built around a cohesive, **zero-Qt, pure-Wayland desktop** (**Niri** + **Noctalia v5** + **COSMIC Rust apps**) with unified dynamic theming (**Obsidian** palette syncing live across Shell, Login Greeter, Niri, COSMIC apps & terminal, Zed, GTK3/4, Helix, and `btop`), a native **System & Connect Hub** Luau panel (Auto-Brightness, True Tone, ProMotion / Refresh Rate, Hardware Privacy Indicator, Top Bar, Bottom Dock, Lid Close, Idle Sleep, Boot macOS Next, plus Continuity toggles), and full Bazzite-style ergonomics (`ujust`, rootless Podman/Distrobox, declarative Flathub/Flatpak sync, native Steam/GameMode/Gamescope gaming)—without Home Manager or external flake bloat.

---

## Highlights

- **Pure-Wayland, Zero-Qt, Cohesive Desktop:**
  - **Compositor:** [Niri](https://github.com/niri-wm/niri) (`26.04` + automatic upstream `#4629` DRM `CTM` Night Light patch on Apple Silicon) — scrollable tiling with 1:1 trackpad gestures, ProMotion VRR (with automatic on-demand VRR rules for `mpv`, `gamescope`, and Steam games), HiDPI, per-output notch struts on MacBooks, smart per-app widths, floating COSMIC file dialogs, and on-demand `xwayland-satellite`.
  - **Shell & Login:** [Noctalia v5](https://noctalia.dev/) (pure C++/Cairo/Wayland) + `noctalia-greeter` on `greetd` — composable config generated directly from `my.*` options (37px notch-blending bar on MacBooks or 34px centered-clock bar on standard monitors, icons-only active-workspace taskbar, iStat-style live CPU sparkline / SoC temp / RAM / network speed telemetry, smart auto-hide bottom dock with app launcher & auto-filtered pinned apps, Touch ID + blurred-desktop lockscreen, auto-synced greeter, automatic timezone, native polkit agent, MRU carousel window switcher).
  - **Native System & Connect Hub (`aurora/controls`):** Hardware-adaptive 2-tab Noctalia v5 Luau panel (`System` | `Connect`) + subtle top-bar **Connect** indicator widget. **System** (`Mod+Shift+M` / right-click notch) controls Auto-Brightness (+ Reset), zero-fork True Tone, **Refresh Rate / ProMotion** (`120 Hz` / `ProMotion` VRR / `60 Hz` via `display-refresh`), Hardware Privacy Indicator, Top Bar, Bottom Dock, Lid Close (`Caffeine Guard` / `Always Suspend` / `Stay Awake`), Idle Sleep, and Boot macOS Next. **Connect** (`Mod+Shift+K` / top-bar indicator) gives 1-click toggles & launchers for Tailscale, AirPlay Receiver (`UxPlay`), Syncthing, Universal Control (`lan-mouse`), LocalSend, Valent, Android Mirror (`scrcpy`), and Bitwarden.
  - **Passkeys, Chrome, Git SSH Signing & Continuity:** Official **Google Chrome** (`aarch64-linux` + `x86_64-linux` native Wayland HiDPI, VA-API, 2-finger macOS swipe, Bluetooth caBLE QR passkeys), **Bitwarden** (Desktop Touch ID/Polkit unlock + SSH Agent `IdentityAgent` + `rbw` + auto-installed Firefox & Chrome extensions), Secure Enclave Touch ID FIDO2 (`aurora.fido`), multi-user declarative Git SSH commit signing (`my.userGit.<user>`) + `gnupg`/`pinentry-gnome3`, **LocalSend** (AirDrop), **Valent** (zero-Qt KDE Connect for Android/iOS), **Tailscale** (zero-sudo UI toggle + Taildrop), **Syncthing**, **lan-mouse** (Universal Control), **UxPlay** (AirPlay 2 receiver), **scrcpy** (Android mirroring), **usbmuxd/ifuse/gvfs** (USB-C iPhone files in COSMIC Files), **rclone**, and a pure-Rust modern shell (**starship**, **atuin** synced history, **zoxide**, **fzf**, **rg**, **fd**, **eza**, **bat**, **mosh**).
  - **Unified Live Theme Engine:** Custom **Obsidian** palette (`#111114` surface + `#8ab4f8` sapphire accent) + 3 curated dark wallpapers (`obsidian.jpg`, `sapphire-silk.jpg`, `midnight-titanium.jpg`) synced live across **Niri**, **COSMIC UI & Terminal**, **Zed**, **GTK3/GTK4 (`adw-gtk3`)**, **Helix**, **btop**, and **Noctalia Greeter**.
  - **Core Apps, Screen Recording & Native File Picker:** Pure Rust/Iced COSMIC apps (`cosmic-term`, `cosmic-files` with declarative right-click sharing & dev `context_actions`, `cosmic-edit`, `cosmic-store` — 100% cached from `cache.nixos.org`) plus `xdg-desktop-portal-cosmic` (`FileChooser = cosmic`) so every app uses the floating Obsidian COSMIC file picker, alongside native Wayland `imv`, `mpv` (AVD VA-API on Apple Silicon, `auto-safe` on Linux), **Kooha** PipeWire screen recorder (`Mod+Shift+6`), and `helix`.
- **Truly Modular Across Macs & Linux PCs:**
  - **Aurora Silicon Macs:** Preserves `sudo aurora-update`, GRUB/Stage 2 trial updates, binary caches, Apple Silicon kernel, Mesa/Vulkan, AVD VA-API, `speakerguardd-v2`, Touch ID/SEP, and `aurora-flatpak-gl`.
  - **Standard Linux (`x86_64-linux` / `aarch64-linux`):** `modules/core/workstation.nix` automatically wires PipeWire, NetworkManager, Bluetooth, `hardware.graphics`, Firefox, `power-profiles-daemon`, `zramSwap`, `printing`, `udisks2`, and `fwupd` with `lib.mkDefault` so any Linux laptop or desktop boots fully functional out of the box.
- **Zero Manual Copy on Fresh Machines:** Packages, services, `ujust` (stored cleanly at `~/.config/just/justfile`, zero `~/` clutter), browser policies, Bitwarden safe defaults + SSH Agent, XDG MIME defaults, dotfiles, plugins, templates, wallpaper, and Flathub/Flatpaks are provisioned automatically on `nixos-rebuild switch`—with a single `ujust onboard` walkthrough for one-time logins.

---

## Repository Structure

```text
nixos-config/
├── flake.nix                      # Entry point with mkAuroraHost & mkLinuxHost helpers
├── flake.lock                     # Single pinned lockfile (Aurora + nixpkgs)
├── hosts/
│   ├── macbook-pro-m5/            # 14-inch MacBook Pro M5 (Mac17,2 / J704)
│   │   ├── machine.nix            # Hardware UUIDs from Aurora installer
│   │   ├── default.nix            # Feature toggles (my.*)
│   │   └── niri.kdl               # Per-host output (eDP-1 3024x1964@120 VRR + 37px notch strut)
│   └── examples/                  # Ready-to-copy host templates
│       ├── aurora-mac-mini/       # Apple Silicon desktop (no notch, no lid/ALS)
│       ├── linux-laptop/          # Standard x86_64/ARM64 Linux laptop
│       └── linux-desktop/         # Standard x86_64 Linux desktop PC + example niri.kdl
├── users/
│   ├── iitzrohan.nix              # User account, groups, rootless subuid/subgid
│   └── example.nix                # Ready-to-copy user template
├── modules/
│   ├── options.nix                # Central `my.*` option declarations
│   ├── core/
│   │   ├── common.nix             # Base CLI, fonts, SSD journald, timezone, logind, nh, ujust (~/.config/just/justfile)
│   │   ├── workstation.nix        # Cross-platform desktop plumbing (PipeWire, NM, BT, Firefox policies, zram)
│   │   ├── aurora.nix             # Aurora minimal profile, aurora.update.flake, cec=false, Secure Enclave FIDO2, SoC temp
│   │   ├── aurora-ambient.nix     # Zero-fork Apple Silicon True Tone (CTM) + ambient.kdl (native brightness via Aurora)
│   │   └── flatpak.nix            # Declarative Flathub remote + Flatpak app sync
│   ├── desktop/
│   │   ├── niri-noctalia.nix      # Niri + Noctalia v5 + Greeter + COSMIC apps/portal + Kooha + display-refresh + lid guard
│   │   ├── noctalia-config.nix    # Single-source composable Noctalia TOML generator (with iStat bar telemetry)
│   │   └── niri-v26.04-apple-ctm.patch # Backport of niri#4629 CTM fallback for appledrm
│   └── profiles/
│       ├── chrome.nix             # Official Google Chrome (Wayland HiDPI, VA-API, 2-finger swipe, caBLE)
│       ├── passkeys.nix           # FIDO2 udev + Bitwarden Desktop/CLI + SSH IdentityAgent + auto browser extensions
│       ├── continuity.nix         # LocalSend, Valent, Tailscale, Syncthing, lan-mouse, UxPlay, scrcpy, iOS USB, rclone
│       ├── shell.nix              # starship, atuin synced history, zoxide, fzf, rg, fd, eza, bat, mosh
│       ├── dev.nix                # Zed (live Noctalia theme), mise + nix-ld, direnv, gh, lazygit, delta, gnupg, userGit
│       ├── antigravity.nix        # Arch-aware Google Antigravity App + Wayland HiDPI
│       ├── gaming.nix             # Arch-aware Steam (LAN/Remote Play) + GameMode (auto group) + Gamescope (CAP_SYS_NICE) + MangoHud
│       └── containers.nix         # Rootless Podman (Docker compat) + Distrobox + podman-tui
└── dotfiles/
    ├── niri/config.kdl            # Shared Niri config (includes host.kdl, ambient.kdl, noctalia.kdl, local.kdl)
    ├── noctalia/
    │   ├── palettes/Obsidian.json # Neutral Obsidian dark + light Material 3 palette
    │   ├── wallpapers/            # Curated studio dark wallpapers (obsidian, sapphire-silk, midnight-titanium)
    │   ├── plugins/controls/      # Native Luau `aurora/controls` System & Connect Hub plugin
    │   └── templates/             # Live Noctalia user templates for COSMIC UI/Term & Zed Editor
    ├── cosmic/                    # Fonts, compact tiling headerbars, borderless COSMIC Term defaults
    ├── fastfetch/config.jsonc     # Obsidian/Sapphire fastfetch layout (`neofetch` alias)
    ├── helix/config.toml          # Writable seed config (uses Noctalia live theme)
    ├── btop/btop.conf             # Writable seed config (uses Noctalia live theme)
    └── xdg/                       # Declarative default applications & launcher cleanup
```

---

## Modular Host Options (`my.*`)

Every host declares only the features it wants inside `hosts/<name>/default.nix`:

| Option | Type / Default | Purpose |
| :--- | :--- | :--- |
| `my.hardware.laptop` | `bool` (`false`) | Enables laptop lid `logind` rules, battery bar widget, and 3-mode **Lid Close** guard |
| `my.hardware.powerKey` | `"lock" \| "suspend" \| "poweroff" \| "ignore"` | Short power-button action (defaults to `"lock"` on laptops, `"poweroff"` on desktops) |
| `my.hardware.lidSwitch` | `"suspend" \| "ignore" \| "lock" \| "poweroff"` | Default lid-close action on battery (runtime-overridable in System Controls) |
| `my.timezone.auto` | `bool` (`true`) | Automatic timezone via `geoclue2` + `systemd-timedated` |
| `my.desktop.niriNoctalia.enable` | `bool` (`false`) | Enables Niri + Noctalia v5 + Greeter + COSMIC apps + workstation plumbing |
| `my.desktop.niriNoctalia.notchBar` | `bool` (`false`) | 37px empty-center notch bar + bottom OSDs (vs 34px centered-clock bar + top OSDs) |
| `my.desktop.niriNoctalia.barMode` | `"smart" \| "always" \| "hidden"` (`"smart"`) | Default Top Bar visibility mode |
| `my.desktop.niriNoctalia.dockMode` | `"smart" \| "always" \| "hidden"` (`"smart"`) | Default Bottom Dock visibility mode |
| `my.desktop.niriNoctalia.dockPinned` | `null \| [str]` (`null`) | Custom dock app IDs (`null` auto-includes only enabled apps: Firefox, Antigravity, COSMIC, Steam) |
| `my.desktop.niriNoctalia.palette` | `str` (`"Obsidian"`) | Default Noctalia custom palette |
| `my.desktop.niriNoctalia.wallpaper` | `path` (`obsidian.jpg`) | Default wallpaper synced to desktop & greeter |
| `my.desktop.niriNoctalia.hostNiriConfig` | `null \| path` (`null`) | Per-host Niri outputs/struts file (`~/.config/niri/host.kdl`) |
| `my.ambientDisplay.enable` | `bool` (`false`) | Zero-fork Apple Silicon True Tone (`CTM`) + `Mod+Shift+T` *(brightness handled natively by `aurora-display-light`)* |
| `my.browsers.chrome.enable` | `bool` (`false`) | Official Google Chrome (native Wayland HiDPI, VA-API, 2-finger swipe, caBLE passkeys) |
| `my.passkeys.enable` / `.bitwarden.*` | `bool` (`false`) | FIDO2/YubiKey udev + Bitwarden Desktop (autostart, dark/SSH-agent defaults, `SSH_AUTH_SOCK`, `IdentityAgent`), `rbw`, auto browser extensions |
| `my.continuity.enable` *(+ 9 sub-toggles)* | `bool` (`false`) | LocalSend, Valent, Tailscale, Syncthing, `lan-mouse`, UxPlay AirPlay, `scrcpy`, iPhone USB-C, `rclone` |
| `my.shell.modern.enable` | `bool` (`false`) | `starship`, `atuin` synced history, `zoxide`, `fzf`, `ripgrep`, `fd`, `eza`, `bat`, `mosh`, `onefetch`, `dysk`, `dust` |
| `my.dev.enable` *(+ `.zed`, `.mise`, `.tools`, `.gpg`)* | `bool` (`false`) | **Zed** (live Noctalia theme), **`mise`** + `nix-ld` + `nix-direnv`, `gh`, `lazygit`, `delta`, `nixd`, `nixfmt`, `gnupg` + `pinentry-gnome3` |
| `my.userGit.<user>.*` | `attrsOf submodule` | Multi-user declarative `~/.config/git/config`, SSH commit signing, `~/.ssh/id_ed25519.pub` & `allowed_signers` *(set in `users/<name>.nix`)* |
| `my.flatpak.enable` / `.apps` | `bool` / `[str]` | Flathub remote + automatic system Flatpak app installation |
| `my.antigravity.enable` | `bool` (`false`) | Google Antigravity desktop app + native Wayland HiDPI |
| `my.gaming.enable` | `bool` (`false`) | Steam (LAN transfer + Remote Play firewall) + GameMode (auto `gamemode` group) + Gamescope (`CAP_SYS_NICE`, WSI on `x86_64`) + MangoHud |
| `my.containers.enable` | `bool` (`false`) | Rootless Podman (Docker compat), Distrobox, `podman-tui`, auto `podman` group |

---

## Fresh Install / Forking Guide

### 1. Replicate on an Apple Silicon Mac (Aurora Minimal or Desktop)

1. Install **Aurora Silicon NixOS** (Minimal profile is ideal).
2. Clone this repo (or your fork) into `~/nixos-config`:
   ```bash
   git clone <your-repo-url> ~/nixos-config
   cd ~/nixos-config
   ```
3. Copy your Mac's installer-generated `machine.nix` (contains disk UUIDs):
   ```bash
   cp /etc/nixos/machine.nix hosts/macbook-pro-m5/machine.nix
   ```
   *(For a Mac Mini / Mac Studio, copy `hosts/examples/aurora-mac-mini/` to `hosts/<your-host>/`, place `machine.nix` inside it, and register it with `mkAuroraHost` in `flake.nix`.)*
4. *(If forking)* Copy `users/example.nix` → `users/<your-username>.nix`, update the username & description, and set `users = [ "<your-username>" ];` in `flake.nix`.
5. Stage and apply:
   ```bash
   git add -A
   sudo nixos-rebuild test --flake ~/nixos-config#macbook-pro-m5
   sudo nixos-rebuild switch --flake ~/nixos-config#macbook-pro-m5
   ```
6. Reboot once—your wallpaper, palette, themes, System & Connect hub, browser policies, and Noctalia Greeter all provision automatically. Run **`ujust onboard`** once to enroll Touch ID and sign into Tailscale / `gh` / `atuin`.

### 2. Adding a Standard Linux PC or Laptop (`x86_64-linux` / `aarch64-linux`)

1. Copy a starter template:
   ```bash
   cp -r hosts/examples/linux-desktop hosts/my-pc   # or linux-laptop
   cp /etc/nixos/hardware-configuration.nix hosts/my-pc/hardware-configuration.nix
   ```
2. Edit `hosts/my-pc/default.nix` (and `niri.kdl` if customizing displays) to toggle your desired `my.*` options.
3. Register it in `flake.nix`:
   ```nix
   my-pc = mkLinuxHost {
     hostName = "my-pc";
     system = "x86_64-linux";
     users = [ "youruser" ];
   };
   ```
4. `git add hosts/my-pc flake.nix && sudo nixos-rebuild switch --flake ~/nixos-config#my-pc`.

### 3. Adding Another User

1. Copy `users/example.nix` → `users/<name>.nix` and update the username, `description`, and any per-user `packages`.
2. Add `"<name>"` to that host's `users = [ ... ]` list in `flake.nix`.
3. `git add users/<name>.nix flake.nix && ujust switch`.

Every user in `users` automatically receives `podman` access (if `my.containers.enable`), `gamemode` access (if `my.gaming.enable`), `networkmanager` access (on standard Linux), `noctalia-greeter` sync, global `ujust` (`~/.config/just/justfile`), XDG MIME defaults, and all shared dotfiles. Per-user Git identity and SSH signing keys are configured cleanly via `my.userGit.<username>` inside `users/<name>.nix`.

---

## Day-to-Day Workflow (`ujust`)

Bazzite-style **`ujust`** runs from **any directory** (backed cleanly by `~/.config/just/justfile`, leaving `~/` spotless and keeping `just` free for your project justfiles). Recipes automatically adapt to each host:

| Command | What It Does |
| :--- | :--- |
| `ujust test` | Test local edits without touching GRUB / Stage 2 |
| `ujust switch` | Build and permanently activate local edits |
| `ujust update` | Run `sudo aurora-update` (on Macs) or flake update + switch (on PCs), plus `flatpak update` if enabled |
| `ujust rollback` | Roll back to the previous NixOS generation |
| `ujust onboard` | Interactive first-time machine setup (Touch ID, Tailscale, `gh`, `atuin`, GUI reminders) |
| `ujust status` | One-screen health check (generation, services, Tailscale IP, power, lid mode, SSH agent) |
| `ujust sync-greeter` | Force-sync current Noctalia theme and wallpaper to the login greeter |
| `ujust displays` | List connected monitors, resolutions, refresh rates, scales, and VRR status |
| `ujust clean` | Prune old Nix generations (keeps last 5 / 7 days) + unused Flatpaks if enabled |
| `ujust diff` | Show `git status` and `git diff` in `~/nixos-config` |
| `ujust boot-macos` | *(Aurora Macs only)* One-time boot into macOS on next restart |
| `ujust check-hw` | *(Aurora Macs only)* Check power profile, deep sleep, battery thresholds *(laptops)*, and AVD VA-API |

---

## Keybindings (Niri + Noctalia v5)

`Mod` = `Super` (Command key on MacBooks). Press **`Mod+Shift+/`** anytime for the live cheat sheet.

| Shortcut | Action |
| :--- | :--- |
| `Mod+Space` / `Mod+D` / `F4` (Spotlight) | Noctalia App Launcher |
| `Mod+O` / `F3` (Mission Control) | Niri Overview *(type immediately to search & launch)* |
| `Mod+Tab` / `Alt+Tab` | MRU Visual Window Switcher (`Shift` for reverse) |
| `Mod+Return` / `Mod+T` | COSMIC Terminal *(borderless; `Ctrl+Shift+T` tabs, `Ctrl+Shift+,` settings)* |
| `Mod+E` / `Mod+B` / `Mod+G` / `Mod+Z` / `Mod+A` | COSMIC Files / Firefox / Google Chrome / Zed Editor / Antigravity |
| `Mod+S` *(or left-click top bar / notch)* | **Control Center** Home |
| `Mod+Shift+M` *(or right-click top bar / notch)* | Native **System Controls** Tab (Ambient, Refresh Rate / ProMotion, Privacy Dot, Bar, Dock, Lid Close, Idle Sleep) |
| `Mod+Shift+K` *(or top-bar Connect icon)* | Native **Connect & Sync** Tab (Tailscale, AirPlay, Syncthing, Universal Control, LocalSend, Valent, Android Mirror, Bitwarden) |
| `Mod+V` / `Mod+N` / `Mod+Shift+,` | Clipboard History / Notifications / Noctalia Settings |
| `Mod+Shift+3` / `4` / `5` / `6` | Fullscreen / Region (`Mod+Shift+S`, `Print`) / Annotate / **Screen Recorder (Kooha)** |
| `Mod+Shift+C` / `A` / `.` / `I` / `D` (`F6`) / `P` | Color Picker / Live Annotate / Emoji Picker / Caffeine / Do Not Disturb / Cycle Power Profile |
| `Mod+Shift+B` | Toggle Top Bar Visibility |
| `Mod+Shift+T` | *(When `ambientDisplay.enable = true`)* Toggle True Tone |
| `Mod+Q` | Close Window |
| `Mod+H/J/K/L` or Arrows | Focus Column / Window (`Mod+Ctrl+...` to move) |
| `Mod+Alt+H/J/K/L` or Arrows | Focus Monitor (`Mod+Alt+Ctrl+...` move column, `Mod+Alt+Shift+Arrows` move workspace) |
| `Mod+R` / `Mod+F` / `Mod+Shift+F` | Cycle Column Width / Maximize Column / Fullscreen |
| `Mod+C` / `Mod+W` | Center Column / Toggle Tabbed Column |
| `Mod+Shift+Space` / `Mod+Ctrl+Space` | Toggle Floating / Switch Focus Floating ↔ Tiling |
| `Mod+Shift+L` / `Mod+Shift+E` | Lock Screen (Touch ID) / Noctalia Session Menu |

### Local Niri Tweaks Without Rebuilding

Create `~/.config/niri/local.kdl` to override any Niri setting—Niri watches it and live-reloads changes immediately without running `nixos-rebuild`.
