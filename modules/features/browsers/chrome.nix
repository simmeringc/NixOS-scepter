# Google Chrome (official, proprietary) + the Bitwarden extension. The only browser on this
# machine, and the default handler for the web MIME types. Cross-layer feature in one file:
# the user-level half installs the browser; the system-level half force-installs the
# extension.
#
# Why the split: Google Chrome on Linux loads extensions only from a system-managed
# enterprise policy directory (/etc/opt/chrome/policies/managed), which Home Manager cannot
# write. Its programs.google-chrome.extensions option even asserts against being set on
# Linux for exactly this reason. So the package goes in at the user level and the extension
# goes in as a NixOS managed-policy file.
#
# Why Chrome and not Firefox: WebHID decided it. Firefox does not implement the API and has
# no plan to, and the hardware here is configured through it -- the NuPhy keyboard's
# configurator at nuphy.io is the case that forced a second browser to exist at all. Running
# two browsers to cover one API meant two profiles, two extension stores and two sets of
# defaults for one person's browsing, so Firefox was removed 2026-08-23 and Chrome took the
# whole job. See subsystems/browsers/2026-08-23_chrome-only.md.
#
# Unfree license, permitted by nixpkgs.config.allowUnfree (base/nix.nix).
#
# The default-browser half is not here. Chrome claims the web types through its own desktop
# entry, and which claimant wins is a MIME question rather than a package one, so the pin
# lives with the other pins in desktop/mime.nix.
#
# Gated on the graphical role, both halves: HM reads osConfig.my.roles.graphical, NixOS
# reads config.my.roles.graphical. See profiles/profiles.nix.
{
  # User: the browser itself. Prefer the programs.* module over a bare package;
  # it provides the package and writes Chrome's config. extensions is intentionally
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
