# OpenWhispr: open-source Wispr Flow alternative for voice dictation. Replaces the earlier
# Handy app (the removed ai/handy.nix). Nix-native: the upstream flake (inputs.openwhispr,
# github:OpenWhispr/openwhispr) ships its own NixOS module, so this file just imports it and
# turns it on for the graphical role.
#
# What the upstream module (nix/module.nix in that repo) does: installs the app (a prebuilt
# AppImage, Electron 41, with the Whisper / NVIDIA Parakeet models bundled, so transcription
# runs locally on the GPU with no extra setup), enables hardware.uinput and programs.ydotool,
# and adds the listed users to the uinput + ydotool groups. Wayland text injection is ydotool
# through /dev/uinput, which is compositor-agnostic and works under niri. The package pulls
# itself from the upstream flake's own `self`, so no overlay is needed here.
#
# Hotkey caveat: OpenWhispr's global shortcut is built around GNOME's D-Bus, not niri. Test the
# built-in hotkey after first launch; if it does not register under niri, bind a niri key in
# config.kdl as a fallback. Log out and back in first, so the new group membership takes effect.
#
# Gated on the graphical role: rides with the workstation profile, off on a headless host.
# See modules/features/profiles/profiles.nix.
{
  flake.modules.nixos.openwhispr =
    {
      config,
      lib,
      inputs,
      ...
    }:
    {
      # inputs reaches this NixOS module through mkHost's specialArgs (modules/hosts/mkHost.nix).
      # The import is unconditional (imports cannot be gated on config), but the upstream module
      # keeps all of its config behind programs.openwhispr.enable, which we only flip below.
      imports = [ inputs.openwhispr.nixosModules.default ];

      config = lib.mkIf config.my.roles.graphical {
        programs.openwhispr.enable = true;
        programs.openwhispr.users = [ "simmeringc" ]; # uinput + ydotool group access
      };
    };
}
