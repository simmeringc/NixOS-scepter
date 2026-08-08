# Standalone Home Manager configuration: the dotfiles layer on its own.
#
# Every flake.modules.homeManager.* feature (zsh, git, zellij, ghostty, zed, the
# apps, claude-code, ...) is also exposed here as a self-contained flake output, so the
# personal config can be applied on a machine that is NOT NixOS:
#
#   home-manager switch --flake ~/nixos#simmeringc
#
# This is an ADDITIONAL door to the same modules. On the nixos host they are still applied
# the integrated way (mkHost wires them into home-manager.users.simmeringc), so this output
# changes nothing about `nixos-rebuild`. See README.md §5.4.
#
# Roles: HM features gate on osConfig.my.roles.* (the system config), which only exists when
# HM runs as a NixOS module. Standalone there is no system, so we inject a stub osConfig via
# extraSpecialArgs with both roles on: a portable box wants the full personal toolchain. Set
# graphical = false for a headless/server target (drops the GUI app and terminal/editor config).
#
# Caveats of the standalone path (vs the NixOS host): it manages only the user layer. System
# things (drivers, services, fonts at the system level) are NixOS-only and stay with the host
# OS. Only x86_64-linux is wired today; add aarch64-darwin (and a /Users/<user> homeDirectory)
# when a Mac actually needs it.
{ inputs, config, ... }:
let
  system = "x86_64-linux";
  pkgs = import inputs.nixpkgs {
    inherit system;
    config.allowUnfree = true; # discord etc.; mirrors base/nix.nix on the NixOS side
    # bitwarden-desktop's pinned EOL Electron; mirrors the nixos-class permit in
    # apps/bitwarden.nix (see the trade-off comment there).
    config.permittedInsecurePackages = [ "electron-39.8.10" ];
  };
in
{
  flake.homeConfigurations.simmeringc = inputs.home-manager.lib.homeManagerConfiguration {
    inherit pkgs;

    # Stub system config so the osConfig.my.roles.* gates resolve without a NixOS layer.
    extraSpecialArgs = {
      osConfig.my.roles = {
        graphical = true;
        cli = true;
      };
    };

    modules = builtins.attrValues config.flake.modules.homeManager ++ [
      # plasma-manager module, same as the integrated path (mkHost.nix). Inert here unless a
      # plasma host enables it; standalone keeps it available without forcing KDE config.
      inputs.plasma-manager.homeModules.plasma-manager
      {
        # Standalone HM must be told who and where it manages; the integrated path gets this
        # from the NixOS user instead. Override homeDirectory on macOS (/Users/<user>).
        home.username = "simmeringc";
        home.homeDirectory = "/home/simmeringc";
      }
    ];
  };
}
