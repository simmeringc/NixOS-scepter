# Clipboard-history backend for the niri/Noctalia session (a Maccy equivalent).
#
# The clipboard MANAGER itself is built into Noctalia (the session shell from
# niri-session.nix): a searchable history popup in its launcher, opened over IPC with
# `noctalia-shell ipc call launcher clipboard` (bound to Mod+Alt+C in config.kdl; Maccy's
# own Cmd+Shift+C now carries the no-popup walk in niri-clipboard-step.nix, which steps
# back through this same cliphist database one entry per press). This file ships the three
# CLI backends that Noctalia's ClipboardService shells out to, and pins the one behavior
# switch that makes Enter paste rather than merely copy.
#
#   - cliphist:     the history database (the standard wlroots/Wayland clipboard store).
#   - wl-clipboard: provides wl-copy / wl-paste. Noctalia auto-starts the capture watchers
#                   itself ("wl-paste --watch cliphist store" for text and images,
#                   autoWatch=true), so no watcher service of our own is needed here.
#                   It starts them ONLY while appLauncher.enableClipboardHistory is true,
#                   which is off in Noctalia's defaults: a fresh home (2026-09-03) had a
#                   working clipboard and an empty history, because nothing was recording.
#                   Declared below beside auto-paste, for the same reason.
#   - wtype:        synthesises the paste keystroke after the entry is on the clipboard.
#                   Without it, Enter on an entry copies and stops; Noctalia's
#                   ProgramCheckerService runs `command -v wtype` and greys the auto-paste
#                   toggle out in Settings when it is missing.
#
# AUTO-PASTE. appLauncher.autoPasteClipboard is declared here, not left to the toggle in
# Settings -> Launcher -> Clipboard. It is the difference between the popup being a
# clipboard MANAGER and being a clipboard viewer, so it is authored config rather than a
# preference to rediscover, and Noctalia rewrites the whole settings file on any change,
# which means a stray toggle would otherwise stick silently. Which keystroke that paste
# sends is a separate problem with a separate answer: see noctalia-smart-paste.nix, which
# picks the chord from the focused window so terminals and native GTK/Qt fields both work.
# Everything else in that panel (history size, image previews, chips) stays app-managed.
#
# Same jq-merge contract as the clock, tray and dock: wait for Noctalia to
# create the file, exit early when already correct, write through a temp file for atomicity,
# give up quietly if it never appears.
#
# Two things stay OUT of Nix on purpose (app-managed runtime state):
#   1. Whether the history is captured at all (appLauncher.enableClipboardHistory). That is
#      the feature's on switch, and a machine where it is off should stay off.
#   2. The history database (cliphist's store under ~/.cache). That is mutable state, like
#      browser history, not config.
#
# Gated on the niri desktop, so it is inert under gnome/plasma (which have their own
# clipboard tooling); the osConfig read uses an `or` default for the standalone Home
# Manager path, matching the other niri session modules.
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

      setNoctaliaAutoPaste = pkgs.writeShellApplication {
        name = "noctalia-set-auto-paste";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          held=0

          # This one CONFIRMS the write instead of exiting on it. Noctalia persists its
          # entire in-memory settings object on any change, so a write that lands during
          # startup is simply overwritten by the first thing that changes — the color
          # scheme applied over IPC by noctalia-colorscheme.service is exactly such a
          # change, and it clobbered this value on the first login after it was written.
          # Once the shell is up its watcher reloads external edits and a write sticks for
          # good, so the fix is to keep rewriting until the value is seen holding across
          # three consecutive checks.
          #
          # The widget-placement syncs beside this one exit on their first write and are
          # exposed to the same race. They get away with it because they are ordered behind
          # a chain of other oneshots and therefore land after the startup churn, not
          # because anything protects them. Read this loop as the pattern the others should
          # grow if one of them is ever seen losing its write, not as a special case.
          for _ in $(seq 1 60); do
            if [ -f "$settings" ]; then
              if [ "$(jq -r '(.appLauncher.autoPasteClipboard == true) and (.appLauncher.enableClipboardHistory == true)' "$settings" 2>/dev/null)" = "true" ]; then
                held=$((held + 1))
                if [ "$held" -ge 3 ]; then
                  exit 0
                fi
              else
                held=0
                tmp="$(mktemp "$settings.XXXXXX")"
                if jq '.appLauncher.autoPasteClipboard = true | .appLauncher.enableClipboardHistory = true' "$settings" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$settings"
                else
                  rm -f "$tmp"
                fi
              fi
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        home.packages = [
          pkgs.cliphist
          pkgs.wl-clipboard
          pkgs.wtype
        ];

        systemd.user.services.noctalia-auto-paste = {
          Unit = {
            Description = "Record clipboard history and paste entries on Enter (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
            # After the other services that write settings.json, so this runs once the shell
            # has settled rather than into its startup churn. The confirm loop above is what
            # actually makes this correct; the ordering just means it usually wins first try.
            # Ordering deps on absent units are ignored by systemd.
            After = [
              "noctalia-shell.service"
              "noctalia-colorscheme.service"
              "noctalia-bar-order.service"
            ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaAutoPaste}/bin/noctalia-set-auto-paste";
          };
        };
      };
    };
}
