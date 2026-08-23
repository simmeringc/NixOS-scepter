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
# - monitors = []. Noctalia reads the empty list as "every screen": Notification.qml
#   runs a Variants over the unfiltered screen list. Chosen 2026-08-23 so notifications
#   fire on every monitor (the quick-switcher/multi-monitor pass): a card on the desk
#   display AND the TV. The cost accepted with it: cards also draw on the invisible
#   parked DP-1 (harmless, nothing sees it) and on the DP-2 streaming plug - a card can
#   appear over a Moonlight session. This used to pin [ deviceManager.primary ] for
#   exactly that reason; a per-real-screen list is not expressible statically because
#   the TV's connector name is not boot-stable (the EDID-matching rationale in
#   config.kdl). Revisit if stream-session cards annoy.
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

      setNoctaliaNotifications = pkgs.writeShellApplication {
        name = "noctalia-set-notifications";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    (.notifications.respectExpireTimeout == true)
                    and (.notifications.density == "default")
                    and (.notifications.monitors == [])
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    .notifications.respectExpireTimeout = true
                    | .notifications.density = "default"
                    | .notifications.monitors = []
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
