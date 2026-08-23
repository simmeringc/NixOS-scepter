# Sending a window to another workspace: it leaves, you stay, and a notification says
# where it went.
#
# niri's own `move-column-to-workspace` takes the focus with the column, which is the
# opposite of what this desktop does one level up: the desktops plugin's Mod+Alt+Shift+N
# sends a window to another desktop with `--focus false`, so the window vanishes and you
# keep working where you were. The numbered lane binds (Mod+Shift+1-9 and Mod+Shift+0 for
# the tenth) now do the same thing, by preference: sending something away and being taken
# away with it are two different requests, and only one of them was asked for.
#
# Mod+Shift+Page_Up/Down are NOT on this script and stay niri's plain
# move-column-to-workspace-up/down. Those binds mean "take this with me to the next
# workspace", so following IS the request, and arriving is its own confirmation.
#
# `focus=false` alone would be a one-word edit per bind in config.kdl and no script at
# all. The script exists for the second half. A window that vanishes silently is
# indistinguishable from a chord that did not fire -- the exact failure the notification
# contract names (subsystems/notifications/2026-08-18_notification-routing.md, "every
# step announces itself") -- so the bind spawns this, and this moves the column and then
# says what moved and where it landed.
#
# Why a script when the desktop send is a plugin verb: the move must not depend on
# Noctalia being alive. A wedged shell is a thing that happens here, and basic window
# management surviving it is worth more than one implementation. The move therefore runs
# before anything that can fail, and a notify-send that goes nowhere costs the message,
# never the move.
#
# The destination is read back from the compositor AFTER the move rather than predicted
# from the argument. niri creates a workspace that does not exist yet, `-up`/`-down` walk
# a stack whose ends behave differently, and a send to the workspace you are already on
# is a no-op. Asking where the window actually is answers all three at once, and the
# no-op is how the notification knows to stay silent instead of announcing a move that
# never happened.
#
# No `-p`/`-r` id juggling, unlike the quit prompts in the desktops plugin: those re-arm
# ONE prompt, whereas two sends are two facts with two destinations and stacking them is
# honest. It also keeps the stale-id trap (a replace id outliving its notification is
# dropped by the server, silently) out of a script that would have to persist the id
# across processes to even reach it.
{
  flake.modules.homeManager.niri-send-to-workspace =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      sendToWorkspace = pkgs.writeShellApplication {
        name = "send-to-workspace";
        runtimeInputs = [
          pkgs.niri # niri msg: the move itself, and both reads around it
          pkgs.jq
          pkgs.libnotify # notify-send; script runtimeInputs are invisible outside the script
          pkgs.coreutils
        ];
        text = ''
          if [ "$#" -ne 1 ]; then
            echo "usage: send-to-workspace <index|name|up|down>" >&2
            exit 2
          fi

          # Ten workspaces per strip is the ceiling, because ten is what the digit row
          # reaches (Mod+1-9 and Mod+0): a lane no key can address is the same trap the
          # desktops plugin's own ceiling exists to prevent. niri would happily mint an
          # eleventh on demand, so the refusal has to live at every door - this one, the
          # plugin's Hyper+N, and the manager's new-lane drop. The compositor's own
          # trailing spare is not a lane until something lands on it, which is why
          # sending to 10 is allowed even when only five exist: the destination is
          # inside the bound either way.
          case "$1" in
            up | down) ;;
            *[!0-9]* | "") ;; # a name, not an index; niri decides whether it exists
            *)
              if [ "$1" -gt 10 ] || [ "$1" -lt 1 ]; then
                echo "send-to-workspace: 1-10 is the range (ten is the ceiling)" >&2
                exit 2
              fi
              ;;
          esac

          # The traveller, read BEFORE the move: afterwards the focus is on whatever
          # stayed behind, so this is the only moment niri will name the window that is
          # about to leave. Nothing focused means there is nothing to send.
          win=$(niri msg -j focused-window 2>/dev/null || true)
          wid=$(printf '%s' "$win" | jq -r '.id // empty' 2>/dev/null || true)
          if [ -z "$wid" ]; then
            exit 0
          fi
          title=$(printf '%s' "$win" | jq -r '.title // ""')
          app=$(printf '%s' "$win" | jq -r '.app_id // ""')
          from=$(printf '%s' "$win" | jq -r '.workspace_id // empty')

          # The move, as early as possible and with the focus left behind. An invalid
          # reference exits non-zero here and takes the notification with it, which is
          # right: nothing moved.
          case "$1" in
            up) niri msg action move-column-to-workspace-up --focus false ;;
            down) niri msg action move-column-to-workspace-down --focus false ;;
            *) niri msg action move-column-to-workspace --focus false -- "$1" ;;
          esac

          # Where it landed. A window still on the workspace it started on means niri
          # declined the move (same workspace, or a reference it would not honor), and
          # announcing that would be announcing nothing.
          wins=$(niri msg -j windows 2>/dev/null || echo '[]')
          to=$(printf '%s' "$wins" \
            | jq -r --argjson id "$wid" 'first(.[] | select(.id == $id)) | .workspace_id // empty')
          if [ -z "$to" ] || [ "$to" = "$from" ]; then
            exit 0
          fi

          # How many windows travelled: niri moves the whole COLUMN, so the column's
          # occupants at the destination are exactly what was sent. A floating window has
          # no place in the scrolling layout and is always a party of one.
          count=$(printf '%s' "$wins" | jq -r --argjson id "$wid" '
            first(.[] | select(.id == $id)) as $w
            | if ($w.layout.pos_in_scrolling_layout // null) == null then 1
              else [ .[]
                     | select(.workspace_id == $w.workspace_id
                              and (.layout.pos_in_scrolling_layout // null) != null
                              and .layout.pos_in_scrolling_layout[0]
                                  == $w.layout.pos_in_scrolling_layout[0]) ] | length
              end')
          case "$count" in
            "" | 0) count=1 ;;
          esac

          # "Workspace 3 (Docs)", the same shape the desktops plugin's prompts use. A
          # `desk:` name is that plugin's own plumbing rather than something you typed, so
          # it prints as a bare index -- the rule laneDisplayName applies in the QML.
          dest=$(niri msg -j workspaces 2>/dev/null | jq -r --argjson id "$to" '
            first(.[] | select(.id == $id))
            | "Workspace \(.idx)"
              + (if (.name // "") == "" or ((.name // "") | startswith("desk:"))
                 then "" else " (\(.name))" end)' || true)
          if [ -z "$dest" ]; then
            dest="another workspace"
          fi

          body="$title"
          if [ -z "$body" ]; then
            body="$app"
          fi
          if [ -z "$body" ]; then
            body="Window"
          fi
          if [ "$count" -gt 1 ]; then
            more=$((count - 1))
            if [ "$more" -eq 1 ]; then
              body="$body and 1 more window"
            else
              body="$body and $more more windows"
            fi
          fi

          # -t 3000: this is a confirmation, not a prompt, so the timeout is not gating an
          # interaction the way the contract's timed prompts are -- it is just short enough
          # that a burst of sends clears itself, against a per-urgency default of 8s that
          # would leave four cards standing after four chords.
          notify-send -a "Windows" -t 3000 "Sent to $dest" "$body" || true
        '';
      };
    in
    {
      config = lib.mkIf (osConfig.my.roles.graphical && onNiri) {
        home.packages = [ sendToWorkspace ];
      };
    };
}
