"""Scope a game's keyboard grab, audio, and dictation to whether it is actually focused.

Driven entirely by niri's event stream. There is deliberately no "game mode" flag: the
desktop's own state (which window is focused, is the overview open) IS the state, so the
two can never disagree and any number of concurrent games needs no special casing.

What counts as something to seal off is ANY FULLSCREEN WINDOW, plus anything matching the
configured app-ids. Fullscreen is the honest signal for "I am immersed in this", and it needs
no list to maintain: it catches a game the patterns miss, a video, an emulator. niri's IPC
has no is_fullscreen field, so it is inferred from geometry (see is_fullscreen).

Four jobs, all keyed off one derived value, the "active game" (the focused window, when it
is one of those and the overview is closed):

  1. Keyboard grab. gamescope requests niri's shortcut inhibitor, which suppresses niri
     binds while the game holds focus. Opening the overview does NOT move focus off the
     game, so the grab would survive into the overview and leave the desktop unusable. So
     when the overview opens over a game we toggle the inhibitor off, and toggle it back on
     when the overview closes onto it again.

     niri exposes only a TOGGLE with no read-back, so this tracks which surfaces it has
     flipped rather than flipping blind. It also only ever acts on the FOCUSED surface,
     because that is all the IPC action can address. When focus leaves a game entirely, niri
     deactivates that surface's inhibitor on its own and no action is needed; the tracked
     state is reconciled if focus comes back.

  2. Audio. Every game that is not the active game is muted, per PipeWire stream, matched by
     walking each stream's process ancestry up to the window's pid. Ancestry rather than pid
     equality because under gamescope the window pid is gamescope and the game is a
     descendant, and Proton games sit under a wine tree. Only streams this process muted are
     ever unmuted, so a stream the user muted by hand stays muted.

  3. Dictation. voxtype's push-to-talk is a hold on Left Ctrl, read straight off evdev, which
     is crouch in most games and is below every compositor mechanism. Nothing but stopping
     the units can prevent it, so they stop while a game is active and come back when it is
     not. Restored on exit, including a crash, so dictation can never stay dead.

  4. Compositor binds. While a game is active, niri is switched to a generated config whose
     binds are cut down to an escape hatch plus media keys, so Mod+W cannot close the game
     and Mod+arrows cannot tile it. This is the job gamescope's keyboard-shortcuts inhibitor
     was supposed to do; niri's inhibitor is client-initiated and xwayland-satellite cannot
     request it, so a Proton game can never take the grab on its own. Swapping the config
     needs no cooperation from the game at all.

     The generated config is the LIVE one with its binds block replaced, not a second copy to
     keep in sync, so output/layout/window-rule changes are picked up automatically. It is
     run through `niri validate` before being loaded, and a failure leaves the desktop on its
     normal config rather than risking a session with no working keys.
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import re
import select
import signal
import subprocess
import sys

# The event stream is the only wakeup source, and it is silent while nothing moves. Sweep on
# this timeout as well so a stream that starts AFTER a game loses focus still gets muted.
SWEEP_SECONDS = 2.0

log = logging.getLogger("game-focus")


def run(*cmd: str) -> str | None:
    """Run a command, returning stdout, or None if it failed. Never raises."""
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.SubprocessError) as exc:
        log.warning("%s failed: %s", cmd[0], exc)
        return None
    if out.returncode != 0:
        log.warning("%s exited %d: %s", cmd[0], out.returncode, out.stderr.strip())
        return None
    return out.stdout


def parent_pid(pid: int) -> int | None:
    """Read a pid's parent from /proc. The comm field can contain spaces and parentheses,
    so split after the LAST ')' rather than tokenizing the whole line."""
    try:
        with open(f"/proc/{pid}/stat", encoding="utf-8", errors="replace") as handle:
            stat = handle.read()
    except OSError:
        return None
    try:
        ppid = int(stat[stat.rindex(")") + 2:].split()[1])
    except (ValueError, IndexError):
        return None
    return ppid or None


def has_ancestor(pid: int, ancestor: int, limit: int = 64) -> bool:
    """True if `ancestor` is `pid` itself or any process above it."""
    current: int | None = pid
    for _ in range(limit):
        if current is None or current <= 1:
            return False
        if current == ancestor:
            return True
        current = parent_pid(current)
    return False


def playback_streams() -> list[tuple[int, int]]:
    """Every PipeWire playback stream as (node id, owning pid)."""
    raw = run("pw-dump")
    if raw is None:
        return []
    try:
        nodes = json.loads(raw)
    except json.JSONDecodeError:
        log.warning("pw-dump returned unparseable JSON")
        return []

    streams = []
    for node in nodes:
        props = (node.get("info") or {}).get("props") or {}
        if props.get("media.class") != "Stream/Output/Audio":
            continue
        pid = props.get("application.process.id")
        node_id = node.get("id")
        if isinstance(pid, int) and isinstance(node_id, int):
            streams.append((node_id, pid))
    return streams


def strip_binds_block(config: str) -> str | None:
    """The config text with its top-level `binds { ... }` block removed.

    Brace counting ignores anything after `//`, because this config comments out example
    snippets that contain braces and a naive count trips over them. Returns None if no binds
    block is found, which means the file is not what we think it is and must be left alone.
    """
    kept: list[str] = []
    depth: int | None = None
    found = False
    for line in config.splitlines(keepends=True):
        code = line.split("//", 1)[0]
        if depth is None:
            if re.match(r"\s*binds\s*\{", code):
                found = True
                depth = code.count("{") - code.count("}")
                if depth <= 0:
                    depth = None
                continue
            kept.append(line)
        else:
            depth += code.count("{") - code.count("}")
            if depth <= 0:
                depth = None
    return "".join(kept) if found else None


class GameFocus:
    def __init__(
        self,
        app_id_patterns: list[str],
        pause_units: list[str],
        niri_config: str | None = None,
        game_binds: str | None = None,
        isolate_fullscreen: bool = True,
    ) -> None:
        self.patterns = [re.compile(p) for p in app_id_patterns]
        self.pause_units = pause_units
        self.isolate_fullscreen = isolate_fullscreen
        self.niri_config = niri_config
        self.game_binds = game_binds
        self.game_config_applied = False

        # niri state, rebuilt from the event stream.
        self.windows: dict[int, dict] = {}
        self.workspace_output: dict[int, str] = {}
        self.output_size: dict[str, tuple[int, int]] = {}
        self.focused: int | None = None
        self.overview_open = False

        # Our own state, i.e. everything we must undo.
        self.inhibit_disabled: set[int] = set()
        self.muted_nodes: set[int] = set()
        self.units_paused = False

    # ---- classification -------------------------------------------------------------

    def is_game(self, window_id: int | None) -> bool:
        if window_id is None:
            return False
        app_id = (self.windows.get(window_id) or {}).get("app_id") or ""
        return any(p.search(app_id) for p in self.patterns)

    def refresh_outputs(self) -> None:
        raw = run("niri", "msg", "--json", "outputs")
        if raw is None:
            return
        try:
            data = json.loads(raw)
        except json.JSONDecodeError:
            return
        entries = data.values() if isinstance(data, dict) else data
        for out in entries:
            logical = out.get("logical") or {}
            name = out.get("name")
            if name and logical.get("width") and logical.get("height"):
                self.output_size[name] = (round(logical["width"]), round(logical["height"]))

    def is_fullscreen(self, window_id: int | None) -> bool:
        """niri's IPC has no is_fullscreen field, so infer it from geometry.

        A fullscreen window is exactly its output's logical size. A merely maximized one
        never is: layout gaps and the shell's exclusive zones always take a few pixels off.
        """
        window = self.windows.get(window_id) if window_id is not None else None
        if not window:
            return False
        size = (window.get("layout") or {}).get("window_size")
        if not size:
            return False
        name = self.workspace_output.get(window.get("workspace_id"))
        if name is None:
            return False
        if name not in self.output_size:
            self.refresh_outputs()
        expected = self.output_size.get(name)
        return expected is not None and (round(size[0]), round(size[1])) == expected

    def should_isolate(self, window_id: int | None) -> bool:
        """A window worth sealing off: a known game, or anything running fullscreen."""
        return self.is_game(window_id) or (
            self.isolate_fullscreen and self.is_fullscreen(window_id)
        )

    def active_game(self) -> int | None:
        """The window that should be audible, unbound, and holding the keyboard."""
        if self.overview_open or not self.should_isolate(self.focused):
            return None
        return self.focused

    def any_games(self) -> bool:
        """Whether there is any reason to touch PipeWire at all."""
        return bool(self.muted_nodes) or any(self.should_isolate(w) for w in self.windows)

    # ---- the three jobs -------------------------------------------------------------

    def reconcile_inhibit(self) -> None:
        """Only the focused surface is addressable, so only it can be reconciled."""
        focused = self.focused
        if not self.is_game(focused):
            return
        should_be_disabled = self.overview_open
        is_disabled = focused in self.inhibit_disabled
        if should_be_disabled == is_disabled:
            return
        if run("niri", "msg", "action", "toggle-keyboard-shortcuts-inhibit") is None:
            return
        if should_be_disabled:
            self.inhibit_disabled.add(focused)
        else:
            self.inhibit_disabled.discard(focused)
        log.info("grab %s for window %s", "released" if should_be_disabled else "held", focused)

    def reconcile_audio(self) -> None:
        # Guarded, not merely rate-limited: WindowOpenedOrChanged fires on every title
        # change, so without this a terminal with a live status line would drive a full
        # pw-dump per repaint.
        if not self.any_games():
            return
        active = self.active_game()
        active_pid = (self.windows.get(active) or {}).get("pid") if active else None
        game_pids = {
            window["pid"]
            for window_id, window in self.windows.items()
            if self.should_isolate(window_id) and isinstance(window.get("pid"), int)
        }

        for node_id, pid in playback_streams():
            owner = next((g for g in game_pids if has_ancestor(pid, g)), None)
            if owner is None:
                continue
            if owner == active_pid:
                if node_id in self.muted_nodes:
                    run("wpctl", "set-mute", str(node_id), "0")
                    self.muted_nodes.discard(node_id)
                    log.info("unmuted node %s (pid %s)", node_id, pid)
            elif node_id not in self.muted_nodes:
                run("wpctl", "set-mute", str(node_id), "1")
                self.muted_nodes.add(node_id)
                log.info("muted node %s (pid %s)", node_id, pid)

    def reconcile_units(self) -> None:
        if not self.pause_units:
            return
        should_pause = self.active_game() is not None
        if should_pause == self.units_paused:
            return
        verb = "stop" if should_pause else "start"
        if run("systemctl", "--user", verb, *self.pause_units) is None:
            return
        self.units_paused = should_pause
        log.info("%s %s", "stopped" if should_pause else "started", " ".join(self.pause_units))

    def build_game_config(self) -> str | None:
        """Write the cut-down config next to the runtime dir and return its path."""
        if not self.niri_config or not self.game_binds:
            return None
        try:
            live = open(self.niri_config, encoding="utf-8").read()
            binds = open(self.game_binds, encoding="utf-8").read()
        except OSError as exc:
            log.warning("cannot read config: %s", exc)
            return None

        stripped = strip_binds_block(live)
        if stripped is None:
            log.warning("no binds block in %s; leaving binds alone", self.niri_config)
            return None

        out = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "niri-game-mode.kdl")
        try:
            with open(out, "w", encoding="utf-8") as handle:
                handle.write(stripped + "\n" + binds)
        except OSError as exc:
            log.warning("cannot write %s: %s", out, exc)
            return None

        # Never hand niri something unvalidated: a broken config here would be a session
        # with no working keys, and the game is holding the screen.
        if run("niri", "validate", "-c", out) is None:
            log.error("generated game config failed validation; not switching")
            return None
        return out

    def reconcile_binds(self) -> None:
        if not self.niri_config or not self.game_binds:
            return
        want_game = self.active_game() is not None
        if want_game == self.game_config_applied:
            return
        if want_game:
            path = self.build_game_config()
            if path is None:
                return
        else:
            path = self.niri_config
        if run("niri", "msg", "action", "load-config-file", "--path", path) is None:
            return
        self.game_config_applied = want_game
        log.info("niri binds: %s", "game set" if want_game else "normal set")

    def reconcile(self) -> None:
        self.reconcile_inhibit()
        self.reconcile_binds()
        self.reconcile_audio()
        self.reconcile_units()

    # ---- teardown -------------------------------------------------------------------

    def restore(self) -> None:
        """Undo everything, on any exit path. Dictation must never stay stopped."""
        for node_id in sorted(self.muted_nodes):
            run("wpctl", "set-mute", str(node_id), "0")
        self.muted_nodes.clear()
        if self.units_paused and self.pause_units:
            run("systemctl", "--user", "start", *self.pause_units)
            self.units_paused = False
        if self.game_config_applied and self.niri_config:
            run("niri", "msg", "action", "load-config-file", "--path", self.niri_config)
            self.game_config_applied = False
        # The inhibitor is left as-is: it can only be addressed while its surface is focused,
        # which is not guaranteed here. Hyper+G is the manual resync for that.
        log.info("restored")

    # ---- event handling -------------------------------------------------------------

    def handle(self, event: dict) -> None:
        for kind, payload in event.items():
            if kind == "WorkspacesChanged":
                # Which output a workspace sits on is how a window's size is judged against
                # the right display: the desktops plugin parks most workspaces on the
                # invisible Virtual-1, which has its own (much smaller) logical size.
                self.workspace_output = {
                    w["id"]: w["output"] for w in payload.get("workspaces", []) if w.get("output")
                }
                self.refresh_outputs()
            elif kind == "WindowsChanged":
                self.windows = {w["id"]: w for w in payload.get("windows", [])}
                self.focused = next(
                    (w["id"] for w in payload.get("windows", []) if w.get("is_focused")), None
                )
            elif kind == "WindowOpenedOrChanged":
                window = payload.get("window") or {}
                if "id" in window:
                    self.windows[window["id"]] = window
                    if window.get("is_focused"):
                        self.focused = window["id"]
            elif kind == "WindowLayoutsChanged":
                # The only event that reports a size change, and therefore the only way to
                # notice a window going fullscreen. Without it the cached layout goes stale
                # and is_fullscreen keeps answering from the pre-fullscreen geometry.
                for entry in payload.get("changes", []):
                    if len(entry) == 2 and entry[0] in self.windows:
                        self.windows[entry[0]]["layout"] = entry[1]
            elif kind == "WindowClosed":
                closed = payload.get("id")
                self.windows.pop(closed, None)
                self.inhibit_disabled.discard(closed)
                if self.focused == closed:
                    self.focused = None
            elif kind == "WindowFocusChanged":
                self.focused = payload.get("id")
            elif kind == "OverviewOpenedOrClosed":
                self.overview_open = bool(payload.get("is_open"))
            else:
                continue
            self.reconcile()

    def run_forever(self) -> int:
        proc = subprocess.Popen(
            ["niri", "msg", "--json", "event-stream"],
            stdout=subprocess.PIPE,
            text=True,
            bufsize=1,
        )
        assert proc.stdout is not None
        try:
            while proc.poll() is None:
                # The sweep is only armed while a game exists. Otherwise this blocks purely
                # on the event stream, which is what makes the daemon free to leave resident
                # for a whole session that never launches a game.
                timeout = SWEEP_SECONDS if self.any_games() else None
                ready, _, _ = select.select([proc.stdout], [], [], timeout)
                if not ready:
                    # Periodic sweep: catches streams that start while a game is unfocused.
                    self.reconcile_audio()
                    continue
                line = proc.stdout.readline()
                if not line:
                    break
                try:
                    self.handle(json.loads(line))
                except json.JSONDecodeError:
                    log.warning("unparseable event: %s", line.strip())
        finally:
            proc.terminate()
            self.restore()
        log.error("niri event stream ended")
        return 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--app-id-pattern",
        action="append",
        required=True,
        metavar="REGEX",
        help="window app-id regex identifying a game (repeatable)",
    )
    parser.add_argument(
        "--pause-unit",
        action="append",
        default=[],
        metavar="UNIT",
        help="systemd user unit to stop while a game is active (repeatable)",
    )
    parser.add_argument(
        "--niri-config",
        metavar="PATH",
        help="live niri config; binds are swapped out of a copy of it while a game is active",
    )
    parser.add_argument(
        "--game-binds",
        metavar="PATH",
        help="binds block to substitute in while a game is active",
    )
    parser.add_argument(
        "--no-isolate-fullscreen",
        action="store_true",
        help="only isolate windows matching --app-id-pattern, not any fullscreen window",
    )
    args = parser.parse_args()

    logging.basicConfig(format="%(levelname)s %(message)s", level=logging.INFO, stream=sys.stderr)

    if not os.environ.get("NIRI_SOCKET"):
        log.error("NIRI_SOCKET is unset; this must run inside a niri session")
        return 1

    watcher = GameFocus(
        args.app_id_pattern,
        args.pause_unit,
        args.niri_config,
        args.game_binds,
        not args.no_isolate_fullscreen,
    )
    # SIGTERM is how systemd stops us, and the default disposition skips the finally block.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    return watcher.run_forever()


if __name__ == "__main__":
    sys.exit(main())
