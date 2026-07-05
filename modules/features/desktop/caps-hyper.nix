# Caps Lock -> Hyper: remap Caps Lock to the four-modifier chord Ctrl+Alt+Shift+Super, the
# "Hyper key" that Karabiner-Elements users set up on macOS (Caps -> ⌃⌥⇧⌘). Held Caps now acts as
# all four modifiers at once, giving a large collision-free shortcut namespace (bind Hyper+key in
# niri or any app); tapped alone it emits the bare modifiers, which is a harmless no-op.
#
# Done with keyd (a small system daemon) rather than input-remapper (desktop/input-remapper.nix)
# on purpose. keyd is DECLARATIVE (the mapping lives here, in git) and remaps at the evdev/uinput
# layer BELOW the compositor, so the Hyper chord is real and works everywhere: niri binds, GUI
# apps, and terminals alike. This is exactly the "port a worked-out remap to a declarative
# remapper (keyd/xremap)" path that input-remapper.nix points to. input-remapper stays as the GUI
# scratchpad for experimenting; it currently autoloads no preset, so its idle daemon does not grab
# the keyboard and the two coexist. If you ever set an input-remapper preset to autoload on the
# keyboard, move that remap into keyd too, or the two device-level grabbers will fight.
#
# nixos-class (not Home Manager): keyd is a privileged daemon that grabs input devices and injects
# through uinput, the same reason input-remapper is nixos-class. Host-opt-in via my.desktop.capsHyper.
{
  flake.modules.nixos.caps-hyper =
    { config, lib, ... }:
    let
      cfg = config.my.desktop.capsHyper;
    in
    {
      options.my.desktop.capsHyper.enable =
        lib.mkEnableOption "remapping Caps Lock to a Hyper key (Ctrl+Alt+Shift+Super) via keyd";

      config = lib.mkIf cfg.enable {
        services.keyd = {
          enable = true;
          keyboards.default = {
            # Apply to every keyboard (laptop, external, etc.). keyd only touches keys it is told
            # to remap; everything else passes straight through.
            ids = [ "*" ];

            # capslock activates the `hyper` layer while held. keyd modifier letters: C=Control,
            # A=Alt, S=Shift, M=Meta (the Super/Windows/Cmd key). The layer header below defines
            # `hyper` as exactly those four modifiers, so holding Caps holds Ctrl+Alt+Shift+Super.
            settings.main.capslock = "layer(hyper)";

            # A modifier-only layer (no key remaps): its whole effect is asserting these four mods.
            # Declared as raw config because it is a section header with a colon, which the INI
            # `settings` generator does not express cleanly.
            extraConfig = ''
              [hyper:C-A-S-M]
            '';
          };
        };
      };
    };
}
