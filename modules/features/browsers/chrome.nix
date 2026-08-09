# Google Chrome (official, proprietary) + the Bitwarden extension. Cross-layer feature in
# one file (README.md §5.3): the user-level half installs the browser; the system-level
# half force-installs the extension.
#
# Why the split: Google Chrome on Linux loads extensions only from a system-managed
# enterprise policy directory (/etc/opt/chrome/policies/managed), which Home Manager cannot
# write. Its programs.google-chrome.extensions option even asserts against being set on
# Linux for exactly this reason. So the package goes in at the user level and the extension
# goes in as a NixOS managed-policy file.
#
# Why Chrome at all: it is Chromium-with-WebHID, needed for tools Firefox cannot run (no
# WebHID in Firefox). The motivating case is the NuPhy keyboard configurator at nuphy.io.
# Unfree license, permitted by nixpkgs.config.allowUnfree (base/nix.nix).
#
# Gated on the graphical role, both halves: HM reads osConfig.my.roles.graphical, NixOS
# reads config.my.roles.graphical. See profiles/profiles.nix.
{
  # User: the browser itself. Prefer the programs.* module over a bare package (README.md
  # §6.3); it provides the package and writes Chrome's config. extensions is intentionally
  # not set here (unusable on Linux, see header); the extension comes from the policy below.
  flake.modules.homeManager.chrome =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.google-chrome.enable = true;
      };
    };

  # System: force-install the Bitwarden extension via a Chrome managed policy. Chrome reads
  # /etc/opt/chrome/policies/managed/*.json on Linux; ExtensionInstallForcelist auto-installs
  # and pins each "<id>;<update-url>". nngceckbapebfimnlniiiahkandclblb = Bitwarden Password
  # Manager (the official Chrome Web Store extension).
  flake.modules.nixos.chrome =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        environment.etc."opt/chrome/policies/managed/bitwarden.json".text = builtins.toJSON {
          ExtensionInstallForcelist = [
            "nngceckbapebfimnlniiiahkandclblb;https://clients2.google.com/service/update2/crx"
          ];
        };
      };
    };
}
