# Desktop selection knob: one option, many desktop modules. Each desktop module
# (gnome/gnome.nix, kde/plasma.nix, niri/niri.nix) gates its config on this value. Declared
# here (not in a specific desktop) so it is desktop-neutral and a new desktop can be added by
# adding another enum value plus a module that gates on it.
{
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      options.my.desktop = {
        environment = lib.mkOption {
          type = lib.types.enum [
            "gnome"
            "plasma"
            "niri"
            "headless"
          ];
          default = "gnome";
          description = "Which desktop this host runs.";
        };

        # Sessions installed BESIDE `environment` and offered at the greeter, rather than
        # replacing it. `environment` still decides what the host IS: its login manager, its
        # session defaults, and which desktop module owns the config. An entry here only adds
        # a .desktop session file and the packages behind it.
        #
        # This exists to evaluate another compositor on this hardware without migrating to it
        # -- specifically KWin's colour management, which is the side-session measurement that
        # subsystems/color-management/2026-08-20_compositor-color-landscape.md named as the
        # condition for reopening the decision to stay on niri. See
        # 2026-08-26_kde-color-evaluation.md for the test plan.
        #
        # Non-empty turns the greeter into a session picker (niri/niri.nix); empty keeps it
        # launching the one session directly. Listing the current `environment` here is
        # pointless but harmless.
        extraSessions = lib.mkOption {
          type = lib.types.listOf (lib.types.enum [ "plasma" ]);
          default = [ ];
          example = [ "plasma" ];
          description = "Extra desktop sessions offered at the greeter alongside `environment`.";
        };
      };
    };
}
