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
        };
      };
    };
}
