# Noctalia bar media widget: sit it in the right cluster, between the privacy dot and the
# tray.
#
# MediaMini is Noctalia's MPRIS controller. It follows ONE player at a time, the one
# MediaService.currentPlayer resolves to: any player actually playing wins, otherwise
# audio.preferredPlayer, otherwise the first player that registered. So it is not a list of
# everything making sound, it is the handle on whatever most recently mattered. It stays put
# while paused (hideWhenIdle false) and disappears only when no MPRIS player exists at all
# (hideMode "hidden"), which is why a browser tab parked on a paused video keeps it on the
# bar.
#
# It shipped on the LEFT, beside the workspaces, where a title that changes with every track
# shoves the workspace pills sideways. The right cluster is where the status widgets live and
# where a variable-width one costs nothing, so it goes:
#
#   privacy dot | media | tray | backup status | airlock | ...
#
# Anchored to the privacy dot rather than to an index, for the reason noctalia-tray.nix records:
# the head of that cluster is assembled by each widget prepending itself as its service
# starts, so an absolute position is only ever whatever the service order happened to be that
# login. With no privacy dot on the bar the media widget falls back to the head of the
# cluster. noctalia-tray.nix then anchors the tray to THIS widget, falling back to the dot, so
# both land in one pass and neither drags the other around on the next login.
#
# Placement only. Every MediaMini setting (album art, progress ring, max width, scrolling
# mode) stays app-managed, the call noctalia-clock.nix makes in reverse: that file declares a
# widget's settings and declines to move it, this one moves a widget and declines to declare
# its settings. A bar with no MediaMini is nothing to do rather than something to create.
#
# Same jq-merge contract as the clock, tray and dock (README.md §6.3): wait for Noctalia to
# create the file, exit early when already correct, write through a temp file for atomicity,
# give up quietly if it never appears. The repo wins on every login, so move this widget here
# rather than by dragging it in Noctalia's Bar settings, because a drag is reasserted at the
# next login. Gated on the niri desktop; the osConfig read uses an `or` default for the
# standalone Home Manager path (README.md §5.4).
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

      # The widget this one sits directly to the right of.
      mediaAnchor = "plugin:sc-privacy-dot";

      setNoctaliaMedia = pkgs.writeShellApplication {
        name = "noctalia-set-media";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          anchor='${mediaAnchor}'

          # Both jq programs are inline rather than held in shell variables, for the reason
          # noctalia-bar-order.nix records: a single-quoted program containing $vars trips
          # SC2016 when assigned, which writeShellApplication treats as a build failure.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              # Correct means: no MediaMini anywhere (nothing to do), or exactly one, in the
              # right cluster, immediately after the anchor — or at the head of it when the
              # anchor is absent. Checking the neighbour rather than an index is what makes
              # this survive widgets appearing to the left of the anchor.
              if [ "$(jq --arg anchor "$anchor" -r '
                     ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                        | map(select(.id == "MediaMini")) | length) as $total
                     | if $total == 0 then true else
                         ([.bar.widgets.left[]?, .bar.widgets.center[]?]
                            | map(select(.id == "MediaMini")) | length) as $strays
                         | [.bar.widgets.right[]? | .id] as $ids
                         | ($ids | index($anchor)) as $ai
                         | ($ids | index("MediaMini")) as $mi
                         | ($strays == 0)
                           and ($total == 1)
                           and (if $ai == null then $mi == 0 else $mi == ($ai + 1) end)
                       end
                   ' "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              # Lift MediaMini out of whichever cluster holds it, settings object intact,
              # then reinsert it just after the anchor.
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --arg anchor "$anchor" '
                   def strip: map(select(.id != "MediaMini"));
                   ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                      | map(select(.id == "MediaMini"))) as $found
                   | if ($found | length) == 0 then .
                     else
                       ($found[0]) as $w
                       | .bar.widgets.left   = ((.bar.widgets.left   // []) | strip)
                       | .bar.widgets.center = ((.bar.widgets.center // []) | strip)
                       | .bar.widgets.right  = ((.bar.widgets.right  // []) | strip)
                       | .bar.widgets.right  = (
                           .bar.widgets.right as $r
                           | ($r | map(.id) | index($anchor)) as $i
                           | if $i == null then [$w] + $r
                             else $r[0:($i + 1)] + [$w] + $r[($i + 1):]
                             end)
                     end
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
        systemd.user.services.noctalia-media = {
          Unit = {
            Description = "Place the Noctalia bar media widget beside the tray (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
            # After the widgets that prepend themselves to the head of the right cluster, so
            # the anchor is in place before this reads it, and BEFORE noctalia-tray.service,
            # which anchors the tray to this widget. Ordering deps on absent units are
            # ignored by systemd, so this stays valid if one of them is switched off.
            After = [
              "noctalia-shell.service"
              "noctalia-privacy-indicator.service"
              "noctalia-backup-status.service"
              "noctalia-airlock.service"
            ];
            Before = [ "noctalia-tray.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaMedia}/bin/noctalia-set-media";
          };
        };
      };
    };
}
