# Grok Bot (xAI): desktop agents that sign in to your tools and hand back finished work.
# Sits beside claude/claude-desktop.nix as the other vendor GUI agent. Not in nixpkgs, so it
# is built here from the upstream .deb the same way: dpkg-extract, autoPatchelf the bundled
# Electron, wrap. Using it needs a Cursor account on SuperGrok Heavy, Cursor Ultra, or
# Cursor Teams Premium; without one the app is only a login screen.
#
# Upstream ships everything under the internal codename "sand": the binary, the .desktop
# file, the icon, and the sand:// scheme the sign-in callback returns through. Only the
# command is renamed to grok-bot, so both names appear below on purpose. Leave the desktop
# file named sand.desktop and its MimeType alone; that entry is what associates the
# sand:// callback with this app.
#
# Version bumps are manual and need TWO values, because the Linux download path is keyed by
# build commit while mac and windows use the version directory. Both live in the download
# map in the product page's JS, which the site serves only to a browser user agent:
#   UA='Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0'
#   curl -sA "$UA" https://x.ai/bot | rg -o '/_next/static/chunks/[^"]+' \
#     | xargs -I{} curl -sA "$UA" "https://x.ai{}" \
#     | rg -o 'a="[0-9.]+",r="[^"]+",n="[0-9a-f]+"' | sort -u
# a is the version, n is the commit. Then refresh the hash with
#   nix store prefetch-file <the assembled url>
#
# Notes:
#   - chrome-sandbox ships non-suid; Chromium falls back to the user-namespace sandbox,
#     which NixOS allows by default (security/hardening.nix does not restrict userns).
#   - StartupWMClass is corrected to grok-bot. Electron takes the Wayland app_id from the
#     command name, so upstream's "Grok Bot" matches no window and a bar keyed on app_id
#     shows no icon for it.
#   - Wayland is forced, not hinted, per the bitwarden/tradingview/claude-desktop precedent
#     (--ozone-platform=auto picked x11 under niri when tested there).
#   - Account and settings are app-managed under ~/.config/Grok Bot, so nothing here
#     declares them (README.md §6.3).
#
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.grok-bot =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      grok-bot = pkgs.stdenv.mkDerivation (finalAttrs: {
        pname = "grok-bot";
        version = "0.16.0";

        # The commit in the path is not derivable from the version; see the bump recipe above.
        src = pkgs.fetchurl {
          url = "https://downloads.cursor.com/sand/stable/076e9d4bf42abbfa576702aea18ddbc49d9d3ab5/linux/x64/Grok_Bot_${finalAttrs.version}.deb";
          hash = "sha256-mdizlmQZQbpLiJp5HpMGc3s5jAw5NPY6lUVDCRAZK8w=";
        };

        nativeBuildInputs = with pkgs; [
          dpkg
          autoPatchelfHook
          makeWrapper
          wrapGAppsHook3
        ];

        # The usual Chromium runtime set. libxscrnsaver and libsecret come from the deb's
        # own Depends: the first for idle detection, the second for the login keyring.
        buildInputs = with pkgs; [
          alsa-lib
          atk
          at-spi2-core
          cairo
          cups
          dbus
          expat
          glib
          gtk3
          libdrm
          libgbm
          libsecret
          libuuid
          libx11
          libxcb
          libxcomposite
          libxdamage
          libxext
          libxfixes
          libxkbcommon
          libxrandr
          libxscrnsaver
          libxtst
          nspr
          nss
          pango
          stdenv.cc.cc.lib
        ];

        # dlopened at runtime, not in any DT_NEEDED; autoPatchelf adds these to the rpath.
        runtimeDependencies = with pkgs; [
          (lib.getLib systemd)
          libglvnd
          libnotify
          pipewire
          pulseaudio
          wayland
        ];

        # Not dpkg -x: the deb carries chrome-sandbox with a setuid mode bit that tar cannot
        # apply inside the build sandbox. Strip modes on extraction; the suid helper is dead
        # weight anyway (see the chrome-sandbox note above).
        unpackPhase = ''
          runHook preUnpack
          dpkg-deb --fsys-tarfile $src | tar -x --no-same-owner --no-same-permissions
          runHook postUnpack
        '';

        # The app tree lands in $out/lib/grok-bot rather than keeping the deb's "Grok Bot"
        # directory, so no store path in a wrapper or rpath contains a space.
        installPhase = ''
          runHook preInstall
          mkdir -p $out/bin $out/lib $out/share
          cp -r "opt/Grok Bot" $out/lib/grok-bot
          cp -r usr/share/applications usr/share/icons $out/share/
          substituteInPlace $out/share/applications/sand.desktop \
            --replace-fail '"/opt/Grok Bot/sand"' 'grok-bot' \
            --replace-fail 'StartupWMClass=Grok Bot' 'StartupWMClass=grok-bot'
          runHook postInstall
        '';

        # The .desktop Exec becomes a bare "grok-bot %U": resolved via PATH to this wrapper,
        # so the file needs no store-path substitution. gappsWrapperArgs is folded in by hand
        # (dontWrapGApps) so the binary is wrapped exactly once. xdg-utils is on PATH so the
        # bot can hand links it opens back to the desktop's default browser.
        dontWrapGApps = true;
        preFixup = ''
          makeWrapper $out/lib/grok-bot/sand $out/bin/grok-bot \
            "''${gappsWrapperArgs[@]}" \
            --prefix PATH : ${lib.makeBinPath [ pkgs.xdg-utils ]} \
            --add-flags "--ozone-platform=wayland --enable-features=UseOzonePlatform"
        '';

        meta = {
          description = "Grok Bot desktop agent";
          homepage = "https://x.ai/bot";
          license = lib.licenses.unfree;
          platforms = [ "x86_64-linux" ];
          mainProgram = "grok-bot";
        };
      });
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ grok-bot ];
      };
    };
}
