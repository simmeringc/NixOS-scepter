# KeePassXC password manager (user app). Package only: the password database is a local
# .kdbx file the user creates and drops into a Syncthing-synced folder
# (network/syncthing.nix), not anything Nix manages (nixos_readme.md §6.3). Installed now
# as the planned migration target away from Bitwarden (apps/bitwarden.nix).
{
  flake.modules.homeManager.keepassxc =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.keepassxc ];
    };
}
