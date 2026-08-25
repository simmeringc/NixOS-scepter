"""Scope niri's binds, per-app audio, and dictation to a focused fullscreen window.

Driven entirely by niri's event stream. There is deliberately no "fullscreen mode" flag: the
desktop's own state (which window is in front, is it fullscreen, is the overview open) IS the
state, so the two can never disagree and any number of fullscreen windows needs no special
casing.

IN FRONT is not the same as holding the keyboard, and the difference is a whole class of bug:
a layer surface (the capture picker, the launcher, the notification centre) takes input and
niri reports no focused window at all, which read literally says the fullscreen window was
left. See effective_focus for how that is resolved and why it needs no timer.

What counts as sealed off is ANY FULLSCREEN WINDOW, plus anything matching the configured
app-ids (which covers a game that runs windowed). niri's IPC has no is_fullscreen field, so
it is inferred from geometry: see is_fullscreen.

Three jobs, each keyed off its own view of that state, because they have very different
costs and very different right answers around transient events:

  1. Compositor binds, keyed off `focused_sealed`. niri is switched to a generated config whose
     binds are cut down to the exits, dictation and media keys, so Mod+Q cannot close the app
     and Mod+arrows cannot tile it. The overview counts as leaving, because the desktop's own
     keys have to work there. Cheap (~15ms), so it follows state immediately.

     niri's own shortcut inhibitor cannot do this job: it is client-initiated, and
     xwayland-satellite never requests it, so an X11 app can never take the grab on its own.
     Swapping the config needs no cooperation from the app at all.

  2. Audio, keyed off `focused_sealed`, with NO holding: it must follow focus the instant
     it moves. One rule, in two halves, together meaning a fullscreen window is audible
     only while you are looking at it:

       - A fullscreen window IN FRONT is the only thing making sound. Everything else is
         muted, whether another fullscreen window, a windowed app, or a background player.
       - A fullscreen window NOT in front is muted, full stop, even when nothing fullscreen
         has focus. Hyper+D to the overview, or moving to another workspace, silences it
         immediately: being fullscreen somewhere off-screen is not a reason to keep hearing
         it.

     Ordinary windows are untouched whenever no fullscreen window is in front, so a normal
     desktop has entirely normal audio. Switching between two fullscreen windows switches
     the audio with them.

     EXEMPT streams are never muted by any of this: --exempt-stream-pattern, matched against
     the stream's PipeWire application.name. Voice chat is the case that needs it. Discord
     publishes other people's voices as "WEBRTC VoiceEngine", and silencing the one stream
     you are in a game specifically to listen to is never what the rule above is reaching
     for. The exemption is deliberately on the stream and not the window, because Discord's
     window is not on screen at all while you play and no window-level signal can rescue it.

     Streams are attributed to windows by Steam app id, by process ancestry, narrowed by
     stream name where the app provides one, and rescued by application name for X11 (see
     stream_windows). Uncertainty always resolves in favour of the FOCUSED window, and a
     stream attributed to NO window is never muted at all: silencing what the user is
     looking at is the worst outcome available here, so "everything else is muted" is
     really "everything else we can positively identify".

     Anything this process muted is unmuted as soon as it no longer qualifies, INCLUDING
     when its window stops being fullscreen or disappears entirely, and anything left muted
     by an unclean exit is undone at startup (see recover_muted). Audio that never comes
     back is the single worst failure this daemon can produce, so every path out restores
     it. Note also that audio/pipewire.nix stops WirePlumber persisting stream mute, without
     which these transient mutes would be written down per application and reapplied to
     future streams.

  3. Unit swapping, keyed off `sealed_window` and DEBOUNCED. A swap restarts a process, so
     it is debounced: flicking in and out of fullscreen costs nothing, and only a state that
     has settled is acted on. Restored on exit, including a crash, so nothing it stops can
     stay dead.

     What it stops is the MIDDLE-MOUSE dictation trigger, which watches the pointer with a
     0.75s hold and no movement-cancel: a melee bind or a drag would otherwise dictate into
     the game. Keyboard dictation is deliberately NOT stopped as of 2026-08-18 - its key is
     Right Ctrl, which no game binds - so resumeUnits is now empty, and with it went the
     second voxtype daemon this used to swap in (its trigger was Hyper+Space, needed back
     when PTT was Left Ctrl, i.e. crouch).

THE BIND SET MUST ALWAYS CONTAIN A WAY OUT OF FULLSCREEN. niri can consider a window
fullscreen while the app's own UI does not, so an exit that depends on the app cooperating is
not an exit. There are deliberately two mechanisms: un-fullscreen, and the overview (which
never touches the window, so it works even when the app re-asserts its own fullscreen).
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import queue
import re
import signal
import subprocess
import sys
import threading
import time

# Idle sweep, armed only while something is sealed. Catches a playback stream that starts
# after its window lost focus, which no niri event announces.
SWEEP_SECONDS = 2.0

# Pause before reopening a dropped event stream. Short enough that a real drop is invisible,
# long enough not to spin against a niri that is refusing connections.
RECONNECT_SECONDS = 0.5

# How long the sealed state must hold before the dictation daemons are swapped. Covers
# flicking through fullscreen windows, and the transient unfocused moment while niri
# animates. Long enough to absorb a mistake, short enough to be invisible when deliberate.
UNIT_DEBOUNCE_SECONDS = 1.5

# Shortest `media.name` trusted to identify a window by title. Long enough that a generic
# stream name ("Sound", "Playback") can never coincidentally match a window title.
MEDIA_MATCH_MIN_CHARS = 12

# Shortest `application.name` trusted to identify a window. Short on purpose: real app names
# like "Tyr" are this short, and the whole-word rule in app_name_matches carries the safety.
APP_MATCH_MIN_CHARS = 3

# xwayland-satellite names a Proton game's window `steam_app_<id>`, and Steam stamps that
# same id into the environment of every process it launches. Matching the two is the only
# EXACT link between a game's audio and its window: see read_steam_app_id.
STEAM_APP_ID_PREFIX = "steam_app_"

# Floor between audio passes when nothing about the sealed state changed. Each pass shells
# out to pw-dump, and niri emits a window event on every TITLE change: a fullscreen video
# player that puts the timestamp in its title would otherwise drive one dump per update.
# A real transition bypasses this, so nothing user-visible is ever delayed by it.
AUDIO_MIN_INTERVAL_SECONDS = 0.3

# How long "no window focused" is treated as a blip rather than a real state. Covers the
# event-ordering race when the overview opens (focus is dropped one event before the
# overview is announced). Anything longer is a real unfocused desktop: switching desktops
# leaves a workspace with no active window, and that must NOT read as "still in fullscreen".
FOCUS_GRACE_SECONDS = 1.0

log = logging.getLogger("fullscreen-focus")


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


def ancestry(pid: int, limit: int = 64) -> set[int]:
    """A pid and every process above it.

    Collected in one walk rather than asking "is X an ancestor" per candidate window: a
    Proton game's audio comes from a descendant in its wine tree, not from the process
    owning the window, so the walk is unavoidable, but it only has to happen once.
    """
    out: set[int] = set()
    current: int | None = pid
    for _ in range(limit):
        if current is None or current <= 1:
            return out
        out.add(current)
        current = parent_pid(current)
    return out


def read_steam_app_id(pid: int) -> str | None:
    """The Steam app id a process was launched under, from its environment, or None.

    Steam exports SteamAppId into every process it starts and children inherit it, so any
    process in a Proton game's tree carries the id that also names its window
    (`steam_app_<id>`, from xwayland-satellite). Nothing else links the two: niri reports
    XWAYLAND-SATELLITE'S pid for every X11 window, so ancestry can never reach the game, and
    a wine stream's application.name is the executable or the engine's internal project name
    ("Hordeguard.exe", "Tyr"), which need share nothing with the Steam title.

    Reading /proc/<pid>/environ needs ptrace permission, and yama's ptrace_scope=1 (the
    default here) grants it only over our own descendants. A game launched from this
    session's Steam qualifies. One whose tree was reparented does not, and that is why this
    is a signal rather than the answer: unreadable returns None and falls through to the
    others, never to "no owner".
    """
    try:
        with open(f"/proc/{pid}/environ", "rb") as handle:
            environ = handle.read()
    except OSError:
        return None
    for entry in environ.split(b"\0"):
        if entry.startswith(b"SteamAppId="):
            value = entry[len(b"SteamAppId="):].decode("utf-8", "replace")
            return value or None
    return None


def playback_streams() -> list[tuple[int, int, str, str]]:
    """Every PipeWire playback stream as (node id, owning pid, media name, app name)."""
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
            streams.append(
                (
                    node_id,
                    pid,
                    props.get("media.name") or "",
                    props.get("application.name") or "",
                )
            )
    return streams


# What the seal puts in place of whatever `recent-windows` the live config declares.
#
# OFF, and not merely "no binds": an ABSENT node means niri's DEFAULTS, which is its
# most-recently-used switcher back on Alt+Tab, so deleting the node would arm the switcher
# rather than disarm it.
#
# It has to go, and the reason is worse than "an extra key in a game". Opening that
# switcher takes the keyboard, and niri then reports NO focused window - which is exactly
# the signal this daemon reads as "the fullscreen window was left". Past FOCUS_GRACE_SECONDS
# the seal lifts and the WHOLE desktop bind set comes back while the game is still filling
# the screen. Measured 2026-08-25: sealed and idle, the seal holds indefinitely; one held
# Mod+Tab drops it mid-hold. A switcher that never touches the window still cannot be a way
# out of the seal, because being up at all is indistinguishable from having left.
SEAL_RECENT_WINDOWS = "recent-windows {\n    off\n}\n"


def strip_top_level_block(config: str, name: str) -> str | None:
    """The config text with its top-level `<name> { ... }` block removed.

    Brace counting ignores anything after `//`, because this config comments out example
    snippets that contain braces and a naive count trips over them. Returns None if no such
    block is found; for `binds` that means the file is not what we think it is and must be
    left alone, while for an optional node it just means there was nothing to remove.

    TOP-LEVEL means column zero, and the anchor below is why. niri has more than one node
    that owns a `binds` block: `recent-windows` (its own most-recently-used switcher) holds
    an indented one, and an anchor that tolerated leading whitespace ate that instead -
    leaving `recent-windows { }`, which is not "no switcher" but "the node's DEFAULTS", so
    the switcher reappeared on its default Alt+Tab inside a sealed game. A future niri
    release can add a third such node; column zero is what keeps this honest for all of
    them, since only the real one is unindented.
    """
    kept: list[str] = []
    depth: int | None = None
    found = False
    for line in config.splitlines(keepends=True):
        code = line.split("//", 1)[0]
        if depth is None:
            if re.match(rf"{re.escape(name)}\s*\{{", code):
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


def drain(stdout, events: queue.Queue) -> None:
    """Move event lines off niri's socket as fast as they arrive, and do nothing else.

    This is the ONLY thing on its thread, deliberately. niri DISCONNECTS an event-stream
    client that stops reading ("disconnecting IPC event stream client because it is reading
    events too slowly"), and every job this daemon does shells out: load-config-file, a wpctl
    per stream, systemctl. Handling events on the reading thread meant a config swap stopped
    the reads for as long as those took, while the reload itself made niri emit the burst
    that overflowed the client. niri dropped us mid-game, roughly 25ms after each swap.

    The None is the end-of-stream sentinel, in a finally so it is sent on any exit path: the
    consumer would otherwise wait forever on a socket that is already closed.
    """
    try:
        for line in iter(stdout.readline, ""):
            events.put(line)
    finally:
        events.put(None)


class FullscreenFocus:
    def __init__(
        self,
        app_id_patterns: list[str],
        pause_units: list[str],
        resume_units: list[str] | None = None,
        niri_config: str | None = None,
        fullscreen_binds: str | None = None,
        isolate_fullscreen: bool = True,
        exempt_stream_patterns: list[str] | None = None,
    ) -> None:
        self.patterns = [re.compile(p) for p in app_id_patterns]
        self.exempt_streams = [re.compile(p) for p in (exempt_stream_patterns or [])]
        self.pause_units = pause_units
        self.resume_units = resume_units or []
        self.isolate_fullscreen = isolate_fullscreen
        self.niri_config = niri_config
        self.fullscreen_binds = fullscreen_binds

        # niri state, rebuilt from the event stream.
        self.windows: dict[int, dict] = {}
        self.workspace_output: dict[int, str] = {}
        self.output_size: dict[str, tuple[int, int]] = {}
        self.focused: int | None = None
        self.overview_open = False
        self.last_sealed: int | None = None
        self.focus_lost_at: float = 0.0
        # Which window each workspace considers active, and which workspace is focused.
        # Together they answer "what is on screen" when no window holds the keyboard,
        # which is what effective_focus is for.
        self.workspace_active: dict[int, int | None] = {}
        self.focused_workspace: int | None = None

        # Our own state, i.e. everything we must undo.
        self.muted_nodes: set[int] = set()
        self.units_paused = False
        self.config_applied = False

        # The generated config is built once and reused: its only input is the live config,
        # so it is rebuilt when that file's mtime moves, not on every transition.
        self.generated_path: str | None = None
        self.generated_from_mtime: float | None = None

        # Debounce bookkeeping for the expensive unit swap.
        self.units_want: bool = False
        self.units_deadline: float | None = None

        # Rate-limit bookkeeping for the audio pass.
        self.audio_key: tuple | None = None
        self.audio_ran: float = 0.0

        # Steam app id per stream pid, cached because a process's environment never changes
        # and the sweep would otherwise re-read /proc every two seconds. Pruned to the pids
        # actually seen, so a recycled pid cannot inherit a dead game's id.
        self.steam_ids: dict[int, str | None] = {}

        # Crash-safety record of what we have muted. Runtime dir, so it cannot outlive the
        # session it describes.
        runtime = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
        self.muted_state = os.path.join(runtime, "fullscreen-focus.muted")
        self.muted_saved: set[int] = set()

        # voxtype publishes idle/recording/transcribing here (state_file = "auto"). Read to
        # avoid swapping the dictation daemon out from under a take in progress.
        self.voxtype_state = os.path.join(runtime, "voxtype", "state")

    # ---- classification -------------------------------------------------------------

    def matches_app_id(self, window_id: int | None) -> bool:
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
        Compared per output, since parked workspaces live on DP-1 at a different size.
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
        """A window worth sealing off: fullscreen, or a configured app-id."""
        return self.matches_app_id(window_id) or (
            self.isolate_fullscreen and self.is_fullscreen(window_id)
        )

    def effective_focus(self) -> int | None:
        """The window that is IN FRONT, which is not always the one holding the keyboard.

        A LAYER SURFACE TAKING THE KEYBOARD IS NOT LEAVING, and niri gives no way to say so
        directly: when slurp, the launcher or the notification centre grabs input, niri
        emits WindowFocusChanged{id:null} and that is the whole story. Read literally it
        says the fullscreen window was left, which is how the capture ladder came to unseal
        the session it was invoked from: every one of Hyper+1..6 opens slurp first, so the
        picker alone dropped the binds and unmuted the game still filling the screen.

        The focused workspace's active window is the signal that survives it. Verified on
        the live event stream: opening slurp over a fullscreen window emits the null focus
        and NO WorkspaceActiveWindowChanged, so the workspace still names the window that
        is on screen. Focusing a real window emits both, so a window that genuinely takes
        over is still seen as taking over.

        THE FALLBACK NEEDS NO TIMER because it cannot get stuck the way an unfocused hold
        can (see sealed_window). Its bound is niri's own state: switching to an empty
        workspace makes the active window None, which resolves to None here, so the
        stranded-and-muted-forever case that comment warns about resolves itself.
        """
        if self.focused is not None:
            return self.focused
        active = self.workspace_active.get(self.focused_workspace)
        return active if active in self.windows else None

    def focused_sealed(self) -> int | None:
        """The sealed window that is in front RIGHT NOW, with no holding of any kind.

        The overview counts as leaving, immediately and deliberately. It is the escape
        hatch, so the desktop's own keys have to work while it is open, and pressing Hyper+D
        must silence the fullscreen window you just left rather than leave it playing at
        you while you look around. Checked FIRST, before the effective_focus fallback,
        because the overview also nulls the focus and its workspace still names the window
        underneath: without the ordering, the fallback would seal the escape hatch shut.
        """
        focus = self.effective_focus()
        if self.overview_open or not self.should_isolate(focus):
            return None
        return focus

    def sealed_window(self) -> int | None:
        """Like focused_sealed but holding state across the overview and a focus-loss BLIP.

        Audio and the dictation daemon must not react to a glance at the overview: one is
        jarring, the other restarts a process. Holding is not the same as ignoring the
        overview flag, because opening the overview also MOVES FOCUS, and niri emits that
        first: the observed order is WindowFocusChanged{id:null} then
        OverviewOpenedOrClosed{is_open:true}. A check that only honoured the flag would
        already have dropped the state one event earlier.

        It reads focus through effective_focus for the same reason focused_sealed does: a
        layer surface holding the keyboard is not leaving, and the dictation watcher should
        stay stopped while a capture picker is up rather than come back mid-drag.

        THE HOLD ON UNFOCUSED IS TIME-BOUNDED, and dropping that bound would be the worst
        bug this daemon can have. "No window focused" is not only a blip on this desktop:
        switching desktops leaves a workspace with no active window, so focus sits at None
        indefinitely. An unbounded hold treats that as "the fullscreen window is still in
        front" forever, which strands every other app muted with nothing on screen to
        explain why, and presents as a session that randomly lost its audio. The bound is
        still needed with effective_focus in front of it: that fallback resolves the cases
        where the workspace names a window, and hands this one the cases where it does not.
        """
        if self.overview_open:
            return self.last_sealed if self.last_sealed in self.windows else None
        focus = self.effective_focus()
        if focus is None:
            blip = time.monotonic() - self.focus_lost_at < FOCUS_GRACE_SECONDS
            if blip:
                return self.last_sealed if self.last_sealed in self.windows else None
            self.last_sealed = None
            return None
        self.last_sealed = focus if self.should_isolate(focus) else None
        return self.last_sealed

    def any_sealed(self) -> bool:
        return any(self.should_isolate(w) for w in self.windows)

    def set_focus(self, window_id: int | None) -> None:
        """Record focus, and when it goes away, when it went away.

        The timestamp is what lets sealed_window tell a one-event blip (the overview about
        to open) from a desktop that genuinely has nothing focused.
        """
        if window_id is None and self.focused is not None:
            self.focus_lost_at = time.monotonic()
        self.focused = window_id

    # ---- crash safety ---------------------------------------------------------------

    def save_muted(self) -> None:
        """Write down what we have muted, so an unclean exit can be undone.

        Cheap: a handful of integers to tmpfs, only when the set changes.
        """
        if self.muted_nodes == self.muted_saved:
            return
        try:
            with open(self.muted_state, "w", encoding="utf-8") as handle:
                handle.write("\n".join(str(n) for n in sorted(self.muted_nodes)))
        except OSError as exc:
            log.warning("cannot write %s: %s", self.muted_state, exc)
            return
        self.muted_saved = set(self.muted_nodes)

    def recover_muted(self) -> None:
        """Unmute whatever a previous run left behind, before doing anything else.

        SIGKILL skips teardown entirely, and systemd restarts us with an empty muted set,
        so without this the streams that run had muted stay muted with nothing tracking
        them: silent audio with no way back short of a reboot. Node ids are still valid
        within a session, which is exactly the case this covers. Across a reboot there is
        nothing to recover, because audio/pipewire.nix stops WirePlumber persisting mute.
        """
        try:
            with open(self.muted_state, encoding="utf-8") as handle:
                stale = [int(line) for line in handle.read().split()]
        except (OSError, ValueError):
            return
        for node_id in stale:
            run("wpctl", "set-mute", str(node_id), "0")
        if stale:
            log.info("recovered %d stream(s) left muted by a previous run", len(stale))
        try:
            os.unlink(self.muted_state)
        except OSError:
            pass

    # ---- the three jobs -------------------------------------------------------------

    def generated_config(self) -> str | None:
        """Path to the cut-down config, rebuilt only when the live config changes."""
        if not self.niri_config or not self.fullscreen_binds:
            return None
        try:
            mtime = os.stat(self.niri_config).st_mtime
        except OSError as exc:
            log.warning("cannot stat %s: %s", self.niri_config, exc)
            return None
        if self.generated_path and self.generated_from_mtime == mtime:
            return self.generated_path

        try:
            live = open(self.niri_config, encoding="utf-8").read()
            binds = open(self.fullscreen_binds, encoding="utf-8").read()
        except OSError as exc:
            log.warning("cannot read config: %s", exc)
            return None

        stripped = strip_top_level_block(live, "binds")
        if stripped is None:
            log.warning("no binds block in %s; leaving binds alone", self.niri_config)
            return None

        # The switcher node is replaced, never merely dropped - see SEAL_RECENT_WINDOWS.
        # Absent from the live config is the same case: emit the off-node regardless, or
        # niri's defaults arm the switcher inside the seal.
        without_switcher = strip_top_level_block(stripped, "recent-windows")
        if without_switcher is not None:
            stripped = without_switcher

        out = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "niri-fullscreen.kdl")
        try:
            with open(out, "w", encoding="utf-8") as handle:
                handle.write(stripped + "\n" + SEAL_RECENT_WINDOWS + "\n" + binds)
        except OSError as exc:
            log.warning("cannot write %s: %s", out, exc)
            return None

        # Never hand niri something unvalidated: a broken config here would be a session
        # with no working keys while a fullscreen window holds the screen.
        if run("niri", "validate", "-c", out) is None:
            log.error("generated config failed validation; not switching")
            return None

        self.generated_path = out
        self.generated_from_mtime = mtime
        log.info("regenerated fullscreen config")
        return out

    def reconcile_binds(self) -> None:
        if not self.niri_config or not self.fullscreen_binds:
            return
        want = self.focused_sealed() is not None
        if want == self.config_applied:
            return
        path = self.generated_config() if want else self.niri_config
        if path is None:
            return
        if run("niri", "msg", "action", "load-config-file", "--path", path) is None:
            return
        self.config_applied = want
        log.info("binds: %s", "fullscreen set" if want else "normal set")

    def app_name_matches(self, app_name: str, window: dict) -> bool:
        """Whether a stream's `application.name` identifies this window.

        Containment both ways for the app-id, because the two are rarely spelled alike
        ("Godot Engine Editor" against app-id "Godot"). Against the title it is a whole-word
        match only: a three-letter game name must not match inside a longer word.
        """
        name = app_name.strip().lower()
        # Wine reports the EXECUTABLE, not the app: "Hordeguard.exe" against a window titled
        # "Hordeguard". Without this the whole-word match below can never fire for a Proton
        # game, which is the case that most needs a fallback, since ancestry cannot reach an
        # X11 window at all.
        if name.endswith(".exe"):
            name = name[: -len(".exe")]
        if len(name) < APP_MATCH_MIN_CHARS:
            return False
        app_id = (window.get("app_id") or "").lower()
        if app_id and (name in app_id or app_id in name):
            return True
        title = (window.get("title") or "").lower()
        if not title:
            return False
        return re.search(rf"(?<!\w){re.escape(name)}(?!\w)", title) is not None

    def steam_app_id(self, pid: int) -> str | None:
        """read_steam_app_id, memoised for the duration of the stream's life."""
        if pid not in self.steam_ids:
            self.steam_ids[pid] = read_steam_app_id(pid)
        return self.steam_ids[pid]

    def stream_windows(self, pid: int, media_name: str, app_name: str) -> list[int]:
        """The windows a playback stream could be coming from, most specific signal first.

        No single signal is enough, and the reasons are worth stating because each one is a
        bug someone will otherwise re-find:

        1. The Steam app id in the stream's environment, against the `steam_app_<id>` window
           that xwayland-satellite created for it. EXACT, and the only signal that works for
           a Proton game whose audio names share nothing with its Steam title (an Unreal
           game announces itself by the engine's project name). Tried first because when it
           answers at all, it is right.

        2. The stream's own name, matched inside a window title. A browser names each audio
           stream after the page producing it ("<page> - YouTube" appears inside the title
           "<page> - YouTube - Google Chrome"). This is the ONLY thing that separates two
           windows of one browser, which share a process and are otherwise identical.

        3. Process ancestry. Correct for Wayland-native apps, and it walks the tree because
           a Proton game's audio comes from a descendant in its wine tree rather than from
           the process owning the window.

        4. The stream's application name. REQUIRED, not a nicety: niri reports
           XWAYLAND-SATELLITE'S pid for every X11 window, so ancestry finds nothing at all
           for a Steam game and would lump every X11 window together if it ever did match.

        Signals 3 and 4 are unioned rather than ranked, because a stream with more possible
        owners is a stream we are less willing to mute. AN EMPTY RESULT MEANS "NO IDEA", not
        "belongs to nothing", and reconcile_audio treats it that way.
        """
        steam_id = self.steam_app_id(pid)
        if steam_id is not None:
            want = STEAM_APP_ID_PREFIX + steam_id
            steam = [
                window_id
                for window_id, window in self.windows.items()
                if (window.get("app_id") or "") == want
            ]
            if steam:
                return steam

        if len(media_name) >= MEDIA_MATCH_MIN_CHARS:
            exact = [
                window_id
                for window_id, window in self.windows.items()
                if media_name.lower() in (window.get("title") or "").lower()
            ]
            if exact:
                return exact

        pids = ancestry(pid)
        owners = {
            window_id
            for window_id, window in self.windows.items()
            if isinstance(window.get("pid"), int) and window["pid"] in pids
        }
        owners |= {
            window_id
            for window_id, window in self.windows.items()
            if self.app_name_matches(app_name, window)
        }
        return sorted(owners)

    def stream_exempt(self, media_name: str, app_name: str) -> bool:
        """Whether this stream is never ours to mute, whatever is in front.

        Matched on the stream's own names, not on an owning window, because the streams
        that need this belong to a window that is BY DEFINITION not the one in front:
        Discord is not on screen while you are in a game, which is the entire reason its
        voice stream was being muted. No window-level signal can rescue that case.
        """
        return any(p.search(app_name) or p.search(media_name) for p in self.exempt_streams)

    def reconcile_audio(self) -> None:
        # Guarded, not merely rate-limited: WindowOpenedOrChanged fires on every title
        # change, so without this a terminal with a live status line would drive a full
        # pw-dump per repaint.
        if not self.muted_nodes and not self.any_sealed():
            return

        # No holding here, unlike the dictation swap: audio must follow focus the instant it
        # moves, including into the overview.
        active = self.focused_sealed()

        # Rate limit, but only while the picture is unchanged: a genuine change in what is
        # sealed or focused always runs immediately, so muting never lags behind the user.
        key = (active, frozenset(w for w in self.windows if self.should_isolate(w)))
        now = time.monotonic()
        if key == self.audio_key and now - self.audio_ran < AUDIO_MIN_INTERVAL_SECONDS:
            return
        self.audio_key = key
        self.audio_ran = now

        seen: set[int] = set()
        seen_pids: set[int] = set()
        for node_id, pid, media_name, app_name in playback_streams():
            seen.add(node_id)
            seen_pids.add(pid)
            # THE RULE, in two halves that together mean "a fullscreen window is audible
            # only while you are looking at it":
            #
            #   1. A fullscreen window IN FRONT is the only thing making sound. Everything
            #      else is muted, whether that is another fullscreen window, a windowed app
            #      or a background player.
            #   2. A fullscreen window that is NOT in front is muted, full stop, even when
            #      nothing fullscreen has focus. Leaving one (Hyper+D to the overview, or
            #      moving to another workspace) silences it immediately, because being
            #      fullscreen somewhere off-screen is not a reason to keep hearing it.
            #
            # Everything that is not fullscreen keeps behaving normally: with no fullscreen
            # window in front, ordinary windows are never touched.
            #
            # Uncertainty always resolves in favour of what is in front. If a stream MIGHT
            # belong to the focused window it plays, and a stream that might belong to an
            # ordinary window is never muted, because silencing what the user is actually
            # looking at is the worst outcome available here.
            owners = self.stream_windows(pid, media_name, app_name)
            if self.stream_exempt(media_name, app_name):
                # EXEMPT BEATS ATTRIBUTION, so this is checked before the owner set is
                # consulted at all: see stream_exempt. A stream that is already muted when
                # its pattern is added, or left muted by an unclean exit, takes the unmute
                # branch below on this same pass, so the fix reaches a live session without
                # restarting anything.
                mute = False
            elif not owners:
                # NO OWNER MEANS NO IDEA, AND NO IDEA NEVER MUTES. This is the whole
                # "uncertainty resolves in favour of what is in front" rule, and it used to
                # be applied in only one of the two branches below: with a fullscreen window
                # focused, `active not in owners` is trivially true for an empty owner set,
                # so every stream we could not attribute was silenced. That is precisely a
                # Proton game muting ITSELF, because none of the signals can reach an X11
                # window unaided, and it presents as "sound only works in the overview".
                #
                # The cost of the safe direction is that an unattributable BACKGROUND stream
                # keeps playing while you game. That is the right trade: anything with a
                # real pid (every Wayland app, every browser) is still attributed and still
                # muted, so in practice this only spares the wine streams it has to.
                mute = False
            elif active is not None:
                mute = active not in owners
            else:
                mute = all(self.should_isolate(w) for w in owners)

            if mute and node_id not in self.muted_nodes:
                if run("wpctl", "set-mute", str(node_id), "1") is not None:
                    self.muted_nodes.add(node_id)
                    log.info("muted %s (node %s)", app_name or pid, node_id)
            elif not mute and node_id in self.muted_nodes:
                # Unmuting does NOT require the window to still be sealed or to still exist.
                # A stream muted for a window that has since left fullscreen or closed must
                # come back, or that app is silent for the rest of the session.
                if run("wpctl", "set-mute", str(node_id), "0") is not None:
                    self.muted_nodes.discard(node_id)
                    log.info("unmuted %s (node %s)", app_name or pid, node_id)

        # Streams that vanished while muted cannot be unmuted and must not stay tracked: a
        # recycled node id would otherwise be mistaken for one of ours. The Steam id cache
        # is pruned the same way and for the same reason, one level down: a recycled PID
        # must not inherit a dead game's app id.
        self.muted_nodes &= seen
        self.steam_ids = {pid: v for pid, v in self.steam_ids.items() if pid in seen_pids}
        self.save_muted()

    def voxtype_busy(self) -> bool:
        """Whether voxtype is mid-take, from the state file it maintains itself.

        Unknown or unreadable counts as NOT busy: this must never be able to wedge the swap
        permanently, and the cost of getting it wrong in that direction is one lost take
        rather than dictation stuck in the wrong mode for the rest of the session.
        """
        try:
            with open(self.voxtype_state, encoding="utf-8") as handle:
                return handle.read().strip() in ("recording", "transcribing")
        except OSError:
            return False

    def reconcile_units(self) -> None:
        if not self.pause_units and not self.resume_units:
            return
        want = self.sealed_window() is not None

        # Debounced, because swapping restarts a daemon that loads a speech model. A state
        # that has not settled is not acted on at all.
        if want != self.units_want:
            self.units_want = want
            self.units_deadline = time.monotonic() + UNIT_DEBOUNCE_SECONDS
            return
        if want == self.units_paused:
            self.units_deadline = None
            return
        if self.units_deadline is None or time.monotonic() < self.units_deadline:
            return

        # NEVER swap mid-dictation. Stopping voxtype while it is recording or transcribing
        # kills the take: the audio is lost, nothing is typed, and the on-screen indicator
        # is left behind by a process that no longer exists. That is what "dictation got
        # stuck" looks like, and it is trivially reachable, because clicking away from a
        # fullscreen app WHILE TALKING is a normal thing to do. The swap simply waits: the
        # deadline is left in place, the sweep keeps this armed, and it lands the moment
        # voxtype goes idle.
        if self.voxtype_busy():
            return
        self.units_deadline = None

        # Order matters: stop before start. The two voxtype daemons contend for the same
        # microphone and typing path, so they must never overlap.
        stopping = self.pause_units if want else self.resume_units
        starting = self.resume_units if want else self.pause_units
        if stopping and run("systemctl", "--user", "stop", *stopping) is None:
            return
        if starting and run("systemctl", "--user", "start", *starting) is None:
            return
        self.units_paused = want
        log.info("units: -%s +%s", " ".join(stopping) or "none", " ".join(starting) or "none")

    def reconcile(self) -> None:
        self.reconcile_binds()
        self.reconcile_audio()
        self.reconcile_units()

    # ---- teardown -------------------------------------------------------------------

    def restore(self) -> None:
        """Undo everything, on any exit path. Dictation must never stay stopped, audio must
        never stay muted, and the desktop must never stay on the cut-down binds."""
        for node_id in sorted(self.muted_nodes):
            run("wpctl", "set-mute", str(node_id), "0")
        self.muted_nodes.clear()
        self.save_muted()
        if self.units_paused:
            if self.resume_units:
                run("systemctl", "--user", "stop", *self.resume_units)
            if self.pause_units:
                run("systemctl", "--user", "start", *self.pause_units)
            self.units_paused = False
        if self.config_applied and self.niri_config:
            run("niri", "msg", "action", "load-config-file", "--path", self.niri_config)
            self.config_applied = False
        log.info("restored")

    # ---- event handling -------------------------------------------------------------

    def handle(self, event: dict) -> None:
        for kind, payload in event.items():
            if kind == "WorkspacesChanged":
                # Which output a workspace sits on is how a window's size is judged against
                # the right display: the desktops plugin parks most workspaces on the
                # invisible DP-1 parking output, with its own (much smaller) logical size.
                workspaces = payload.get("workspaces", [])
                self.workspace_output = {
                    w["id"]: w["output"] for w in workspaces if w.get("output")
                }
                # The full-state event, so it reseeds what effective_focus reads rather
                # than merging: a workspace that has gone away must not leave its old
                # active window behind to be resolved later.
                self.workspace_active = {w["id"]: w.get("active_window_id") for w in workspaces}
                self.focused_workspace = next(
                    (w["id"] for w in workspaces if w.get("is_focused")), self.focused_workspace
                )
                self.refresh_outputs()
            elif kind == "WorkspaceActiveWindowChanged":
                # The incremental half of the above, and the event that does NOT fire when
                # a layer surface takes the keyboard. That silence is the whole signal
                # effective_focus depends on.
                ws = payload.get("workspace_id")
                if ws is not None:
                    self.workspace_active[ws] = payload.get("active_window_id")
            elif kind == "WorkspaceActivated":
                # focused=false is an output's active workspace changing without the
                # keyboard following it, which must not move what effective_focus reads.
                if payload.get("focused"):
                    self.focused_workspace = payload.get("id")
            elif kind == "WindowsChanged":
                self.windows = {w["id"]: w for w in payload.get("windows", [])}
                self.set_focus(
                    next((w["id"] for w in payload.get("windows", []) if w.get("is_focused")), None)
                )
            elif kind == "WindowOpenedOrChanged":
                window = payload.get("window") or {}
                if "id" in window:
                    self.windows[window["id"]] = window
                    if window.get("is_focused"):
                        self.set_focus(window["id"])
            elif kind == "WindowLayoutsChanged":
                # The only event that reports a size change, and therefore the only way to
                # notice a window entering or leaving fullscreen. Without it the cached
                # layout goes stale and is_fullscreen answers from the old geometry.
                for entry in payload.get("changes", []):
                    if len(entry) == 2 and entry[0] in self.windows:
                        self.windows[entry[0]]["layout"] = entry[1]
            elif kind == "WindowClosed":
                closed = payload.get("id")
                self.windows.pop(closed, None)
                if self.focused == closed:
                    self.set_focus(None)
                if self.last_sealed == closed:
                    self.last_sealed = None
            elif kind == "WindowFocusChanged":
                self.set_focus(payload.get("id"))
            elif kind == "OverviewOpenedOrClosed":
                self.overview_open = bool(payload.get("is_open"))
            else:
                continue
            self.reconcile()

    def follow_events(self) -> bool:
        """Follow one connection to niri's event stream until it ends.

        True if it ended while niri is still up, i.e. the socket dropped and we should
        reconnect; False if niri itself is gone and there is nothing left to watch.
        """
        try:
            proc = subprocess.Popen(
                ["niri", "msg", "--json", "event-stream"],
                stdout=subprocess.PIPE,
                text=True,
                bufsize=1,
            )
        except (OSError, subprocess.SubprocessError) as exc:
            log.error("cannot open the event stream: %s", exc)
            return False
        assert proc.stdout is not None

        # Reading happens on its own thread (see drain) so that no reconcile step can stall
        # it. daemon=True because it blocks in readline() and must never hold up exit.
        events: queue.Queue = queue.Queue()
        threading.Thread(target=drain, args=(proc.stdout, events), daemon=True).start()
        try:
            while True:
                # The sweep is armed while something is sealed (to catch a late-starting
                # audio stream) or while a debounced swap is pending. Otherwise this blocks
                # purely on the event stream, so the daemon costs nothing to leave resident.
                timeout = None
                if self.muted_nodes or self.any_sealed() or self.units_deadline is not None:
                    timeout = SWEEP_SECONDS
                try:
                    line = events.get(timeout=timeout)
                except queue.Empty:
                    self.reconcile_audio()
                    self.reconcile_units()
                    continue
                if line is None:
                    break
                try:
                    self.handle(json.loads(line))
                except json.JSONDecodeError:
                    log.warning("unparseable event: %s", line.strip())
        finally:
            proc.terminate()
        # A niri that still answers means the SOCKET went, not the session.
        return run("niri", "msg", "version") is not None

    def run_forever(self) -> int:
        try:
            while True:
                if not self.follow_events():
                    log.error("niri is gone; exiting")
                    return 1
                # RECONNECT WITHOUT UNSEALING, and that is the point of this loop. restore()
                # is deliberately not called here: it hands the desktop's whole keymap back,
                # and a dropped IPC socket is not a reason to do that to a fullscreen game.
                # Losing the stream used to mean exiting, which unsealed the session for the
                # ~3s until systemd restarted us and it resealed - the binds leaked into the
                # game every time (six times in one session on 2026-08-21).
                #
                # Nothing niri holds changed while we were away, so config_applied still
                # describes it and the binds stay put; a fresh stream opens with a full state
                # dump, which resyncs the windows for anything missed in the gap.
                log.warning("event stream dropped; reconnecting")
                time.sleep(RECONNECT_SECONDS)
        finally:
            self.restore()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--app-id-pattern",
        action="append",
        default=[],
        metavar="REGEX",
        help="window app-id regex to seal off whether fullscreen or not (repeatable)",
    )
    parser.add_argument(
        "--pause-unit",
        action="append",
        default=[],
        metavar="UNIT",
        help="systemd user unit to stop while a fullscreen window is focused (repeatable)",
    )
    parser.add_argument(
        "--resume-unit",
        action="append",
        default=[],
        metavar="UNIT",
        help="systemd user unit to run ONLY while a fullscreen window is focused (repeatable)",
    )
    parser.add_argument(
        "--niri-config",
        metavar="PATH",
        help="live niri config; binds are swapped out of a copy of it while sealed",
    )
    parser.add_argument(
        "--fullscreen-binds",
        metavar="PATH",
        help="binds block to substitute in while sealed",
    )
    parser.add_argument(
        "--no-isolate-fullscreen",
        action="store_true",
        help="only seal windows matching --app-id-pattern, not any fullscreen window",
    )
    parser.add_argument(
        "--exempt-stream-pattern",
        action="append",
        default=[],
        metavar="REGEX",
        help="playback stream never muted, matched on PipeWire application.name or media.name (repeatable)",
    )
    args = parser.parse_args()

    logging.basicConfig(format="%(levelname)s %(message)s", level=logging.INFO, stream=sys.stderr)

    if not os.environ.get("NIRI_SOCKET"):
        # Exit 0, not 1: with Restart=on-failure a non-zero exit here would spin forever on
        # a session that is not niri, filling the journal for as long as the user is logged
        # in. Nothing to do is not a failure.
        log.error("NIRI_SOCKET is unset; not a niri session, nothing to do")
        return 0

    watcher = FullscreenFocus(
        args.app_id_pattern,
        args.pause_unit,
        resume_units=args.resume_unit,
        niri_config=args.niri_config,
        fullscreen_binds=args.fullscreen_binds,
        isolate_fullscreen=not args.no_isolate_fullscreen,
        exempt_stream_patterns=args.exempt_stream_pattern,
    )
    # SIGTERM is how systemd stops us, and the default disposition skips the finally block.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    watcher.recover_muted()
    return watcher.run_forever()


if __name__ == "__main__":
    sys.exit(main())
