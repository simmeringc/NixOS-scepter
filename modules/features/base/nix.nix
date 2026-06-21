# Nix daemon + nixpkgs baseline. Always on.
# (No-arg module: written as a bare attrset because it reads no config/lib/pkgs.)
{
  flake.modules.nixos.base = {
    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    nixpkgs.config.allowUnfree = true;
  };
}
