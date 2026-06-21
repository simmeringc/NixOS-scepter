# Per-system dev shell for working on this config.
#   nix develop
{
  perSystem =
    { pkgs, ... }:
    {
      devShells.default = pkgs.mkShell {
        packages = with pkgs; [
          nixd # Nix language server
          nixfmt # formatter (same one `nix fmt` uses)
          statix # lints / anti-pattern checks
          deadnix # dead-code detection
          nvd # nix version diff (compare generations)
        ];
      };
    };
}
