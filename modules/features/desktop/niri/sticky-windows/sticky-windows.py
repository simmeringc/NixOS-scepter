"""Keep matched windows on the workspace you are looking at.

niri 26.04 has no sticky/pinned window: a floating window belongs to one workspace like
any other, so a picture-in-picture player is only in front of you on the lane you opened
it from. Upstream is designing the real thing (niri-wm/niri#932, PiP is the maintainer's
own use case) and this daemon is the stand-in until it lands, at which point the whole
module is replaced by one `open-sticky true` line in config.kdl.

The mechanism is one event and one action. niri's event stream announces
`WorkspaceActivated { id, focused }`; for every window matching the configured patterns
that is not already there, we send `MoveWindowToWorkspace` with `focus: false`. There is
no sticky-state flag to drift out of sync: the session's own state (which workspaces
exist, which is focused, which windows match) IS the state, so a restart of this daemon
re-derives everything from the stream's opening burst.

WHAT A PLAYER LOOKS LIKE, measured 2026-08-17 rather than assumed:

  - Chrome 151:  app-id EMPTY STRING, title `Picture in picture` (spaces, one capital).
  - Firefox 153: app-id `firefox`, title `Picture-in-Picture` (hyphens, capital P twice).
    Kept as measurement, not as a live case: Firefox was removed on 2026-08-23 and its
    match rule went with it.

Chrome's player carries no app-id at all, so an app-id match can never catch it and the
title has to do the whole job. That is why a match rule here may omit either half.

The reason for the empty app-id was recorded wrongly here until 2026-08-23: it said Chrome
ran through Xwayland and the empty app-id was an X11 window with no WM_CLASS. It is not.
Re-measured with a player open, `xwininfo -root -tree` on the xwayland-satellite display
lists Steam's windows and no Chrome window at all, so Chrome 151 is a NATIVE WAYLAND client
here and just sets no app-id on that toplevel. The match is unaffected either way; the story
is not, because it was the premise behind two wrong diagnoses of the player's resize
behaviour.

WHY THE RAW SOCKET AND NOT `niri msg`. The workspace has to be named by ID. The CLI
cannot do it: `impl FromStr for WorkspaceReferenceArg` parses any numeric argument as an
INDEX, and an index resolves against the window's own output, so with duplicate indices
across DP-3 and the DP-1 parking output an index move can land a window on the
invisible display (the trap already recorded in niri-focus-app.nix, measured 2026-08-16).
An ID reference resolves to that workspace's own output and niri moves the window across
outputs in the same call, which is exactly what recovers a player parked on the parking output by
a desktop switch. Measured 2026-08-17: 0.2-0.9ms from event to acknowledgement, and a
floating window's position is restored exactly when it returns to its original output.

THE TITLES ARE ENGLISH AND THAT IS A DEPENDENCY. Both players name their window in the
UI language, so switching either browser to another locale silently ends the match and the
player goes back to opening tiled and staying put. Nothing warns; check `niri msg --json
windows` if the behaviour ever just stops.

FLOATING IS THE SWITCH, in both directions. Only floating windows are followed, so
Mod+Shift+Space turns the following on and off for a window, and this deliberately uses the
session's own state rather than a sticky flag held in here, which would then need an IPC to
toggle, a place to live, and a way to stay in sync.

Which direction that switch starts in changed on 2026-08-23. A config.kdl window rule used
to open Chrome's player floating, so following was on by default and tiling it was the
escape hatch; the rule was removed to leave the player unmanaged (config.kdl records why),
and niri's auto-float does not catch it, so the player now opens TILED and following is off
until you float it. Same one key either way.

TWO GUARDS, both needed, both cheap:

  - Only `focused: true` activations count. Parking a desktop's lanes on DP-1
    activates workspaces on an unfocused output; following those would throw the player
    onto a display that does not scan out.
  - Any workspace on a parking output is skipped outright, whatever the focus flag says.

WHAT THIS DAEMON DELIBERATELY DOES NOT DO. It never takes focus (`focus: false`), never
touches a window that is already on the target, and holds no state that needs restoring,
so stopping it leaves every window exactly where it is. That is the whole reason it can
be a plain `Restart=on-failure` service with no ExecStopPost, unlike fullscreen-focus.py
next door, which has to put binds and audio back.
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import re
import socket
import sys

log = logging.getLogger("sticky-windows")


class Niri:
    """One niri IPC connection per request, which is what the protocol expects.

    niri answers a request and closes, with the single exception of the event stream,
    whose socket stays open and streams one JSON object per line forever. So the stream
    gets its own long-lived connection and every action opens a fresh one.
    """

    def __init__(self, path: str) -> None:
        self.path = path

    def _connect(self) -> socket.socket:
        sock = socket.socket(socket.AF_UNIX)
        sock.connect(self.path)
        return sock

    def event_stream(self):
        sock = self._connect()
        sock.sendall(b'"EventStream"\n')
        stream = sock.makefile("r")
        reply = json.loads(stream.readline())
        if "Ok" not in reply:
            raise RuntimeError(f"niri refused the event stream: {reply}")
        for line in stream:
            yield json.loads(line)

    def action(self, payload: dict) -> dict:
        sock = self._connect()
        try:
            sock.sendall(json.dumps({"Action": payload}).encode() + b"\n")
            return json.loads(sock.makefile("r").readline())
        finally:
            sock.close()

    def windows(self) -> list:
        sock = self._connect()
        try:
            sock.sendall(b'"Windows"\n')
            reply = json.loads(sock.makefile("r").readline())
        finally:
            sock.close()
        if "Ok" not in reply:
            raise RuntimeError(f"niri would not list windows: {reply}")
        return reply["Ok"]["Windows"]

    def set_window_size(self, window_id: int, width: int, height: int) -> None:
        # Two actions because niri has no single set-size; width first so a window that
        # keeps an aspect ratio settles on the height we then ask for rather than fighting.
        self.action({"SetWindowWidth": {"id": window_id, "change": {"SetFixed": width}}})
        self.action({"SetWindowHeight": {"id": window_id, "change": {"SetFixed": height}}})

    def move_window_to_workspace(self, window_id: int, workspace_id: int) -> dict:
        return self.action(
            {
                "MoveWindowToWorkspace": {
                    "window_id": window_id,
                    # An ID, never an index. See the module docstring.
                    "reference": {"Id": workspace_id},
                    # The window follows you; the keyboard does not follow the window.
                    "focus": False,
                }
            }
        )


class Pattern:
    """One --match rule: an app-id regex, a title regex, or both.

    An omitted half matches anything, so `{"title": "^Picture-in-Picture$"}` is a
    complete rule. Both halves must match when both are given.
    """

    def __init__(self, spec: dict) -> None:
        self.app_id = re.compile(spec["app_id"]) if spec.get("app_id") else None
        self.title = re.compile(spec["title"]) if spec.get("title") else None
        if self.app_id is None and self.title is None:
            raise ValueError("a match rule needs at least one of app_id or title")

    def matches(self, window: dict) -> bool:
        if self.app_id and not self.app_id.search(window.get("app_id") or ""):
            return False
        if self.title and not self.title.search(window.get("title") or ""):
            return False
        return True

    def __str__(self) -> str:
        parts = []
        if self.app_id:
            parts.append(f"app-id={self.app_id.pattern}")
        if self.title:
            parts.append(f"title={self.title.pattern}")
        return " ".join(parts)


class Sticky:
    def __init__(
        self,
        niri: Niri,
        patterns: list[Pattern],
        park_outputs: set[str],
        require_floating: bool = True,
    ) -> None:
        self.niri = niri
        self.patterns = patterns
        self.park_outputs = park_outputs
        # THE SWITCH. A window that is not floating is not followed, so Mod+Shift+Space turns
        # the following on and off. That keeps the choice in the session's own state instead
        # of in a flag this daemon would have to hold, publish and keep in sync. Since the
        # config.kdl rule was removed (2026-08-23) the player opens tiled, so this now reads
        # as opt-in rather than as an escape hatch; the mechanism is unchanged.
        self.require_floating = require_floating
        self.workspace_output: dict[int, str] = {}
        self.focused_workspace: int | None = None
        # Window id -> the workspace we last saw it on. Kept only to skip no-op moves;
        # niri remains the source of truth and a wrong entry costs one redundant action.
        self.windows: dict[int, int | None] = {}

    # ---- matching ----

    def _matches(self, window: dict) -> bool:
        if self.require_floating and not window.get("is_floating"):
            return False
        return any(p.matches(window) for p in self.patterns)

    def _track(self, window: dict) -> None:
        wid = window["id"]
        if self._matches(window):
            if wid not in self.windows:
                log.info("tracking window %d (%s)", wid, window.get("title"))
            # workspace_id is null while a window is mid-move; do not record that as a
            # location or the next comparison decides it is already where it belongs.
            if window.get("workspace_id") is not None:
                self.windows[wid] = window["workspace_id"]
        elif self.windows.pop(wid, None) is not None:
            # A title change can end a match: the PiP player is only "Picture-in-Picture"
            # while it is the PiP player.
            log.info("window %d no longer matches", wid)

    # ---- the move ----

    def _follow(self, workspace_id: int) -> None:
        if self.workspace_output.get(workspace_id) in self.park_outputs:
            log.debug("workspace %d is on a parking output, staying put", workspace_id)
            return
        for window_id, current in list(self.windows.items()):
            if current == workspace_id:
                continue
            reply = self.niri.move_window_to_workspace(window_id, workspace_id)
            if "Ok" in reply:
                self.windows[window_id] = workspace_id
                log.debug("window %d: workspace %s -> %d", window_id, current, workspace_id)
            else:
                # Almost always a window that closed between the event and the action.
                log.warning("window %d would not move to %d: %s", window_id, workspace_id, reply)
                self.windows.pop(window_id, None)

    # ---- the stream ----

    def run(self) -> None:
        for event in self.niri.event_stream():
            kind, body = next(iter(event.items()))

            if kind == "WorkspacesChanged":
                self.workspace_output = {w["id"]: w["output"] for w in body["workspaces"]}
                focused = [w["id"] for w in body["workspaces"] if w["is_focused"]]
                self.focused_workspace = focused[0] if focused else None
                # The opening burst arrives here, so this is also the startup sync: a
                # daemon restarted mid-session collects the windows it should be holding.
                if self.focused_workspace is not None and self.windows:
                    self._follow(self.focused_workspace)

            elif kind == "WorkspaceActivated":
                if not body["focused"]:
                    # An activation on an output you are not looking at. See the docstring.
                    continue
                self.focused_workspace = body["id"]
                self._follow(body["id"])

            elif kind == "WindowsChanged":
                for window in body["windows"]:
                    self._track(window)
                # Drop anything the new list no longer has, WITHOUT clearing first: a clear
                # would re-announce every player on every burst.
                for gone in set(self.windows) - {w["id"] for w in body["windows"]}:
                    self.windows.pop(gone, None)
                if self.focused_workspace is not None and self.windows:
                    self._follow(self.focused_workspace)

            elif kind == "WindowOpenedOrChanged":
                window = body["window"]
                known = window["id"] in self.windows
                self._track(window)
                # A window that has only just started matching (a PiP player opening) is
                # brought here now rather than at the next workspace switch.
                new_match = not known and window["id"] in self.windows
                if new_match and self.focused_workspace is not None:
                    self._follow(self.focused_workspace)

            elif kind == "WindowClosed":
                self.windows.pop(body["id"], None)


def resize(niri: Niri, patterns: list[Pattern], sizes: list[tuple[int, int]], step: str) -> int:
    """Step every matched window through a ladder of sizes.

    Stateless on purpose: the next size is chosen from the window's CURRENT width rather
    than from a counter this process would have to keep, so the ladder cannot drift out of
    sync with a window you resized by hand with the mouse.

    A player is free to refuse: a client that holds a minimum size keeps it, so treat the
    ladder as a request rather than a guarantee. (This used to blame Xwayland size hints.
    Chrome is a native Wayland client here; see the module docstring.)

    "resized by hand with the mouse" means Mod+right-drag, niri's only pointer resize.
    Dragging the window's edge does nothing on this machine, for any window: prefer-no-csd
    in config.kdl stops clients drawing resize handles and niri has no edge drag of its own.
    """
    # An explicit size has to be matched as a whole, not sniffed for an "x": "next"
    # contains one, which silently sent every keypress down this branch. Anything that is
    # neither a direction nor a size is rejected rather than quietly treated as "prev".
    explicit = re.fullmatch(r"(\d+)x(\d+)", step.lower())
    if not explicit and step not in ("next", "prev"):
        log.error("--step takes next, prev, or WIDTHxHEIGHT, not %r", step)
        return 2

    windows = [w for w in niri.windows() if any(p.matches(w) for p in patterns)]
    if not windows:
        log.info("nothing matched; no player to resize")
        return 0

    # ONE target for every player. Deriving it per window would let two open players drift
    # apart on a single keypress, since each would step from its own current width.
    width = windows[0]["layout"]["window_size"][0]
    if explicit:
        target = (int(explicit[1]), int(explicit[2]))
    else:
        ladder = sizes if step == "next" else list(reversed(sizes))
        # The first rung past the current width, wrapping at the end of the ladder.
        after = [z for z in ladder if (z[0] > width if step == "next" else z[0] < width)]
        target = after[0] if after else ladder[0]

    for window in windows:
        niri.set_window_size(window["id"], *target)
        log.info("window %d: %dpx wide -> %dx%d", window["id"],
                 window["layout"]["window_size"][0], *target)
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "command",
        nargs="?",
        default="daemon",
        choices=["daemon", "resize"],
        help="daemon: follow the focused workspace. resize: step matched windows through --size",
    )
    parser.add_argument(
        "--step",
        default="next",
        help="for resize: next, prev, or an explicit WIDTHxHEIGHT",
    )
    parser.add_argument(
        "--size",
        action="append",
        default=[],
        metavar="WxH",
        help="a rung of the resize ladder, smallest first",
    )
    parser.add_argument(
        "--match",
        action="append",
        default=[],
        metavar="JSON",
        help='a window to keep with you, e.g. \'{"title":"^Picture in picture$"}\'',
    )
    parser.add_argument(
        "--park-output",
        action="append",
        default=[],
        metavar="NAME",
        help="an output whose workspaces are never followed (the desktops plugin's parking display)",
    )
    parser.add_argument(
        "--follow-tiled",
        action="store_true",
        help="follow a matched window even when it is not floating, i.e. give up the "
             "tile-it-to-park-it escape hatch",
    )
    parser.add_argument("--log-level", default="INFO")
    args = parser.parse_args()

    logging.basicConfig(level=args.log_level.upper(), format="%(levelname)s %(message)s")

    socket_path = os.environ.get("NIRI_SOCKET")
    if not socket_path:
        # Not a niri session. Nothing to do, and nothing wrong: exit clean so systemd
        # does not restart-loop a service that can never have work.
        log.info("NIRI_SOCKET is unset; not a niri session, nothing to do")
        return 0

    try:
        patterns = [Pattern(json.loads(m)) for m in args.match]
    except ValueError as exc:
        log.error("bad --match: %s", exc)
        return 2
    if not patterns:
        log.info("no --match rules; nothing would ever be sticky")
        return 0

    niri = Niri(socket_path)

    if args.command == "resize":
        sizes = []
        for rung in args.size:
            if not re.fullmatch(r"\d+x\d+", rung.lower()):
                log.error("bad --size %r: rungs are WIDTHxHEIGHT, e.g. 640x360", rung)
                return 2
            sizes.append(tuple(int(n) for n in rung.lower().split("x", 1)))
        sizes.sort()
        if not sizes and not re.fullmatch(r"\d+x\d+", args.step.lower()):
            log.error("resize needs --size rungs, or an explicit WIDTHxHEIGHT step")
            return 2
        return resize(niri, patterns, sizes, args.step)

    for pattern in patterns:
        log.info("sticky: %s", pattern)

    sticky = Sticky(niri, patterns, set(args.park_output), not args.follow_tiled)
    sticky.run()
    # The stream only ends when niri does. Exit non-zero so systemd restarts us with the
    # next compositor rather than leaving the session without the daemon.
    log.error("niri closed the event stream")
    return 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)
