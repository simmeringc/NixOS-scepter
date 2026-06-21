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
          my.desktop.environment = "plasma"; # KDE Plasma 6 (Wayland); set "gnome" to switch back
          my.hardware.nvidia.enable = true; # RTX 50-series (Blackwell)
          my.network.tailscale.enable = true; # mesh VPN; run `sudo tailscale up` once after rebuild
          my.network.mosh.enable = true; # roaming-resilient SSH for remote sessions

          # Virtualization stack: full VMs (any OS, kernel-level isolation) and the
          # lightweight container tier. See modules/features/virtualization/.
          my.virtualization.libvirt.enable = true; # QEMU/KVM VMs; then `virsh net-start default` once
          my.virtualization.podman.enable = true; # rootless Podman containers (Docker-compatible)

          home-manager = {
            useGlobalPkgs = true; # HM uses the system nixpkgs/overlays (one pkgs set)
            useUserPackages = true; # install user pkgs into /etc/profiles, not ~/.nix-profile
            # Back up an unmanaged file instead of aborting activation when it would be
            # clobbered by a HM-managed one. Without this, a stray ~/.config file makes
            # activation fail, which silently breaks the user session at login.
            backupFileExtension = "backup";
            # Every homeManager-class dendritic module, into the primary user.
            users.simmeringc.imports = builtins.attrValues config.flake.modules.homeManager;
          };
        }
      ];
  };
}
