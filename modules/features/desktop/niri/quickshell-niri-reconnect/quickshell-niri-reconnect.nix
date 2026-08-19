# Reconnect the Quickshell.Niri event stream after niri kicks the reader.
#
# The C++ NiriIpc singleton in noctalia-qs (Noctalia's quickshell) dialed its event
# socket exactly once, at construction. niri disconnects event-stream readers that fall
# behind — a shell stalled under load is enough — and the disconnect handler only logged,
# so one kick froze every compositor model (workspaces, windows, outputs, focus,
# overviewActive) at kick-time state for the rest of the session. Observed five times
# 2026-08-18..19: a stuck bar highlight, a dead focus view, and workspace pills rendering
# hours-old focus as wrong-but-plausible colours. Every mitigation before this one worked
# around the freeze from QML (repeat guard, 10s polls, fresh one-shot queries); this is
# the fix at the source: any arrival at UnconnectedState schedules a re-dial with capped
# exponential backoff (500ms doubling to 5s, reset on success). No replay logic is
# needed — the connect handler already re-subscribes EventStream, which niri opens with a
# full state burst, and issues full output/workspace/window refreshes, so every reconnect
# is also a complete state heal. The same loop covers a shell that starts before niri's
# socket accepts.
#
# Verified against a socat proxy standing in for niri (kill = kick, restart = recovery):
# PeerClosedError -> retries at 500/1000/2000/4000/5000ms -> reconnect on the first
# accepting dial -> WorkspacesChanged/WindowsChanged/OverviewOpenedOrClosed burst -> live
# events resume; the next outage starts at 500ms again.
#
# Overlay-with-patch, the same shape as srgb-clamp/ and noctalia-lane-rename/, but on
# noctalia-qs rather than noctalia-shell: the event stream lives in the quickshell
# binary, not the QML. nixpkgs' noctalia-shell takes noctalia-qs as an input, so the
# override propagates without touching the shell package. Written against noctalia-qs
# 0.0.12; a bump that breaks it fails the build loudly, which the Airlock pipeline
# catches before a switch. Rollback: set the option false and rebuild for stock. Both
# this file and the .patch must be git-added or the flake cannot see them.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.quickshellNiriReconnect.enable =
        lib.mkEnableOption "reconnect-with-backoff for the Quickshell.Niri event stream (patches noctalia-qs)";

      config = lib.mkIf config.my.desktop.niri.quickshellNiriReconnect.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-qs = prev.noctalia-qs.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./event-stream-reconnect.patch ];
            });
          })
        ];
      };
    };
}
