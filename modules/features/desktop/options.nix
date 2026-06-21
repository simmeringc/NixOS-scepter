# Desktop selection knob: one option, many desktop modules. Each desktop module
# (gnome.nix, hyprland.nix) gates its config on this value, so switching desktops is a
# one-line change in the host, and the unselected desktops stay in the tree for an easy
# switch back. Declared here (not in a specific desktop) so it is desktop-neutral.
{
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      options.my.desktop.environment = lib.mkOption {
        type = lib.types.enum [
          "gnome"
          "hyprland"
          "headless"
        ];
        default = "hyprland";
        description = "Which desktop this host runs.";
      };
    };
}
