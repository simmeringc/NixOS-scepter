# CUPS printing. Gated on the graphical role (a desktop concern, not a headless one).
# See modules/features/profiles/profiles.nix.
{
  flake.modules.nixos.printing =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        services.printing.enable = true;
      };
    };
}
