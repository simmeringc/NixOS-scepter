# One capsule height across the whole bar.
#
# The workspace pills are the bar's foundational size: every capsule — the desktop
# pill, the QML apps group, the tray, the stock circles, the clock — matches them.
# Two settings produce that, no patch:
#
# - bar.density = "compact": bar 25 logical, every capsuleHeight-derived element 21.
#   Chosen because it lands within 2px of the workspace pills' size (19), which is
#   the size that read right; everything else came DOWN to meet them.
# - The Workspace widget's pillSize = 1.0: pills exactly equal to the icon capsules,
#   one capsule height across the whole bar. 0.9 (pills 2px lighter) had a run first
#   and was overturned by request 2026-08-19: with labeled capsule-toned pills the
#   2px step read as a size mismatch rather than a proportion.
# - capsuleOpacity 1.0 (stock 0.6): fully opaque, by request. Translucent capsules
#   let the wallpaper tint each capsule differently — the same defect that forced
#   the workspace pills off low-alpha fills. The glyph half of the original weight
#   fix is noctalia-bar-glyphs/, a patch, hence a separate module.
# - fontScale 0.84: barFontSize drives every stock right-cluster text (clock, media,
#   system monitor), and at 1.0 those rendered ~19px of digit ink against the
#   workspace pills' 16px caps (pills size text explicitly at 0.50 * capsuleHeight
#   and ignore this knob). 0.84 is 16/19, measured; one knob normalizes every
#   barFontSize consumer to the pill band.
#
# Worth remembering why the mismatch was invisible in code: heights here are all
# RATIOS of capsuleHeight, so any element with its own ratio (pillSize 0.75) or its
# own idea of the base (our plugin roots, fixed separately in the plugins
# themselves) diverges silently. This module pins the two knobs that keep the
# ratios collapsed to one height.
#
# Same jq-merge contract as the dock, clock, and bar-order: wait
# for Noctalia to create the file, exit early when already correct, write through a
# temp file for atomicity, give up quietly if it never appears. The Workspace
# entry's OTHER settings are carried across untouched; a bar without a Workspace
# widget passes vacuously (presence is not this module's job). The repo wins on
# every login: change density here, not in Noctalia's Bar settings.
#
# Gated on the niri desktop; the osConfig read uses an `or` default for the
# standalone Home Manager path.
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

      setBarDensity = pkgs.writeShellApplication {
        name = "noctalia-set-bar-density";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"

          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    (.bar.density == "compact")
                    and (.bar.capsuleOpacity == 1.0)
                    and (.bar.fontScale == 0.84)
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                           | map(select(.id == "Workspace")) | all(.pillSize == 1.0))
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def fix: map(if .id == "Workspace" then .pillSize = 1.0 else . end);
                    .bar.density = "compact"
                    | .bar.capsuleOpacity = 1.0
                    | .bar.fontScale = 0.84
                    | .bar.widgets.left   = ((.bar.widgets.left   // []) | fix)
                    | .bar.widgets.center = ((.bar.widgets.center // []) | fix)
                    | .bar.widgets.right  = ((.bar.widgets.right  // []) | fix)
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
        systemd.user.services.noctalia-bar-density = {
          Unit = {
            Description = "Pin the Noctalia bar's capsule height system (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            # After the widget-array rewriters so this merge lands on their settled
            # file rather than racing their temp-and-rename writes. Ordering-only;
            # a missing unit is skipped.
            After = [
              "noctalia-shell.service"
              "noctalia-bar-order.service"
              "noctalia-apps-group.service"
            ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setBarDensity}/bin/noctalia-set-bar-density";
          };
        };
      };
    };
}
