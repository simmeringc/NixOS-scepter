# Desktop selection knob: one option, many desktop modules. Each desktop module
# (gnome/gnome.nix, kde/plasma.nix, niri/niri.nix) gates its config on this value. Declared
# here (not in a specific desktop) so it is desktop-neutral and a new desktop can be added by
# adding another enum value plus a module that gates on it.
{
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      options.my.desktop.environment = lib.mkOption {
        type = lib.types.enum [
          "gnome"
          "plasma"
          "niri"
          "headless"
        ];
        default = "gnome";
        description = "Which desktop this host runs.";
      };
    };
}
