# Handy: offline speech-to-text dictation (a FOSS Wispr Flow alternative). User app.
# Global hotkey, speak, and the transcript is typed into the focused window. Whisper
# runs locally with Vulkan GPU acceleration (the nixpkgs build is compiled with the
# vulkan backend), so on the RTX 5080 the large / large-v3-turbo models transcribe a
# spoken sentence in well under a second. Models are downloaded in-app on first use and
# stay app-managed (nixos_readme.md §6.3).
#
# Text injection: Handy types into other apps through an external tool. This host runs
# GNOME on X11 (desktop/gnome.nix), where xdotool is the reliable backend, so it is
# installed alongside Handy. Landmine for a future GNOME-on-Wayland switch: wtype does
# NOT work under GNOME/Mutter (Mutter lacks the wlroots virtual-keyboard protocol), so
# that would instead need ydotool with a system-level uinput service. Global hotkeys are
# also restricted under Wayland, where you bind a GNOME custom shortcut to Handy's CLI
# rather than relying on its built-in hotkey.
{
  flake.modules.homeManager.handy =
    { pkgs, ... }:
    {
      home.packages = with pkgs; [
        handy # the dictation app
        xdotool # X11 text-injection backend Handy shells out to
      ];
    };
}
