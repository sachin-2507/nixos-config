# NixOS Configuration — Pure-Wayland Zero-Qt Multi-Host Flake

A modular, multi-host, multi-user, multi-architecture NixOS flake designed for **Aurora Silicon NixOS** (Apple Silicon Macs, `aarch64-linux`) and standard Linux machines (`x86_64-linux` / `aarch64-linux`).

Built around a cohesive, **zero-Qt, pure-Wayland desktop** (**Niri** + **Noctalia v5** + **COSMIC Rust apps**) with unified dynamic theming (**Obsidian** palette syncing live across Shell, Login Greeter, Niri, COSMIC apps & terminal, GTK3/4, Helix, and `btop`), full Bazzite-style ergonomics (`just`, rootless Podman/Distrobox, declarative Flathub/Flatpak sync, native Steam/GameMode/Gamescope gaming)—without Home Manager or external flake bloat.

---

## Highlights

- **Pure-Wayland, Zero-Qt, Cohesive Desktop:**
  - **Compositor:** [Niri](https://github.com/niri-wm/niri) (`26.04` + upstream `#4629` DRM `CTM` Night Light patch on Apple Silicon) — scrollable tiling with 1:1 trackpad gestures, 120 Hz ProMotion VRR, HiDPI, smart per-app window widths, and on-demand `xwayland-satellite` (only active when X11 apps like Steam run).
  - **Shell & Login:** [Noctalia v5](https://noctalia.dev/) (`5.8.0`, pure C++/Cairo/Wayland) + `noctalia-greeter` on `greetd` — fullscreen-safe smart auto-hide Obsidian `37px` top bar (click around the notch or press `Mod+Shift+B` to pin/unpin), macOS-style floating bottom dock with magnification & app launcher, Touch ID + blurred-desktop lockscreen + keyring unlock, macOS power button (lock) & lid-close (deep sleep), auto-synced greeter, automatic timezone, native polkit agent, MRU carousel window switcher, and `apple-clpc` power profiles.
  - **Apple Silicon Ambient Display:** Lightweight zero-dependency `aurora-ambient` user daemon driving macOS-style adaptive **Auto-Brightness** (respects F1/F2 manual offsets and re-engages smoothly) + subtle **True Tone** (via `aop-sensors-als` → Noctalia → Niri hardware DRM `CTM`), yielding automatically to Noctalia Night Light.
  - **Unified Live Theme Engine:** Custom **Obsidian** palette (`#111114` neutral dark surface + `#8ab4f8` sapphire accent) wired through Noctalia's built-in and custom user templates so switching palettes or wallpaper colors in Noctalia Settings automatically re-themes **Niri**, **COSMIC UI & Terminal**, **GTK3/GTK4 (`adw-gtk3`)**, **Helix**, **btop**, and **Noctalia Greeter** together.
  - **Core Apps:** Pure Rust/Iced COSMIC apps (`cosmic-term` borderless with `Adwaita Mono`, `cosmic-files`, `cosmic-edit`, `cosmic-store` — evaluated from Aurora's unoverlaid `nixpkgs` so they stay 100% cached on `cache.nixos.org`), plus pure native Wayland `imv`, `mpv` (hardware AVD VA-API), and `helix`.
- **100% Aurora Silicon Safe:** Preserves `sudo aurora-update`, GRUB/Stage 2 trial updates, Aurora's binary cache, Apple Silicon kernel, Mesa/Vulkan, AVD VA-API hardware decode/encode, `speakerguardd-v2`, Touch ID/SEP, `aurora-flatpak-gl`, and `aurora-power-budget`.
- **Zero Manual Copy on Fresh Machines:** Packages, services, `~/justfile`, XDG default apps (`mimeapps.list`), all dotfiles/templates (via `systemd.user.tmpfiles`), and Flathub + Flatpaks are provisioned automatically on `nixos-rebuild switch`.
- **Multi-Host & Multi-User Ready:** One-to-one naming (`hosts/<name>/` == hostname == `nixosConfigurations.<name>`), architecture-aware modules, and zero hardcoded usernames inside `modules/`.

---

## Repository Structure

```text
nixos-config/
├── flake.nix                  # Entry point with mkAuroraHost & mkLinuxHost helpers
├── flake.lock                 # Single pinned lockfile (Aurora + nixpkgs)
├── hosts/
│   └── macbook-pro-m5/        # 14-inch MacBook Pro M5 (Mac17,2 / J704)
│       ├── machine.nix        # Hardware UUIDs from Aurora installer
│       ├── default.nix        # Feature toggles (my.*)
│       └── niri.kdl           # Per-host output (eDP-1 3024x1964@120 VRR scale 2)
├── users/
│   └── iitzrohan.nix          # User account, groups, rootless subuid/subgid
├── modules/
│   ├── options.nix            # Central `my.*` option declarations
│   ├── core/
│   │   ├── common.nix         # Base CLI, fonts, git safe.directory, nh, generated ~/justfile
│   │   ├── aurora.nix         # Aurora minimal restoration, aurora.update.flake, cec=false
│   │   └── flatpak.nix        # Declarative Flathub remote + Flatpak app sync
│   ├── desktop/
│   │   └── niri-noctalia.nix  # Niri + Noctalia v5 + Greeter + COSMIC apps + dotfiles
│   └── profiles/
│       ├── antigravity.nix    # Arch-aware Google Antigravity App + Wayland HiDPI
│       ├── gaming.nix         # Arch-aware Steam + GameMode + Gamescope + MangoHud
│       └── containers.nix     # Rootless Podman (Docker compat) + Distrobox + podman-tui
└── dotfiles/
    ├── niri/config.kdl        # Shared Niri config (includes host.kdl, noctalia.kdl, local.kdl)
    ├── noctalia/
    │   ├── config-notch.toml  # 37px notch-blending bar (MacBooks)
    │   ├── config-standard.toml # Standard centered-clock bar (non-notched displays)
    │   ├── palettes/Obsidian.json # Neutral Obsidian dark + light Material 3 palette
    │   └── templates/cosmic/  # Native Noctalia user templates for live COSMIC UI & Term sync
    ├── cosmic/                # Fonts, compact tiling headerbars, borderless COSMIC Term defaults
    ├── helix/config.toml      # Writable seed config (uses Noctalia live theme)
    ├── btop/btop.conf         # Writable seed config (uses Noctalia live theme)
    └── xdg/mimeapps.list      # Declarative default applications
```

---

## Fresh Install / Forking Guide

### 1. Replicate on an Apple Silicon Mac (Aurora Minimal or Desktop)

1. Install **Aurora Silicon NixOS** (Minimal profile is ideal).
2. Clone this repo (or your fork) into `~/nixos-config`:
   ```bash
   git clone <your-repo-url> ~/nixos-config
   cd ~/nixos-config
   ```
3. Copy this Mac's installer-generated `machine.nix` (contains your disk UUIDs):
   ```bash
   cp /etc/nixos/machine.nix hosts/macbook-pro-m5/machine.nix
   ```
4. *(If forking for yourself)* Rename `users/iitzrohan.nix` → `users/<your-username>.nix`, update the username & description inside it, and update `users = [ "<your-username>" ];` in `flake.nix`.
5. Stage any new/modified files (Nix flakes read Git-tracked files):
   ```bash
   git add -A
   ```
6. Validate first, then switch permanently:
   ```bash
   sudo nixos-rebuild test --flake ~/nixos-config#macbook-pro-m5
   sudo nixos-rebuild switch --flake ~/nixos-config#macbook-pro-m5
   ```
7. Reboot once—your Obsidian wallpaper, palette, Niri/COSMIC/GTK/Helix/btop themes, and Noctalia Greeter all provision automatically on first login. Enroll Touch ID anytime with `fprintd-enroll`.

### 2. Adding a New Host (e.g., an `x86_64-linux` PC)

1. Create `hosts/desktop/` with:
   - `hardware-configuration.nix` (generated by `nixos-generate-config`)
   - `niri.kdl` (your monitor resolution/scale/layout)
   - `default.nix`:
     ```nix
     { ... }:
     {
       my = {
         desktop.niriNoctalia = {
           enable = true;
           notchBar = false; # Standard centered clock bar
           hostNiriConfig = ./niri.kdl;
         };
         flatpak.enable = true;
         antigravity.enable = true;
         gaming.enable = true;
         containers.enable = true;
       };
     }
     ```
2. Register it in `flake.nix`:
   ```nix
   desktop = mkLinuxHost {
     hostName = "desktop";
     system = "x86_64-linux";
     users = [ "youruser" ];
   };
   ```
3. `git add hosts/desktop flake.nix && sudo nixos-rebuild switch --flake ~/nixos-config#desktop`.

### 3. Adding Another User

1. Copy `users/iitzrohan.nix` → `users/<name>.nix` and update the username and `description`.
2. Add `"<name>"` to that host's `users = [ ... ]` list in `flake.nix`.
3. `git add users/<name>.nix flake.nix && just switch`.

Every user in `users` automatically receives rootless Podman access (when `my.containers.enable = true`), `noctalia-greeter` theme sync, `~/justfile`, XDG MIME defaults, and all shared dotfiles.

---

## Day-to-Day Workflow (`just`)

`~/justfile` is generated automatically per host:

| Command | What It Does |
| :--- | :--- |
| `just test` | Test local edits without touching GRUB / Stage 2 |
| `just switch` | Build and permanently activate local edits |
| `just update` | Run `sudo aurora-update` (on Macs) or flake update (on PCs) + `flatpak update` |
| `just rollback` | Roll back to the previous NixOS generation |
| `just clean` | Safely prune old Nix generations (keeps last 5 / 7 days) + unused Flatpaks |
| `just diff` | Show `git status` and `git diff` in `~/nixos-config` |
| `just boot-macos` | *(Macs only)* One-time boot into macOS on next restart |
| `just check-hw` | *(Macs only)* Check power profile, deep sleep, battery thresholds, and AVD VA-API |

---

## Keybindings (Niri + Noctalia v5)

`Mod` = `Super` (Command key on MacBooks). Press **`Mod+Shift+/`** anytime for the live cheat sheet.

| Shortcut | Action |
| :--- | :--- |
| `Mod+Space` / `Mod+D` / `F4` (Spotlight) | Noctalia App Launcher |
| `Mod+O` / `F3` (Mission Control) | Niri Overview *(type immediately to search & launch)* |
| `Mod+Tab` / `Alt+Tab` | MRU Visual Window Switcher (`Shift` for reverse) |
| `Mod+Return` / `Mod+T` | COSMIC Terminal *(borderless; `Ctrl+Shift+T` tabs, `Ctrl+Shift+,` settings)* |
| `Mod+E` / `Mod+B` / `Mod+A` | COSMIC Files / Firefox / Antigravity |
| `Mod+S` / `Mod+V` / `Mod+N` | Control Center / Clipboard History / Notifications |
| `Mod+Shift+,` | Noctalia Settings |
| `Mod+Shift+3` / `4` / `5` | Fullscreen / Region (`Mod+Shift+S`, `Print`) / Annotate Screenshot |
| `Mod+Shift+C` / `I` / `D` (`F6`) / `P` | Color Picker / Caffeine / Do Not Disturb / Cycle Power Profile |
| `Mod+Shift+M` *(or right-click notch)* | Open Native **System Controls** Panel (True Tone, Auto-Brightness, Top Bar, Bottom Dock, Lid-Guard) |
| `Mod+S` *(or left-click notch)* | Open **Control Center** Home |
| `Mod+Shift+B` | Toggle Top Bar Visibility |
| `Mod+Shift+T` | *(Macs)* Toggle Ambient Auto-Brightness & True Tone |
| `Mod+Q` | Close Window |
| `Mod+H/J/K/L` or Arrows | Focus Column / Window (`Mod+Ctrl+...` to move) |
| `Mod+R` / `Mod+F` / `Mod+Shift+F` | Cycle Column Width / Maximize Column / Fullscreen |
| `Mod+C` / `Mod+W` | Center Column / Toggle Tabbed Column |
| `Mod+Shift+Space` / `Mod+Ctrl+Space` | Toggle Floating / Switch Focus Floating ↔ Tiling |
| `Mod+Shift+L` / `Mod+Shift+E` | Lock Screen (Touch ID) / Noctalia Session Menu |

### Local Niri Tweaks Without Rebuilding

Create `~/.config/niri/local.kdl` to override any Niri setting—Niri watches it and live-reloads changes immediately without running `nixos-rebuild`.
