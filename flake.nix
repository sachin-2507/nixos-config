{
  description = "Modular multi-host, multi-user NixOS configuration (Aurora Apple Silicon + standard Linux)";

  inputs = {
    # Aurora Silicon NixOS tracks NixOS/nixpkgs (nixos-unstable) with weekly
    # verified refreshes and signed Apple Silicon binary caches.
    aurora.url = "github:aurora-silicon/nixos-aurora/channel-testing";
  };

  outputs =
    { aurora, ... }:
    let
      nixpkgs = aurora.inputs.nixpkgs;
      inherit (nixpkgs) lib;

      # Helper for Apple Silicon Macs running Aurora Silicon NixOS (aarch64-linux).
      mkAuroraHost =
        {
          hostName,
          hostDir ? hostName,
          users,
          primaryUser ? builtins.head users,
          flakeDir ? "/home/${primaryUser}/nixos-config",
        }:
        lib.nixosSystem {
          system = "aarch64-linux";
          modules = [
            aurora.inputs.apple-silicon.nixosModules.default
            aurora.nixosModules.default
            aurora.nixosModules.image
            aurora.nixosModules.installed
            {
              nixpkgs.overlays = [
                aurora.inputs.apple-silicon.overlays.default
                aurora.overlays.default
              ];
              nix.registry.nixpkgs.flake = lib.mkDefault nixpkgs;
            }
            ./modules
            ./modules/core/aurora.nix
            ./hosts/${hostDir}/machine.nix
            ./hosts/${hostDir}
            {
              my = {
                inherit
                  hostName
                  users
                  primaryUser
                  flakeDir
                  ;
                isAurora = true;
              };
            }
          ]
          ++ map (u: ./users/${u}.nix) users;
        };

      # Helper for standard NixOS PCs/laptops (x86_64-linux or aarch64-linux).
      # Reuses Aurora's pinned nixpkgs so the entire fleet shares one flake.lock.
      mkLinuxHost =
        {
          hostName,
          system ? "x86_64-linux",
          hostDir ? hostName,
          users,
          primaryUser ? builtins.head users,
          flakeDir ? "/home/${primaryUser}/nixos-config",
        }:
        lib.nixosSystem {
          inherit system;
          modules = [
            {
              nix.registry.nixpkgs.flake = lib.mkDefault nixpkgs;
            }
            ./modules
            ./hosts/${hostDir}/hardware-configuration.nix
            ./hosts/${hostDir}
            {
              my = {
                inherit
                  hostName
                  users
                  primaryUser
                  flakeDir
                  ;
                isAurora = false;
              };
            }
          ]
          ++ map (u: ./users/${u}.nix) users;
        };

      macbook-pro-m5 = mkAuroraHost {
        hostName = "macbook-pro-m5";
        users = [ "iitzrohan" ];
      };
    in
    {
      nixosConfigurations = {
        # Primary host (14-inch MacBook Pro M5, Mac17,2 / J704)
        inherit macbook-pro-m5;

        # Compatibility alias so `sudo aurora-update` / `#aurora` always resolves cleanly
        aurora = macbook-pro-m5;

        # Example future x86_64 Linux PC (uncomment after adding hosts/desktop/):
        # desktop = mkLinuxHost {
        #   hostName = "desktop";
        #   system = "x86_64-linux";
        #   users = [ "iitzrohan" ];
        # };
      };
    };
}
