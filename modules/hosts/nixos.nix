# Host: nixos (this machine). Thin composer: it pulls in every dendritic module and
# declares host-specific facts and which `my.*` options to flip. See nixos_readme.md §10.
#
# Named `nixos.nix` (not default.nix): in the dendritic convention `default.nix` and
# `flake.nix` are entry points and are not treated as modules. This file is a module.
{ inputs, config, ... }:
{
  flake.nixosConfigurations.nixos = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    specialArgs = { inherit inputs; };
    modules =
      # Every nixos-class dendritic module (gated internally by `my.*` options).
      builtins.attrValues config.flake.modules.nixos ++ [
        # Machine-specific hardware scan (generated; lives at repo root).
        ../../hardware-configuration.nix

        # Home Manager, integrated as a NixOS module.
        inputs.home-manager.nixosModules.home-manager

        # Host declarations.
        {
          networking.hostName = "nixos";
          system.stateVersion = "26.05";

          # Feature selections.
          my.desktop.environment = "hyprland"; # set to "gnome" and rebuild to switch back
          my.hardware.nvidia.enable = true; # RTX 50-series (Blackwell)

          home-manager = {
            useGlobalPkgs = true; # HM uses the system nixpkgs/overlays (one pkgs set)
            useUserPackages = true; # install user pkgs into /etc/profiles, not ~/.nix-profile
            # Every homeManager-class dendritic module, into the primary user.
            users.simmeringc.imports = builtins.attrValues config.flake.modules.homeManager;
          };
        }
      ];
  };
}
