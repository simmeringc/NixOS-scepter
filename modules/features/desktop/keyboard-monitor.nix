# On-screen keyboard input monitor (diagnostic). Enable per host with
# my.desktop.keyboardMonitor.enable. Installed to inspect exactly which keys/modifiers a
# keyboard sends (for example, does the bottom-row key report Super or Alt) before wiring
# up any key remapping.
#
# Ships two tools, one concern (watch raw keyboard input):
#   - showmethekey: GTK on-screen overlay that shows keys live, regardless of which window
#     has focus. Reads /dev/input via a privileged helper (showmethekey-cli) that the GUI
#     launches with pkexec, so it needs its polkit policy registered. That only happens for
#     a SYSTEM package (environment.systemPackages lands share/polkit-1 in the system
#     profile); a Home Manager user package would not register the policy, so this is a
#     nixos-class module, not an apps/ Home Manager one (contrast README.md §6 "keep user
#     software at the user level": this one genuinely must be system-wide).
#   - wev: Wayland event viewer. Prints the precise keysym (Super_L, Alt_L, ...) for events
#     while its window is focused. Zero privileges; the exact-name complement to the overlay.
#
# Diagnostic by intent: leave it enabled only while dialing in the keymap, then flip off.
{
  flake.modules.nixos.keyboard-monitor =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.desktop.keyboardMonitor;
    in
    {
      options.my.desktop.keyboardMonitor.enable =
        lib.mkEnableOption "on-screen keyboard input monitor (showmethekey + wev) for inspecting key/modifier events";

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [
          pkgs.showmethekey # on-screen overlay; uses pkexec + polkit to read /dev/input
          pkgs.wev # terminal keysym inspector (focused window only)
        ];
      };
    };
}
