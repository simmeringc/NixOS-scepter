# Nix daemon + nixpkgs baseline. Always on.
# (No-arg module written as a bare attrset; see nixos_readme.md §6.1 on the module-signature idiom.)
{
  flake.modules.nixos.base = {
    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    nixpkgs.config.allowUnfree = true;
  };
}
