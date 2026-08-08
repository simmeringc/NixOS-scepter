# input-remapper: the Karabiner-Elements equivalent for Linux. Enable per host with
# my.desktop.inputRemapper.enable.
#
# A GUI keyboard/mouse remapper (formerly key-mapper). You record a key by pressing it in
# the GUI (so it doubles as a friendly input visualizer) and assign an output key or combo,
# with no config-file editing. It is the user-friendly path for working out the Cmd-style
# copy/paste remap.
#
# Why nixos-class, not a Home Manager app: it runs a privileged daemon
# (input-remapper.service) that grabs evdev devices and injects events through uinput, plus
# udev rules. The NixOS module wires all of that and installs the GUI (input-remapper-gtk).
#
# The mappings ("presets") are app-managed mutable state under ~/.config/input-remapper-2,
# created and edited live in the GUI, so per README.md §6.3 we declare only the
# service/package here and leave the presets to the app. If a preset is worth pinning later,
# port it to a declarative remapper (keyd/xremap).
#
# Caveat: like any device-level remapper, it is NOT application-aware. Mapping Super+C to
# Ctrl+C is uniform, so in a terminal Super+C would send SIGINT, not copy. For true
# everywhere-including-terminal behavior, an app-aware tool (xremap) is still the answer.
{
  flake.modules.nixos.input-remapper =
    { config, lib, ... }:
    let
      cfg = config.my.desktop.inputRemapper;
    in
    {
      options.my.desktop.inputRemapper.enable =
        lib.mkEnableOption "input-remapper (GUI keyboard/mouse remapper, the Karabiner-style tool)";

      config = lib.mkIf cfg.enable {
        # Enables the daemon + udev rules and installs input-remapper-gtk.
        services.input-remapper.enable = true;

        # The GUI launches its device-reader helper via pkexec. nixpkgs made the setuid
        # pkexec wrapper opt-in (security.polkit.enablePkexecWrapper, default off), and the
        # store's pkexec refuses to run non-setuid, so without this the GUI dies with
        # "pkexec must be setuid root" before its window ever appears.
        security.polkit.enablePkexecWrapper = true;
      };
    };
}
