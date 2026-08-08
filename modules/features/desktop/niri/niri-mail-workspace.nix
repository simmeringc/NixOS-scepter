# Startup layout for the named "thunderbird" workspace (workspace 1): Thunderbird's mail
# window at two-thirds width on the left, its calendar window top-right, and a
# dedicated terminal (ghostty, app-id mail.term) stacked below the calendar.
#
# Mechanism, split across two files on purpose: niri window-rules cannot declare
# stacked columns or a multi-window arrangement, so config.kdl carries the declarative
# half (the named workspace, at-startup open-on-workspace rules, spawn-at-startup of
# this script) and this script does the procedural half over `niri msg` once the
# windows exist. Thunderbird restores BOTH its windows (mail + the popped-out
# calendar) from its own session store; that second window was created once in-app
# (calendar tab -> Move to New Window) and lives in app-managed state (README.md
# §6.3), so if it is ever absent the script degrades to a mail + terminal split
# rather than failing.
#
# Re-running the script by hand is safe and idempotent-ish: spawning an
# already-running Thunderbird just raises it (single instance), and the moves/widths
# re-assert the layout.
#
# Gated on the niri desktop (inert under gnome/plasma); the osConfig read uses an
# `or` default for the standalone Home Manager path (README.md §5.4, §6).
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

      niriMailWorkspace = pkgs.writeShellApplication {
        name = "niri-mail-workspace";
        # `niri` and `ghostty`/`thunderbird` resolve from the session PATH on purpose:
        # the script must drive the running compositor and spawn the user's declared
        # apps, not pin its own copies.
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
          pkgs.findutils
        ];
        text = ''
          # Resolve the niri socket when launched outside a niri-spawned environment
          # (e.g. from an SSH shell for a manual re-run).
          if [ -z "''${NIRI_SOCKET:-}" ]; then
            for _ in $(seq 50); do
              sock=$(find "/run/user/$(id -u)" -maxdepth 1 -name 'niri.*.sock' | head -n1)
              if [ -n "$sock" ]; then
                NIRI_SOCKET="$sock"
                export NIRI_SOCKET
                break
              fi
              sleep 0.2
            done
          fi

          wins() { niri msg -j windows; }

          # Spawn the row. Thunderbird brings back its own two windows via session
          # restore, and spawning it while running just raises it, so it needs no
          # guard. The terminal does: ghostty happily opens duplicates, so only spawn
          # one when no mail.term window exists (keeps manual re-runs idempotent).
          # mail.term is a dedicated app-id (a valid GTK application id, which ghostty
          # requires for --class) so the config.kdl rule and this script can single it
          # out from normal terminals.
          niri msg action spawn -- thunderbird
          if [ "$(wins | jq '[.[] | select(.app_id == "mail.term")] | length')" -eq 0 ]; then
            niri msg action spawn -- ghostty --gtk-single-instance=false --class=mail.term
          fi

          # Wait for the windows; session restore on a large account takes a few
          # seconds, and a cold start longer. Give up waiting after ~60s and arrange
          # whatever exists.
          for _ in $(seq 300); do
            tb=$(wins | jq '[.[] | select(.app_id == "thunderbird")] | length')
            term=$(wins | jq '[.[] | select(.app_id == "mail.term")] | length')
            if [ "$tb" -ge 2 ] && [ "$term" -ge 1 ]; then
              break
            fi
            sleep 0.2
          done

          w=$(wins)

          # The mail window is the Thunderbird window titled like the 3-pane inbox;
          # the calendar window's title is a date range. Fall back to "first
          # Thunderbird window" if titles have not settled yet.
          mail=$(jq -r '[.[] | select(.app_id == "thunderbird" and (.title | test("Inbox")))][0].id // empty' <<<"$w")
          if [ -z "$mail" ]; then
            mail=$(jq -r '[.[] | select(.app_id == "thunderbird")][0].id // empty' <<<"$w")
          fi
          if [ -z "$mail" ]; then
            exit 0 # thunderbird never appeared; nothing to arrange
          fi
          cal=$(jq -r --argjson m "$mail" '[.[] | select(.app_id == "thunderbird" and .id != $m)][0].id // empty' <<<"$w")
          term=$(jq -r '[.[] | select(.app_id == "mail.term")][0].id // empty' <<<"$w")

          # Everything onto the named workspace. Idempotent, and also covers manual
          # re-runs, where the at-startup rules in config.kdl do not apply.
          for id in $mail $cal $term; do
            niri msg action move-window-to-workspace --window-id "$id" --focus false thunderbird
          done

          # Order the columns [mail][calendar][terminal] by pushing each to first in
          # reverse order (each push shifts the previous ones right).
          for id in $term $cal $mail; do
            niri msg action focus-window --id "$id"
            niri msg action move-column-to-first
          done

          # Stack the terminal under the calendar: consume pulls the column to the
          # right of the focused column into it, below the focused window. Only when
          # the terminal is still its own column: with nothing to consume the action
          # errors, which under strict mode aborted the whole script before sizing
          # (found live on a re-run where the stack already existed).
          if [ -n "$cal" ] && [ -n "$term" ]; then
            w=$(wins)
            calcol=$(jq -r --argjson id "$cal" '.[] | select(.id == $id) | .layout.pos_in_scrolling_layout[0]' <<<"$w")
            termcol=$(jq -r --argjson id "$term" '.[] | select(.id == $id) | .layout.pos_in_scrolling_layout[0]' <<<"$w")
            if [ "$calcol" != "$termcol" ]; then
              niri msg action focus-window --id "$cal"
              niri msg action consume-window-into-column
            fi
          fi

          # Sizes: mail and the calendar/terminal column split the width half and
          # half; inside the right column the calendar gets two-thirds of the height,
          # the terminal the bottom third.
          if [ -n "$cal" ]; then
            niri msg action focus-window --id "$cal"
            niri msg action set-column-width "50%"
            niri msg action set-window-height "66.667%"
          fi
          niri msg action focus-window --id "$mail"
          niri msg action set-column-width "50%"
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        home.packages = [ niriMailWorkspace ];
      };
    };
}
