# The QML apps group: every custom QML app and plugin widget in one draggable run.
#
# The seven widgets this repo builds itself — Airlock, Disk Manager, Display Manager,
# NixOS Manager, Workspace Layout, backup status, colorpicker — sit as one contiguous
# run in the bar's right cluster, the way the tray groups Steam and Bitwarden: these
# are real programs running in the background, and the group is the one place a hand
# goes for them. Excluded on purpose: the desktops widget (left side of the cluster,
# a different job) and the privacy dot (pinned leftmost by its own module).
#
# ORDER IS AUTHORED BY DRAGGING, POSITION AND MEMBERSHIP BY THIS FILE.
#
# Noctalia's Bar settings tab already drag-reorders widgets (NSectionEditor upstream,
# no patch needed) — what upstream loses is the result, because this repo's oneshots
# re-assert widget order on every login. So the same split as noctalia-tray-order/:
#
# - `state/order.json` in this feature directory holds the group's left-to-right
#   order. ~/.config/noctalia/apps-group is an out-of-store symlink to state/, so the
#   capture below writes straight into the working tree: version controlled,
#   diffable, transportable (README.md §6.3). The DIRECTORY is linked, not the file,
#   so a temp-file-and-rename write lands in the repo instead of severing a file
#   symlink. It travels honestly — widget ids, no monitors or pixels — and like a
#   tray drag it exists only on this disk until committed.
#
# - A path unit watches settings.json. Any change (a drag in the Bar settings tab,
#   but also every other Noctalia edit; the jq is cheap enough not to care) runs a
#   capture that extracts the group members' relative order from the bar and writes
#   it to order.json when it differs. Only the RELATIVE order among members is
#   recorded: dragging a member out of the run, or a foreigner into it, changes
#   nothing here and is undone at the next login.
#
# - A login oneshot re-asserts the run: contiguous, ordered per order.json (members
#   the file does not name append in the declared order, so a new app lands at the
#   end rather than jumping into the middle), anchored immediately LEFT of the
#   keybind cheatsheet — the head of noctalia-bar-order.nix's declared tail — and
#   appearing nowhere else. Editing order.json by hand applies at the next login or
#   `systemctl --user restart noctalia-apps-group`.
#
# No loop: the oneshot writes settings.json, which triggers the capture, which finds
# the file already agrees and exits without writing.
#
# The group also LOOKS like one: plugin/GroupCapsule.qml, symlinked into every
# member's plugin directory (below), reshapes each member's capsule so the run
# renders as a single pill — the way the Tray draws one capsule behind however many
# programs show an icon — instead of seven adjacent circles.
#
# Each app module still ensures its own PRESENCE (enable in plugins.json, exist
# somewhere in the right cluster) so it reads whole on its own; this module owns
# POSITION and ORDER, and runs After all of them plus the bar-order tail pin so the
# run lands in a settled cluster. Same jq-merge contract as the dock, clock, and
# bar-order (README.md §6.3): wait for the file, exit early when correct, write
# through a temp file, give up quietly if Noctalia never creates it.
#
# Gated on the niri desktop; the osConfig read uses an `or` default for the
# standalone Home Manager path (README.md §5.4).
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # Group membership, and the fallback order when the state file is absent or
      # does not name a member. Left to right.
      groupIds = [
        "plugin:sc-airlock"
        "plugin:sc-disk-manager"
        "plugin:sc-display-manager"
        "plugin:sc-nixos-manager"
        "plugin:sc-wslayout"
        "plugin:sc-backup-status"
        "plugin:sc-colorpicker-status"
      ];

      placeAppsGroup = pkgs.writeShellApplication {
        name = "noctalia-place-apps-group";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          orderfile="$HOME/.config/noctalia/apps-group/order.json"
          group='${builtins.toJSON groupIds}'

          # Desired order: the state file filtered to known members, then members the
          # file does not name in declared order. An unreadable or half-written file
          # falls back to the declared order outright.
          if ! desired="$(jq -ce --argjson group "$group" '
                select(type == "array")
                | (map(strings) | map(select(. as $i | ($group | index($i)) != null))) as $f
                | $f + ($group | map(select(. as $i | ($f | index($i)) == null)))
              ' "$orderfile" 2>/dev/null)"; then
            desired="$group"
          fi

          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              # Correct means: the run sits immediately left of the cheatsheet, in
              # this order, each member exactly once in right and nowhere else.
              if jq -e --argjson want "$desired" '
                    ([.bar.widgets.right[]? | .id]) as $r
                    | ($want | length) as $k
                    | ($r | index("plugin:keybind-cheatsheet")) as $ci
                    | $ci != null and $ci >= $k
                      and ($r[($ci - $k):$ci] == $want)
                      and ([.bar.widgets.left[]?, .bar.widgets.center[]?]
                             | map(select(.id as $i | ($want | index($i)) != null)) | length == 0)
                      and ([.bar.widgets.right[]?]
                             | map(select(.id as $i | ($want | index($i)) != null)) | length == $k)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              # Lift each member out of whichever cluster holds it, keeping its
              # settings object, drop every copy, then insert the run before the
              # cheatsheet (append at the end if the cheatsheet is somehow gone).
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --argjson want "$desired" '
                   def strip($o): map(select(.id as $i | ($o | index($i)) == null));
                   ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]) as $all
                   | ($want | map(. as $id | (($all | map(select(.id == $id)))[0] // {"id": $id}))) as $run
                   | (((.bar.widgets.right // []) | strip($want))) as $rest
                   | ($rest | map(.id) | index("plugin:keybind-cheatsheet")) as $ci
                   | .bar.widgets.left   = ((.bar.widgets.left   // []) | strip($want))
                   | .bar.widgets.center = ((.bar.widgets.center // []) | strip($want))
                   | .bar.widgets.right  = (if $ci == null then $rest + $run
                                            else $rest[:$ci] + $run + $rest[$ci:] end)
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

      captureAppsGroupOrder = pkgs.writeShellApplication {
        name = "noctalia-apps-group-capture";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          orderfile="$HOME/.config/noctalia/apps-group/order.json"
          group='${builtins.toJSON groupIds}'

          if [ ! -f "$settings" ]; then
            exit 0
          fi

          # The members as the bar shows them now, all three clusters in visual
          # order. None present (shell mid-rewrite, plugins off) is not worth
          # erasing the file over.
          if ! current="$(jq -ce --argjson group "$group" '
                [.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                | map(.id) | map(select(. as $i | ($group | index($i)) != null))
                | select(length > 0)
              ' "$settings" 2>/dev/null)"; then
            exit 0
          fi

          if ! prev="$(jq -ce 'select(type == "array") | map(strings)' "$orderfile" 2>/dev/null)"; then
            prev='[]'
          fi

          # Keep entries for members not currently in the bar, so an order survives
          # a plugin being toggled off and is still there when it comes back.
          merged="$(jq -cn --argjson cur "$current" --argjson prev "$prev" \
            '$cur + ($prev | map(select(. as $i | ($cur | index($i)) == null)))')"

          if [ "$merged" = "$(jq -c . "$orderfile" 2>/dev/null || true)" ]; then
            exit 0
          fi

          # Temp-and-rename INSIDE the linked directory, so the write is atomic and
          # still lands in the repo (the reason state/ is linked as a directory).
          tmp="$(mktemp "$orderfile.XXXXXX")"
          printf '%s\n' "$merged" > "$tmp"
          mv "$tmp" "$orderfile"
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        xdg.configFile =
          {
            "noctalia/apps-group".source =
              config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/noctalia-apps-group/state";
          }
          # The group's shared pill shape (plugin/GroupCapsule.qml), linked into
          # every member's plugin directory: a Noctalia plugin resolves QML types
          # only from its own directory, so seven links to one source file is what
          # lets the members share the implementation. Declared HERE rather than in
          # each member's module because the look belongs to the group, and because
          # one list beside groupIds is easier to keep in step than seven scattered
          # lines. Adding a member: groupIds above, memberIds in GroupCapsule.qml,
          # and the plugin dir name here.
          // builtins.listToAttrs (
            map
              (plugin: {
                name = "noctalia/plugins/${plugin}/GroupCapsule.qml";
                value.source =
                  config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/noctalia-apps-group/plugin/GroupCapsule.qml";
              })
              [
                "sc-airlock"
                "sc-disk-manager"
                "sc-display-manager"
                "sc-nixos-manager"
                "sc-wslayout"
                "sc-backup-status"
                "sc-colorpicker-status"
              ]
          );

        systemd.user.services.noctalia-apps-group = {
          Unit = {
            Description = "Group the QML app widgets in the Noctalia bar (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            # After every member's presence oneshot and the bar-order tail pin, so
            # the run is inserted into a settled cluster. Ordering-only for the
            # members (no Requires): a missing unit is simply skipped.
            After = [
              "noctalia-shell.service"
              "noctalia-bar-order.service"
              "noctalia-airlock.service"
              "noctalia-disk-manager.service"
              "noctalia-display-manager.service"
              "noctalia-nixos-manager.service"
              "noctalia-wslayout.service"
              "noctalia-backup-status.service"
              "noctalia-colorpicker-status.service"
            ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${placeAppsGroup}/bin/noctalia-place-apps-group";
          };
        };

        # The capture pair: the path unit fires the service on any settings.json
        # change; the service records the group's order back into the repo.
        systemd.user.paths.noctalia-apps-group-capture = {
          Unit = {
            Description = "Watch Noctalia settings for QML apps group reorders (niri session)";
            PartOf = [ "noctalia-shell.service" ];
          };
          Path.PathModified = "%h/.config/noctalia/settings.json";
          Install.WantedBy = [ "noctalia-shell.service" ];
        };
        systemd.user.services.noctalia-apps-group-capture = {
          Unit.Description = "Record the QML apps group bar order into the nixos repo";
          Service = {
            Type = "oneshot";
            ExecStart = "${captureAppsGroupOrder}/bin/noctalia-apps-group-capture";
          };
        };
      };
    };
}
