# Buzz team chat (user app): Block's open-source Slack/GitHub alternative (buzz.xyz)
# where AI agents sit in channels as members. Account and settings are app-managed.
# Not in nixpkgs yet (released 2026-07), so packaged here from the upstream .deb release:
# it holds the Tauri GUI (buzz-desktop) plus static CLI helpers (buzz, buzz-agent, ...),
# and autoPatchelfHook links the GUI against nixpkgs' WebKitGTK/GTK3. The AppImage was
# tried first and does not work here: it bundles neither WebKitGTK nor its Ubuntu dep
# tree, so the FHS env would have to chase dozens of Ubuntu sonames (icu74, jpeg8, ...).
# To bump: update version, then refresh hash with
#   nix store prefetch-file <release .deb url>   (tags are desktop-vX.Y.Z).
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
      buzz = pkgs.stdenv.mkDerivation (finalAttrs: {
        pname = "buzz";
        version = "0.5.7";

        src = pkgs.fetchurl {
          url = "https://github.com/block/buzz/releases/download/desktop-v${finalAttrs.version}/Buzz_${finalAttrs.version}_amd64.deb";
          hash = "sha256-BZEr5oOc6gsSHAOBqc5fn5mbnhI7vAnbDuXJfyaSiJo=";
        };

        nativeBuildInputs = with pkgs; [
          dpkg
          autoPatchelfHook
          wrapGAppsHook3 # gsettings schemas + GIO/GStreamer paths for the WebKit GUI
        ];

        # buzz-desktop's linked deps (the other bins are static). glib-networking is
        # not linked but required at runtime: it is libsoup's TLS backend, and without
        # it every HTTPS request from the webview fails. The GStreamer set is likewise
        # runtime-only, for WebKit media (Buzz has voice channels); base provides the
        # appsink element WebKit hard-requires, good/bad the usual codecs.
        buildInputs = with pkgs; [
          alsa-lib
          cairo
          gdk-pixbuf
          glib
          glib-networking
          gsettings-desktop-schemas
          gst_all_1.gstreamer
          gst_all_1.gst-plugins-base
          gst_all_1.gst-plugins-good
          gst_all_1.gst-plugins-bad
          gtk3
          libsoup_3
          openssl
          stdenv.cc.cc.lib
          webkitgtk_4_1
        ];

        unpackCmd = "dpkg-deb -x $curSrc source";
        sourceRoot = "source";

        # The deb's usr/ tree is already FHS-shaped (bin/, share/applications with
        # Exec=buzz-desktop, share/icons); it maps straight onto $out.
        installPhase = ''
          runHook preInstall
          mkdir -p $out
          cp -r usr/* $out/
          runHook postInstall
        '';

        # WebKitGTK's DMABUF renderer misbehaves under the NVIDIA driver. Force the
        # shared-memory transport instead; this is upstream Buzz's own recommendation
        # (its log warns that the blunter WEBKIT_DISABLE_DMABUF_RENDERER=1 can
        # segfault current WebKitGTK). Costs some rendering perf, works on every GPU.
        preFixup = ''
          gappsWrapperArgs+=(--set WEBKIT_DMABUF_RENDERER_FORCE_SHM 1)
        '';
      });
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ buzz ];
      };
    };
}
