# Fastmail desktop app (user app). Fastmail's own client, not a community wrapper:
# nixpkgs repackages the upstream AppImage from dl.fastmailcdn.com, so this is the same
# Electron build Fastmail ships. Unfree license, permitted globally by
# nixpkgs.config.allowUnfree in base/nix.nix.
#
# Package only, and deliberately so: the app is the Fastmail web app in its own window,
# so the account, the alias list, and every setting live server-side and are app-managed.
# There is nothing for accounts.email.* to declare, which is also why this is a separate
# module rather than a Fastmail entry in comms/thunderbird.nix. Thunderbird stays the
# consolidation point for the Google and iCloud accounts; sending as one of many aliases
# is the case the native client handles better than IMAP identities.
#
# The overlay is the price of that packaging. Fastmail's CDN serves only the current
# build and 404s every older one, so the moment nixpkgs' pin falls behind, the fetch
# fails and takes the whole rebuild with it (nixpkgs pinned 1.4.0; the CDN was already
# on 1.6.0). Hydra cannot cache around it either, being unfree. So the version is
# pinned here instead, overriding nixpkgs' sources.nix, and it must be bumped by hand
# each time Fastmail ships a release:
#
#   curl -fsS https://dl.fastmailcdn.com/desktop/production/linux/x64/latest-linux.yml
#   nix-hash --type sha512 --to-sri "<the sha512 field, verbatim>"
#
# The failure is loud and the fix is those two lines, so the rot is survivable; if it
# ever stops being worth the bump, the fallback is a Chrome --app window on
# https://app.fastmail.com, which is the same web app without the packaging.
{
  # Overlay is nixos-class because nixpkgs.overlays is a system option; Home Manager
  # reads the same pkgs set (useGlobalPkgs in mkHost.nix), so the package below picks it
  # up. Ungated: an overlay only redefines an attribute, and nothing evaluates it unless
  # the graphical role installs it.
  flake.modules.nixos.fastmail = _: {
    nixpkgs.overlays = [
      (_final: prev: {
        # nixpkgs' package.nix takes version and src from its own sources.nix rather than
        # from arguments, so .override cannot reach them and .overrideAttrs is too late
        # (the AppImage is extracted in a let binding, before mkDerivation). Calling the
        # platform builder directly is what is left: same file nixpkgs uses, our pin.
        fastmail-desktop = (prev.callPackage (prev.path + "/pkgs/by-name/fa/fastmail-desktop/linux.nix") {
          pname = "fastmail-desktop";
          version = "1.6.0";
          src = prev.fetchurl {
            url = "https://dl.fastmailcdn.com/desktop/production/linux/x64/com.fastmail.Fastmail-1.6.0.AppImage";
            hash = "sha512-jTksxRp9Sk122U3VSiy9TxlJ0ei4GkOs1JmkPgEHTJMExomdyadr2/SdcGvfDP/pk+o6SbyCtvfq0DB1W0gBfg==";
          };
          passthru = { };
          inherit (prev.fastmail-desktop) meta;
        }).overrideAttrs
          (_: {
            # nixpkgs deletes the bundled musl sharp modules before autoPatchelfHook runs,
            # because patchelf cannot resolve musl binaries. 1.6.0 ships only the glibc
            # ones (@img/ holds sharp-linux-x64 and sharp-libvips-linux-x64), so that rm
            # aborts the build on a missing path. Dropped rather than made conditional:
            # if a later release brings musl back, autoPatchelfHook fails loudly and this
            # is the line to restore.
            preFixup = "";
          });
      })
    ];
  };

  # Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
  flake.modules.homeManager.fastmail =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.fastmail-desktop ];
      };
    };
}
