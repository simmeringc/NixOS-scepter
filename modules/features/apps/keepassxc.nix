# KeePassXC password manager (user app). Package only: the password database is a local
# .kdbx file the user creates and drops into a Syncthing-synced folder
# (network/syncthing.nix), not anything Nix manages (nixos_readme.md §6.3). Installed now
# as the planned migration target away from Bitwarden (apps/bitwarden.nix).
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.keepassxc =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.keepassxc ];
      };
    };
}
