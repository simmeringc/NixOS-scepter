# Buzz team chat (user app): Block's open-source Slack/GitHub alternative (buzz.xyz)
# where AI agents sit in channels as members. Account and settings are app-managed.
# Not in nixpkgs yet (released 2026-07), so packaged here from the upstream AppImage.
# To bump: update version, then refresh hash with
#   nix store prefetch-file <release .AppImage url>   (tags are desktop-vX.Y.Z).
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.buzz =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      pname = "buzz";
      version = "0.5.7";
      src = pkgs.fetchurl {
        url = "https://github.com/block/buzz/releases/download/desktop-v${version}/Buzz_${version}_amd64.AppImage";
        hash = "sha256-xJ5xr3/I5ez+qMxlyc8iLS9ISx4SlHb3Z72yYNgccDc=";
      };
      # Extracted copy of the image, only so the .desktop entry and icons below can be
      # installed into $out; the app itself runs from the wrapped AppImage.
      appimageContents = pkgs.appimageTools.extract { inherit pname version src; };
      buzz = pkgs.appimageTools.wrapType2 {
        inherit pname version src;
        # Tauri app, so it renders through WebKitGTK. WebKitGTK's DMABUF renderer is
        # broken under the proprietary NVIDIA driver (blank/white window), a known
        # WebKitGTK issue rather than a Buzz one. Forcing the shared-memory path costs
        # some rendering performance but works on every GPU, so it is unconditional.
        profile = ''
          export WEBKIT_DISABLE_DMABUF_RENDERER=1
        '';
        extraInstallCommands = ''
          # Launcher entry and icons come from the image. Exec must be our wrapper
          # (bin/buzz), not the AppImage-internal binary name (buzz-desktop);
          # StartupWMClass stays buzz-desktop, matching the real window app-id.
          install -Dm444 ${appimageContents}/Buzz.desktop $out/share/applications/buzz.desktop
          substituteInPlace $out/share/applications/buzz.desktop \
            --replace-fail 'Exec=buzz-desktop' 'Exec=buzz'
          cp -r ${appimageContents}/usr/share/icons $out/share/
        '';
      };
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ buzz ];
      };
    };
}
