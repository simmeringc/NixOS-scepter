# Desktop selection knob. niri/niri.nix gates its config on this value, and "headless" is a
# host with no desktop at all.
#
# GNOME and Plasma were removed on 2026-08-27 (see subsystems/window-management/). The option
# is kept rather than dissolved because "headless" is still a real choice and the gates that
# read it are load-bearing; adding a desktop back means another enum value plus a module that
# gates on it, exactly as before.
{
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      options.my.desktop = {
        environment = lib.mkOption {
          type = lib.types.enum [
            "niri"
            "headless"
          ];
          default = "niri";
          description = "Which desktop this host runs.";
        };

      };
    };
}
