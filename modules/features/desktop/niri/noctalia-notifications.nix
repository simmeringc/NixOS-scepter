# What the Noctalia notification popup is pinned to: its lifetime, its size and the
# screen it appears on.
#
# - respectExpireTimeout = true. The notification contract (subsystems/notifications/)
#   hangs prompts' lifetimes on the `-t` expire timeout: a quit confirmation lives
#   exactly its 2.5s double-press window, a capture pick exactly its 10s timeout.
#   Noctalia's DEFAULT is false, which substitutes its own per-urgency durations
#   (normal = 8s) and makes every timed prompt lie about its window -- found live when
#   the quit prompt outlived the gate by 5.5s. Notifications that pass no -t are
#   unaffected: the daemon's per-urgency defaults still apply to them.
# - density = "default". The full 440 logical px card with its icon, summary, body, X
#   button and action buttons, rather than the 320px one-row compact card this used to
#   pin. Compact was the right call while every notification expired on its own: it
#   dropped the X button and the action buttons, and neither was reachable-control loss
#   when right-click and swipe still dismissed the card and nothing this repo sent
#   carried actions. The sticky tier changed that
#   (desktop/niri/noctalia-sticky-notifications.nix). A card that will NEVER leave on its
#   own is the one card whose dismiss control has to be visible rather than a gesture you
#   have to know about, and a calendar reminder you are meant to read wants the body, not
#   a two-line elision. Compact's own header note called this exact case as the thing
#   that would force the density back.
# - monitors = [ the desk output ]. Noctalia's default is the empty list, which it reads
#   as "every screen": Notification.qml runs a Variants over the unfiltered screen list, so
#   one notification drew four cards on this host -- the desk display, the parked DP-1, the
#   streaming plug on DP-2 and the TV -- including over whatever the stream or the TV was
#   showing. The filter matches connector names, and the name comes from
#   my.desktop.deviceManager.primary so the desk output is declared in one place. A named
#   output that is not connected filters to nothing and Noctalia falls back to all screens,
#   so an unplugged desk display degrades to the old behaviour rather than to silence.
#   Toasts (battery, keyboard layout) read the same key and follow it.
#
# All three keys sit in the `notifications` subtree, so one writer owns them: a second
# oneshot jq-rewriting the same file would race this one's temp-and-rename.
#
# Same jq-merge login oneshot as noctalia-nightlight.nix: idempotent,
# atomic, merge-only, retries while Noctalia creates the file, gives up quietly.
# Noctalia watches settings.json, so the change applies live. The repo wins on every
# login: set these here, not in Noctalia's UI. Gated on the niri desktop; the osConfig
# read uses an `or` default for the standalone Home Manager path.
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

      primary = osConfig.my.desktop.deviceManager.primary or "DP-3";

      setNoctaliaNotifications = pkgs.writeShellApplication {
        name = "noctalia-set-notifications";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          primary=${lib.escapeShellArg primary}
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e --arg primary "$primary" '
                    (.notifications.respectExpireTimeout == true)
                    and (.notifications.density == "default")
                    and (.notifications.monitors == [ $primary ])
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --arg primary "$primary" '
                    .notifications.respectExpireTimeout = true
                    | .notifications.density = "default"
                    | .notifications.monitors = [ $primary ]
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
        systemd.user.services.noctalia-notifications = {
          Unit = {
            Description = "Pin Noctalia notification lifetime, density and screen (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaNotifications}/bin/noctalia-set-notifications";
          };
        };
      };
    };
}
