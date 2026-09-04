# Grok Bot (xAI): desktop agents that sign in to your tools and hand back finished work.
# Sits beside claude/claude-desktop.nix as the other vendor GUI agent. Not in nixpkgs, so it
# is built here from the upstream .deb the same way: dpkg-extract, autoPatchelf the bundled
# Electron, wrap. Using it needs a Cursor account on SuperGrok Heavy, Cursor Ultra, or
# Cursor Teams Premium; without one the app is only a login screen.
#
# Upstream's internal codename "sand" is mostly gone since 0.39.0: the binary, the
# .desktop file and the icon are all named grok-bot now, and the desktop entry already
# carries `Exec=grok-bot %U` and `StartupWMClass=grok-bot`. What remains of it is the
# application directory, still `opt/Grok Bot`, and the sand:// scheme kept beside
# grokbot:// in the entry's MimeType: the sign-in callback may return through either, so
# leave that line alone.
#
# Version bumps are manual. Since 2026-09 the product page links Cursor's update API, which
# redirects to the versioned .deb; the redirect target is the URL to pin, since the API
# path carries an opaque build id and moves. The map (one entry per platform) lives in
# the page's JS, served only to a browser user agent:
#   UA='Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0'
#   curl -sA "$UA" https://x.ai/bot | grep -oE '/_next/static/chunks/[^"]+' | sort -u \
#     | xargs -I{} curl -sA "$UA" "https://x.ai{}" | grep -oE 'linuxDebX64:`[^`]*`'
#   curl -sI "https://api2.cursor.sh/updates/download/stable/linux-x64/grok-bot-<id>" | grep -i location
# The location is the url below (commit directory, version in the file name); then
#   nix store prefetch-file <that url>
# The earlier path (downloads.cursor.com/sand/.../Grok_Bot_<v>.deb) went 403 on 2026-09-03
# and the runbook's failure table records the day it did.
#
# Notes:
#   - chrome-sandbox ships non-suid; Chromium falls back to the user-namespace sandbox,
#     which NixOS allows by default (security/hardening.nix does not restrict userns).
#   - StartupWMClass=grok-bot, asserted at install. Electron takes the Wayland app_id from
#     the command name, so a class of "Grok Bot" (the sand-era value) matched no window and
#     a bar keyed on app_id showed no icon for it.
#   - Wayland is forced, not hinted, per the bitwarden/tradingview/claude-desktop precedent
#     (--ozone-platform=auto picked x11 under niri when tested there).
#   - Account and settings are app-managed under ~/.config/Grok Bot, so nothing here
#     declares them.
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
        version = "0.39.0";

        # The commit in the path is not derivable from the version; see the bump recipe above.
        src = pkgs.fetchurl {
          url = "https://downloads.cursor.com/grokbot/stable/d8bc9c753edddb313047c9c69b480b7f8f321087/linux/x64/grok-bot_${finalAttrs.version}_amd64.deb";
          hash = "sha256-rkmK2vcfn/FzSnhhY8WAf6UBZay1qhArto9D6tlt5P4=";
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
          # The entry ships with a bare `grok-bot %U` and the right window class since
          # 0.39.0; the substitutions the sand-era entry needed are gone. Assert the two
          # lines this module relies on, so a future rename fails the build loudly.
          grep -q '^Exec=grok-bot %U$' $out/share/applications/grok-bot.desktop
          grep -q '^StartupWMClass=grok-bot$' $out/share/applications/grok-bot.desktop
          runHook postInstall
        '';

        # The .desktop Exec is a bare "grok-bot %U": resolved via PATH to this wrapper,
        # so the file needs no store-path substitution. gappsWrapperArgs is folded in by hand
        # (dontWrapGApps) so the binary is wrapped exactly once. xdg-utils is on PATH so the
        # bot can hand links it opens back to the desktop's default browser.
        dontWrapGApps = true;
        preFixup = ''
          makeWrapper $out/lib/grok-bot/grok-bot $out/bin/grok-bot \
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
