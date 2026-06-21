# `nix fmt` runs nixfmt, the official RFC 166 Nix formatter. Run before committing.
{
  perSystem =
    { pkgs, ... }:
    {
      formatter = pkgs.nixfmt; # RFC 166 formatter (was nixfmt-rfc-style)
    };
}
