# Bar background fully transparent, panels untouched.
#
# The bar is drawn over the wallpaper with no fill of its own: the capsules (lane pills,
# tray, clock) are the visible objects, and they are opaque by request
# (noctalia-bar-density.nix, capsuleOpacity 1.0). Two keys do this, and both are needed:
#
# - bar.useSeparateOpacity = true. Off (Noctalia's default), the bar is painted inside the
#   unified panel background at ui.panelBackgroundOpacity (0.93), and bar.backgroundOpacity
#   is not read at all (Modules/MainScreen/Backgrounds/AllBackgrounds.qml). This is the
#   gray strip that appeared on the 2026-09-03 fresh home: the value below was set, and
#   ignored, until this flag joined it.
# - bar.backgroundOpacity = 0. The bar's own layer, once separated.
# - general.enableBlurBehind = false. Noctalia asks the compositor to blur behind its
#   surfaces; niri has no blur, so the request paints as a flat tint over the whole bar
#   strip, a hard-edged ribbon that survives an opacity of 0. Off, the wallpaper shows
#   through untouched. Panels lose nothing: they never got blur on niri either.
#
# Panels (control center, launcher, notifications) keep the panel opacity; only the bar
# strip goes. Until 2026-09-03 this was clicked into Noctalia's UI and lived only in the
# home directory (noctalia-colorschemes.nix still called it app-managed); the reinstall
# lost it, so it is declared here.
#
# Same jq-merge contract as the dock (noctalia-dock.nix): wait for Noctalia to create the
# file, exit early when already correct, write through a temp file, give up quietly if it
# never appears. A change made in Noctalia's Bar settings is reasserted at the next login,
# so change the values here. Gated on the niri desktop; the osConfig read uses an `or`
# default for the standalone Home Manager path.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      setNoctaliaBarBackground = pkgs.writeShellApplication {
        name = "noctalia-set-bar-background";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"

          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    (.bar.useSeparateOpacity == true)
                    and (.bar.backgroundOpacity == 0)
                    and (.general.enableBlurBehind == false)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    .bar.useSeparateOpacity = true
                    | .bar.backgroundOpacity = 0
                    | .general.enableBlurBehind = false
                  ' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
                exit 0
              fi
              rm -f "$tmp"
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        systemd.user.services.noctalia-bar-background = {
          Unit = {
            Description = "Make the Noctalia bar background transparent (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaBarBackground}/bin/noctalia-set-bar-background";
          };
        };
      };
    };
}
