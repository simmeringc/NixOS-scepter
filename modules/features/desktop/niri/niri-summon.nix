# Summon: clicking an app in the menu brings its window to the workspace you are on.
#
# The problem, same shape as the Zed one in dev/zed.nix but with the opposite fix available.
# Discord and Steam are single-instance: launching them again hands off to the running
# process, which is supposed to show its window. Neither tells the compositor. Measured on
# 2026-08-16 with `niri msg event-stream` running across a Discord relaunch from another
# workspace: no urgency, no activation, no workspace switch, the window just sat where it
# was. Clicking the menu entry looks like nothing happened, because visibly nothing did.
#
# Zed could be fixed by opening a NEW window on the current workspace. These cannot: one
# Discord window and one Steam client is all there is. So the window has to travel instead.
#
# Doing that turns out to be a single IPC call, but only the right one. The obvious
# `move-window-to-workspace <index>` is a trap: a bare workspace index resolves on the
# WINDOW's output, not the focused one, and this host has duplicate indices across DP-3 and
# the Virtual-1 parking output the desktops plugin uses. Summoning a window parked on
# Virtual-1 with the focused index 3 sent it to Virtual-1's own index 3, not to the monitor
# in front of me. `move-window-to-monitor <output>` has no such ambiguity: it puts the window
# on that output's ACTIVE workspace, and the focused workspace is by definition the active
# workspace of the focused output. Both directions verified 2026-08-16.
#
# Matching is an exact app_id, case-insensitive, not a regex. Two reasons. Exact match keeps
# Steam's game windows out of it for free, since those are app_id steam_app_<n> and only the
# client itself is plain "steam" — summoning Steam can never drag a running game off its
# workspace. And a regex would have to survive being written into a desktop-entry Exec line,
# where `$` is a reserved character; an app_id never contains one.
#
# The case folding is load-bearing, not politeness. Discord reported app_id "discord" on one
# launch and "Discord" on the next within a single session on 2026-08-16. A case-sensitive
# compare would have worked when it was written and quietly stopped working later, which is
# the worst way for this to fail: the menu entry goes back to doing visibly nothing.
#
# All matching windows move, not just one. Steam is two windows (the client and Friends
# List, both app_id "steam") and splitting them across workspaces is worse than moving both.
# For a single-window app the distinction does not arise.
#
# The desktop entries are rewritten rather than retyped: sed replaces every Exec= line in the
# upstream file and leaves everything else byte for byte. Steam's entry is ~250 lines of
# translations across nine actions (Store, Library, Big Picture...), and hand-copying it into
# Nix would drop every Comment[xx] and Name[xx] and go stale the next time nixpkgs bumps
# Steam. Rewriting Exec= also means the actions summon too, which is what you want: clicking
# "Library" while Steam is a workspace away has exactly the same problem as clicking "Steam".
#
# summon always runs the wrapped command afterwards, which is what the upstream entry did on
# its own, so this can only add behavior and never remove it. That is also what carries a
# steam:// URL to the running client. Off niri, or with no IPC socket, it degrades to running
# the command and nothing else.
#
# Lives here rather than in comms/discord.nix and gaming/steam.nix because the reason it
# exists is niri, not those apps: leave niri and the whole file should go, not two overrides
# scattered across unrelated features. Those modules stay package-only.
{
  flake.modules.homeManager.niri-summon =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      summon = pkgs.writeShellApplication {
        name = "summon";
        runtimeInputs = [
          pkgs.niri # niri msg: the focused output, the matching windows, the move
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          if [ "$#" -lt 1 ]; then
            echo "usage: summon <app-id> [command [args...]]" >&2
            exit 2
          fi
          app_id="$1"
          shift

          run() {
            if [ "$#" -eq 0 ]; then
              exit 0
            fi
            exec "$@"
          }

          # No niri, or no IPC socket: there is nothing to summon onto. Just run the command,
          # which is exactly what the unwrapped desktop entry did.
          out=$(niri msg -j workspaces 2>/dev/null \
                  | jq -r 'first(.[] | select(.is_focused) | .output) // empty' 2>/dev/null || true)
          ws=$(niri msg -j workspaces 2>/dev/null \
                 | jq -r 'first(.[] | select(.is_focused) | .id) // empty' 2>/dev/null || true)
          if [ -z "$out" ] || [ -z "$ws" ]; then
            run "$@"
          fi

          # Matching windows, oldest focus first, so the last line is the one to end up on.
          # Windows already on the focused workspace are skipped: moving them would be a
          # no-op in workspace terms but would still shuffle their place in the scroll.
          ids=$(niri msg -j windows 2>/dev/null \
                  | jq -r --arg app "$app_id" --argjson ws "$ws" '
                      [ .[]
                        | select(.app_id != null)
                        | select((.app_id | ascii_downcase) == ($app | ascii_downcase)) ]
                      | sort_by(.focus_timestamp.secs // 0, .focus_timestamp.nanos // 0)
                      | .[]
                      | select(.workspace_id != $ws)
                      | .id' 2>/dev/null || true)

          if [ -n "$ids" ]; then
            printf '%s\n' "$ids" | while IFS= read -r wid; do
              [ -n "$wid" ] || continue
              # Note the flag really is --id here; move-window-to-workspace spells the same
              # thing --window-id, and focus-window spells it --id again.
              niri msg action move-window-to-monitor "$out" --id "$wid" >/dev/null 2>&1 || true
            done
          fi

          # Focus the most recently used matching window, whether or not it had to move: if
          # it was already sitting on this workspace unfocused, putting it in front is still
          # the point of having clicked the thing.
          focus=$(niri msg -j windows 2>/dev/null \
                    | jq -r --arg app "$app_id" '
                        [ .[]
                          | select(.app_id != null)
                          | select((.app_id | ascii_downcase) == ($app | ascii_downcase)) ]
                        | sort_by(.focus_timestamp.secs // 0, .focus_timestamp.nanos // 0)
                        | last | .id // empty' 2>/dev/null || true)
          if [ -n "$focus" ]; then
            niri msg action focus-window --id "$focus" >/dev/null 2>&1 || true
          fi

          run "$@"
        '';
      };

      # Every Exec= line of an upstream .desktop routed through summon, the rest untouched.
      # hiPrio because Discord's original entry sits in the same profile this one goes into,
      # so the two collide on filename and buildEnv needs a winner told to it. (Steam's comes
      # from the system profile, which XDG_DATA_DIRS already ranks below the user profile.)
      summonEntry =
        {
          name,
          appId,
          src,
        }:
        lib.hiPrio (
          pkgs.runCommand "summon-${name}-desktop-entry" { } ''
            mkdir -p "$out/share/applications"
            sed -E 's|^Exec=|Exec=${summon}/bin/summon ${appId} |' \
              ${src}/share/applications/${name}.desktop \
              > "$out/share/applications/${name}.desktop"
          ''
        );
    in
    {
      config = lib.mkIf (osConfig.my.roles.graphical && onNiri) {
        home.packages = [
          summon
          (summonEntry {
            name = "discord";
            appId = "discord";
            src = pkgs.discord;
          })
        ]
        # Steam is a host opt-in (my.gaming.steam.enable), so its entry only exists when the
        # client does. programs.steam.package is the FHS-wrapped client that ships the entry.
        ++ lib.optional (osConfig.my.gaming.steam.enable or false) (summonEntry {
          name = "steam";
          appId = "steam";
          src = osConfig.programs.steam.package;
        });
      };
    };
}
