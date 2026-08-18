# Firefox (user-level, via Home Manager). Moved off the system-level NixOS
# programs.firefox so the browser and its profile config live in the user environment
# alongside the other apps. Gated on the graphical role (GUI app); reads it via osConfig.
# See profiles/profiles.nix.
#
# Bitwarden is used as the browser extension (not a desktop app; see the password-manager
# decision and passwords/keepassxc.nix). It is installed declaratively through Firefox's
# enterprise policy engine (policies.ExtensionSettings), which fetches the signed .xpi from
# addons.mozilla.org at activation. This avoids pulling in the NUR firefox-addons input just
# for one extension; the trade-off is the extension is not pinned in the Nix store (it
# auto-updates from AMO like a normally-installed add-on). force_installed keeps it present
# and unremovable from the Firefox UI, which is the declarative intent (switch to
# normal_installed to allow toggling it off).
#
# The picture-in-picture pref below rides the same policy engine rather than a declared
# profile: Firefox's Preferences policy accepts any pref under a fixed prefix allowlist,
# and "media." is on it (allowedPrefixes in browser/omni.ja, checked against 153.0.3).
# Declaring programs.firefox.profiles just to set one pref would put this module in charge
# of profiles.ini and the whole profile directory, which is a much larger claim than one
# default is worth. See subsystems/window-management/2026-08-17_media-pip-across-workspaces.md.
{
  flake.modules.homeManager.firefox =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.firefox = {
          enable = true;

          # Bitwarden password manager. The key is Bitwarden's Firefox add-on UUID.
          policies.ExtensionSettings."{446900e4-71c2-419f-a6a7-df9c091e268b}" = {
            install_url = "https://addons.mozilla.org/firefox/downloads/latest/bitwarden-password-manager/latest.xpi";
            installation_mode = "force_installed";
          };

          # Picture-in-picture opens ITSELF when you switch away from a tab playing video,
          # which is the macOS behaviour and the only PiP default Firefox 153 ships wrong for
          # it (false; keyboard-controls, display-text-tracks, auto-close and the urlbar
          # button are all already true, so setting them here would be noise).
          #
          # Status "default" and not "locked": this sets what the pref starts as and leaves
          # about:config and the PiP UI free to change it. A locked pref is for policy, and
          # this is a preference.
          #
          # niri does the other half. config.kdl floats the resulting window and
          # desktop/niri/sticky-windows/ keeps it on the lane you are looking at.
          policies.Preferences."media.videocontrols.picture-in-picture.enable-when-switching-tabs.enabled" = {
            Value = true;
            Status = "default";
          };
        };
      };
    };
}
