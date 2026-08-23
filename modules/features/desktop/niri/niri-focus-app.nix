# focus-app: clicking an app in the menu takes you to the lane its window is on.
#
# The problem, same shape as the Zed one in dev/zed.nix but with a different fix available.
# Discord and Steam are single-instance: launching them again hands off to the running
# process, which is supposed to show its window. Neither tells the compositor. Measured
# with `niri msg event-stream` running across a Discord relaunch from another
# lane: no urgency, no activation, no lane switch, the window just sat where it
# was. Clicking the menu entry looks like nothing happened, because visibly nothing did.
#
# Two ways to resolve that, and the choice is the whole design. Bring the window here, or go
# to the window. This goes to the window, deliberately.
#
# A lane is a place you put the things one job needs. Hauling Discord into whichever
# lane you happen to be standing in fills a lane dedicated to something else with a
# program that has nothing to do with it, and it does that permanently, because the window
# does not go home afterwards. Clicking Discord twice from two lanes would scatter your
# session. Going to the window costs one lane switch and moves nothing, so the layout
# you built stays the layout you built. Chat lives where you put chat.
#
# (This is not in tension with zed.nix opening a NEW editor window on the current lane.
# A file you are opening belongs to the work in front of you, so an editor showing it belongs
# there too. Discord does not become part of this lane's job just because you glanced at
# it. The rule both follow: a lane holds what its job needs, nothing else.)
#
# So the mechanism is a focus and nothing else. `focus-window --id` already switches lane,
# and output, on its own, but it cannot cross a WORKSPACE (niri-desktops/): the lanes of a
# workspace that is not on screen are parked on the invisible parking output, and focusing a
# window there hands the keyboard to a hidden output that the plugin's watchdog takes straight
# back. So the focus goes through the plugin's focusWindow verb, which switches workspaces
# first, and falls back to the bare niri action when there is no shell to ask.
# No moving, which also sidesteps a trap worth recording in case anyone tries the
# other design later: `move-window-to-workspace <index>` resolves the index on the WINDOW's
# output rather than the focused one, and this host has duplicate indices across DP-3 and the
# DP-1 parking output the workspaces plugin uses, so summoning a window off the parking output
# by focused index lands it on the parking output's own lane of that index.
# `move-window-to-monitor` is the call that has no such ambiguity. Measured.
#
# Matching is an exact app_id, case-insensitive, not a regex. Two reasons. Exact match keeps
# Steam's game windows out of it for free, since those are app_id steam_app_<n> and only the
# client itself is plain "steam" — clicking Steam can never yank you into a running game. And
# a regex would have to survive being written into a desktop-entry Exec line, where `$` is a
# reserved character; an app_id never contains one.
#
# The case folding is load-bearing, not politeness. Discord reported app_id "discord" on one
# launch and "Discord" on the next within a single session. A case-sensitive
# compare would have worked when it was written and quietly stopped working later, which is
# the worst way for this to fail: the menu entry goes back to doing visibly nothing.
#
# The workspace entries are rewritten rather than retyped: sed replaces every Exec= line in the
# upstream file and leaves everything else byte for byte. Steam's entry is ~250 lines of
# translations across nine actions (Store, Library, Big Picture...), and hand-copying it into
# Nix would drop every Comment[xx] and Name[xx] and go stale the next time nixpkgs bumps
# Steam. Rewriting Exec= also means the actions travel too, which is what you want: clicking
# "Library" while Steam is a lane away has exactly the same problem as clicking "Steam".
#
# focus-app always runs the wrapped command afterwards, which is what the upstream entry did
# on its own, so this can only add behavior and never remove it. That is also what carries a
# steam:// URL to the running client. Off niri, or with no IPC socket, it degrades to running
# the command and nothing else. Cold start needs no help: with no window to travel to, the
# command runs and niri opens the new window on the lane you are already on.
#
# --no-relaunch turns that last part off for apps where a second launch is not a hand-off
# but a second window. Chrome app windows are the case that forced it: the niri keybind for
# Fastmail (workspace/niri/config.kdl) opens `google-chrome-stable --app=...`, and running
# that again next to a live Fastmail window opens another one rather than raising it. The
# workspace entries above deliberately do NOT pass it, because their whole job is to carry a
# steam:// URL or a mailto: to the client that is already running.
#
# Lives here rather than in comms/discord.nix and gaming/steam.nix because the reason it
# exists is niri, not those apps: leave niri and the whole file should go, not two overrides
# scattered across unrelated features. Those modules stay package-only.
{
  flake.modules.homeManager.niri-focus-app =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      focusApp = pkgs.writeShellApplication {
        name = "focus-app";
        runtimeInputs = [
          pkgs.niri # niri msg: find the app's window, focus it where it lives
          pkgs.noctalia-shell # ipc call: the workspace-crossing focus (below)
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          if [ "$#" -lt 1 ]; then
            echo "usage: focus-app [--no-relaunch] <app-id> [command [args...]]" >&2
            exit 2
          fi

          # --no-relaunch makes the command the COLD START ONLY, never a second call
          # alongside a window that was found. Discord and Steam do not need it: a second
          # launch hands off to the running process and exits. A Chrome app window does,
          # because `google-chrome-stable --app=<url>` hands the command line to the
          # running browser and that browser answers by opening ANOTHER app window. Without
          # this flag, "take me to Fastmail" would produce a second Fastmail every time.
          relaunch=1
          if [ "$1" = "--no-relaunch" ]; then
            relaunch=0
            shift
          fi

          if [ "$#" -lt 1 ]; then
            echo "usage: focus-app [--no-relaunch] <app-id> [command [args...]]" >&2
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

          # The most recently focused window of this app, wherever it is. Empty when the app
          # is not running, or when there is no niri to ask, and both mean the same thing
          # here: nothing to travel to, just run the command.
          wid=$(niri msg -j windows 2>/dev/null \
                  | jq -r --arg app "$app_id" '
                      [ .[]
                        | select(.app_id != null)
                        | select((.app_id | ascii_downcase) == ($app | ascii_downcase)) ]
                      | sort_by(.focus_timestamp.secs // 0, .focus_timestamp.nanos // 0)
                      | last | .id // empty' 2>/dev/null || true)

          if [ -n "$wid" ]; then
            # Go to the window through the workspaces plugin, not straight to niri. A
            # window on a workspace that is not on screen lives on a lane parked on the
            # invisible parking output, and `focus-window --id` aimed there hands the
            # keyboard to a hidden output, which the plugin's focus watchdog takes back
            # at once: the key looks dead precisely when the app IS running, just a
            # workspace away. The plugin switches to that workspace first and focuses
            # once the switch settles.
            #
            # It answers "ok" only when it actually took the window, and the reply is
            # what decides the fallback, not the exit status: `noctalia-shell ipc call`
            # exits 0 with no shell running and exits 0 again on "Function not found.".
            # The fallback is the old behavior, which is still right for a lane on the
            # visible strip and is all there is off Noctalia.
            if [ "$(noctalia-shell ipc call plugin:sc-niri-desktops focusWindow "$wid" 2>/dev/null || true)" != "ok" ]; then
              niri msg action focus-window --id "$wid" >/dev/null 2>&1 || true
            fi
            if [ "$relaunch" -eq 0 ]; then
              exit 0
            fi
          fi

          run "$@"
        '';
      };

      # Every Exec= line of an upstream .desktop routed through focus-app, the rest untouched.
      # hiPrio because Discord's original entry sits in the same profile this one goes into,
      # so the two collide on filename and buildEnv needs a winner told to it. (Steam's comes
      # from the system profile, which XDG_DATA_DIRS already ranks below the user profile.)
      focusAppEntry =
        {
          name,
          appId,
          src,
        }:
        lib.hiPrio (
          pkgs.runCommand "focus-app-${name}-desktop-entry" { } ''
            mkdir -p "$out/share/applications"
            sed -E 's|^Exec=|Exec=${focusApp}/bin/focus-app ${appId} |' \
              ${src}/share/applications/${name}.desktop \
              > "$out/share/applications/${name}.desktop"
          ''
        );
    in
    {
      config = lib.mkIf (osConfig.my.roles.graphical && onNiri) {
        home.packages = [
          focusApp
          (focusAppEntry {
            name = "discord";
            appId = "discord";
            src = pkgs.discord;
          })
        ]
        # Steam is a host opt-in (my.gaming.steam.enable), so its entry only exists when the
        # client does. programs.steam.package is the FHS-wrapped client that ships the entry.
        ++ lib.optional (osConfig.my.gaming.steam.enable or false) (focusAppEntry {
          name = "steam";
          appId = "steam";
          src = osConfig.programs.steam.package;
        });
      };
    };
}
