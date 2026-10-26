# Standalone Home Manager configuration: the dotfiles layer on its own.
#
# Every flake.modules.homeManager.* feature (zsh, git, ghostty, the
# apps, claude-code, ...) is also exposed here as a self-contained flake output, so the
# personal config can be applied on a machine that is NOT NixOS:
#
#   home-manager switch --flake ~/nixos#<user>
#
# This is an ADDITIONAL door to the same modules. On the nixos host they are still applied
# the integrated way (mkHost wires them into home-manager.users.<user>), so this output
# changes nothing about `nixos-rebuild`.
#
# Naming: there is one output per host, named after that host's my.user.name and carrying
# its my.user values, so the user is written once, in the host file.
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
{
  inputs,
  config,
  lib,
  ...
}:
let
  system = "x86_64-linux";
  pkgs = import inputs.nixpkgs {
    inherit system;
    config.allowUnfree = true; # discord etc.; mirrors base/nix.nix on the NixOS side
    # bitwarden-desktop's pinned EOL Electron; mirrors the nixos-class permit in
    # passwords/bitwarden.nix (see the trade-off comment there).
    config.permittedInsecurePackages = [ "electron-39.8.10" ];
  };

  mkHome =
    user:
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;

      # Stub system config so the osConfig.my.roles.* gates resolve without a NixOS layer,
      # and osConfig.my.user carries the host's user (git identity reads it).
      extraSpecialArgs = {
        osConfig.my = {
          roles = {
            graphical = true;
            cli = true;
          };
          inherit user;
        };
      };

      modules = builtins.attrValues config.flake.modules.homeManager ++ [
        {
          # Standalone HM must be told who and where it manages; the integrated path gets
          # this from the NixOS user instead. Override homeDirectory on macOS (/Users/<user>).
          home.username = user.name;
          home.homeDirectory = user.home;
        }
      ];
    };
in
{
  flake.homeConfigurations = lib.mapAttrs' (
    _: host: lib.nameValuePair host.config.my.user.name (mkHome host.config.my.user)
  ) config.flake.nixosConfigurations;
}
