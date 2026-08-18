# Noctalia bar tray: render the status icons inline and sit them beside the privacy dot.
#
# Noctalia's Tray widget defaults to a drawer, so every status icon hides behind a chevron.
# Turning it off is what puts them on the bar: with drawerEnabled false, Tray.qml moves the
# whole set into the inline list and empties the dropdown. hidePassive stays false because a
# passive tray item is still an app worth seeing; the drawer is what is being removed here,
# not the icons.
#
# Placement is declared here rather than in noctalia-bar-order.nix, which owns only the TAIL of
# the right cluster and is written to coexist with widgets that place themselves. This is
# one of those, and it anchors the Tray immediately after the media widget:
#
#   privacy dot | media | tray | backup status | airlock | ...
#
# Anchored relative to a neighbour rather than by index, because the head of that cluster is
# built by each widget prepending itself as its service starts, so an absolute position is
# only ever whatever the service order happened to be that login. The anchor is a preference
# list, not one id: the media widget (placed by noctalia-media.nix) when it is on the bar, else
# the privacy dot, else the head of the cluster. A list rather than a single anchor is what
# keeps this idempotent — anchoring on the dot alone would drag the Tray back to the dot's
# right every login and leave noctalia-media.nix to push it out again, a fight that converges but
# rewrites the file twice for nothing.
#
# A bar with no Tray widget counts as nothing to do rather than something to create, the
# same call noctalia-clock.nix makes: this module declares how the tray behaves and where it
# goes, not whether the user has one.
#
# Same jq-merge contract as the clock and dock (README.md §6.3): wait for Noctalia to create
# the file, exit early when already correct, write through a temp file for atomicity, give
# up quietly if it never appears. The repo wins on every login, so change the tray here
# rather than in Noctalia's Tray settings or by dragging it, because either is reasserted at
# the next login. Gated on the niri desktop; the osConfig read uses an `or` default for the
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

      # The widget this one sits directly to the right of, best first. The first entry that
      # is actually in the right cluster wins; with none of them there the Tray goes to the
      # head of the cluster.
      trayAnchors = [
        "MediaMini"
        "plugin:sc-privacy-dot"
      ];

      # Every key the Tray Settings panel owns, so the whole panel is declared rather than
      # half-pinned. `pinned` is inert while the drawer is off (that branch shows everything
      # inline and never consults it) and is declared only to keep the panel whole;
      # `blacklist` still applies, since filtering happens before the drawer split.
      traySettings = {
        drawerEnabled = false; # the point: icons on the bar, not behind a chevron
        hidePassive = false; # a passive item is still an app worth seeing
        colorizeIcons = false;
        chevronColor = "none";
        blacklist = [ ];
        pinned = [ ];
      };

      setNoctaliaTray = pkgs.writeShellApplication {
        name = "noctalia-set-tray";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          tray='${builtins.toJSON traySettings}'
          anchors='${builtins.toJSON trayAnchors}'

          # Both jq programs are inline rather than held in shell variables, for the reason
          # noctalia-bar-order.nix records: a single-quoted program containing $vars trips
          # SC2016 when assigned, which writeShellApplication treats as a build failure.
          # (Keep the word shellcheck off the start of a comment line here: it is read as a
          # directive and fails the parse.)
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              # Correct means: exactly one Tray, in the right cluster, immediately after the
              # first anchor that is present (or at the head when none is), with settings
              # already applied. Checking the neighbour rather than an index is what makes
              # this survive widgets appearing to the left of the anchor.
              if [ "$(jq --argjson tray "$tray" --argjson anchors "$anchors" -r '
                     ([.bar.widgets.left[]?, .bar.widgets.center[]?]
                        | map(select(.id == "Tray")) | length) as $strays
                     | [.bar.widgets.right[]? | .id] as $ids
                     | [.bar.widgets.right[]? | select(.id == "Tray")] as $ws
                     | ($ws[0] // {}) as $w
                     | ([$anchors[] | . as $a | ($ids | index($a)) | select(. != null)][0]) as $ai
                     | ($ids | index("Tray")) as $ti
                     | ($strays == 0)
                       and (($ws | length) == 1)
                       and (if $ai == null then $ti == 0 else $ti == ($ai + 1) end)
                       and ($tray | to_entries | all(.[]; $w[.key] == .value))
                   ' "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              # Lift the Tray out of whichever cluster holds it, keeping its own settings
              # under the declared ones, then reinsert it just after the anchor.
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --argjson tray "$tray" --argjson anchors "$anchors" '
                   def strip: map(select(.id != "Tray"));
                   ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                      | map(select(.id == "Tray"))) as $found
                   | if ($found | length) == 0 then .
                     else
                       (($found[0]) + $tray) as $w
                       | .bar.widgets.left   = ((.bar.widgets.left   // []) | strip)
                       | .bar.widgets.center = ((.bar.widgets.center // []) | strip)
                       | .bar.widgets.right  = ((.bar.widgets.right  // []) | strip)
                       | .bar.widgets.right  = (
                           .bar.widgets.right as $r
                           | ($r | map(.id)) as $ids
                           | ([$anchors[] | . as $a | ($ids | index($a)) | select(. != null)][0]) as $i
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
        systemd.user.services.noctalia-tray = {
          Unit = {
            Description = "Set the Noctalia bar tray's display and position (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
            # After the widgets that prepend themselves to the head of the right cluster and
            # after noctalia-media.nix, so whichever anchor wins is in place before this reads
            # it. Ordering deps on absent units are ignored by systemd, so this stays valid
            # if one of them is switched off.
            After = [
              "noctalia-shell.service"
              "noctalia-privacy-indicator.service"
              "noctalia-backup-status.service"
              "noctalia-airlock.service"
              "noctalia-media.service"
            ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaTray}/bin/noctalia-set-tray";
          };
        };
      };
    };
}
