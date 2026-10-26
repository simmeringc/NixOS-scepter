# Host builder. Every machine is assembled through flake.lib.mkHost, so the wiring that is
# identical across hosts lives here once: pull in every nixos-class dendritic module,
# integrate Home Manager, and import every homeManager-class module into the primary user.
# A host file then only supplies its hostname, hardware scan, and declarations.
#
# This is a flake-parts module: it declares the flake.lib output (mirroring how
# modules/flake/dendritic.nix declares flake.modules) and fills in mkHost. The helper
# closes over the flake `config` (for config.flake.modules.*) and `inputs`.
{
  config,
  inputs,
  lib,
  flake-parts-lib,
  ...
}:
{
  options.flake = flake-parts-lib.mkSubmoduleOptions {
    lib = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.raw;
      default = { };
      description = "Repo-local helper functions shared across the flake (currently mkHost).";
    };
  };

  config.flake.lib.mkHost =
    {
      # Hostname; also the flake.nixosConfigurations key and the nixos-rebuild target.
      hostname,
      # Path to this machine's generated hardware scan (lives outside modules/, see
      # hardware/). Passed in because it is the one legitimately machine-bound file.
      hardware,
      # Architecture. Defaults to the only system we currently build for.
      system ? "x86_64-linux",
      # Extra modules: the host's own declarations (profile, host-service toggles, facts).
      modules ? [ ],
    }:
    let
      # Captured here because inside the module below `config` is the NixOS configuration.
      homeManagerModules = builtins.attrValues config.flake.modules.homeManager;
    in
    inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = { inherit inputs; };
      modules =
        # Every nixos-class dendritic module (each gated internally by my.* options/roles).
        builtins.attrValues config.flake.modules.nixos
        ++ [
          # This machine's hardware scan.
          hardware

          # Home Manager, integrated as a NixOS module (single nixos-rebuild activates both).
          inputs.home-manager.nixosModules.home-manager

          # sops-nix secrets machinery (the sops.* options). Imported on every host like
          # home-manager; inert until a host enables my.security.sops (security/sops.nix).
          inputs.sops-nix.nixosModules.sops

          # disko: turns the disko.devices layout in the hardware file into fileSystems,
          # swap and initrd LUKS entries, and builds the format script the installer runs.
          inputs.disko.nixosModules.disko

          # lanzaboote: the boot.lanzaboote.* options. Inert until a host enables
          # my.boot.secureBoot (boot/secure-boot.nix).
          inputs.lanzaboote.nixosModules.lanzaboote

          # Wiring shared by every host.
          (
            { lib, config, ... }:
            {
              networking.hostName = hostname;

              # Pins the state format. mkDefault so a host installed on a different NixOS
              # release can override it; never bump casually (see README.md).
              system.stateVersion = lib.mkDefault "26.05";

              home-manager = {
                useGlobalPkgs = true; # HM uses the system nixpkgs/overlays (one pkgs set)
                useUserPackages = true; # install user pkgs into /etc/profiles, not ~/.nix-profile
                # Back up an unmanaged file instead of aborting activation when a HM-managed
                # file would clobber it. Without this, a stray ~/.config file fails activation
                # and silently breaks the user session at login.
                backupFileExtension = "backup";
                # Every homeManager-class dendritic module, into the primary user.
                users.${config.my.user.name}.imports = homeManagerModules;
              };
            }
          )
        ]
        ++ modules;
    };
}
