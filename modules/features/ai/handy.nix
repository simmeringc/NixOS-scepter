# Handy: offline speech-to-text dictation (a FOSS Wispr Flow alternative). User app.
# Whisper runs locally with Vulkan GPU acceleration (the nixpkgs build is compiled with
# the vulkan backend), so on the RTX 5080 the large / large-v3-turbo models transcribe a
# spoken sentence in well under a second. Models download in-app on first use and stay
# app-managed (nixos_readme.md §6.3).
#
# Wayland injection: this host runs GNOME on Wayland (GNOME 50 dropped the X11 session).
# So Handy cannot use X11's xdotool, and wtype does not work under GNOME/Mutter (Mutter
# implements no virtual-keyboard protocol). The backend that works is dotool, which types
# through /dev/uinput. hardware.uinput.enable provides that device (group uinput, mode
# 0660) and the user joins the group so dotool can write to it. Cross-layer (§5.3): the
# device/group are system config, the app and backend are user packages.
#
# Hotkey caveat (NOT wired here, it is GNOME + in-app config): Handy's built-in global
# hotkey does not work on Wayland. You bind a GNOME custom shortcut to
# `handy --toggle-transcription` instead. GNOME shortcuts cannot be a bare modifier, so a
# plain Left Ctrl is not possible: use a key combo, and it is press-to-toggle rather than
# hold-to-talk.
#
# Gated on the graphical role (desktop dictation): rides with the workstation profile, off
# on a headless host. See modules/features/profiles/profiles.nix.
{
  # System layer: the uinput device dotool needs, plus write access to it for the user.
  flake.modules.nixos.handy =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        hardware.uinput.enable = true; # /dev/uinput, for dotool text injection
        users.users.simmeringc.extraGroups = [ "uinput" ]; # merges with base/users.nix
      };
    };

  # User layer: the app plus its GNOME-Wayland-compatible text-injection backend.
  # Reads the system role via osConfig (HM runs as a NixOS module).
  flake.modules.homeManager.handy =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = with pkgs; [
          handy # the dictation app
          dotool # uinput text-injection backend (works under GNOME/Mutter)
        ];
      };
    };
}
