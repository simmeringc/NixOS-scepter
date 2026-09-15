"""Hold-to-talk watcher for voxtype: the triggers xremap cannot express.

Voxtype's own hotkey listener takes exactly ONE key (F13, fed by the Right
Ctrl modmap in input/mac-keys.nix). Every further trigger lands
here instead, driving the daemon through its signal interface (`voxtype
record start` / `stop`), which needs no key remapping at all:

  MIDDLE MOUSE, held HOLD_SECS: dictation starts at the threshold and
  release stops it. A short click (under the threshold) never reaches
  voxtype, so ordinary middle-click behavior is untouched.

  CTRL+GRAVE, exactly Ctrl and nothing else down (2026-09-15, replacing
  ALT+GRAVE): dictation starts the instant Grave goes down and releasing
  Grave or Ctrl stops it - hold to talk. The exact-modifier check is what
  keeps it distinct from the latch chord below and from Caps+Grave
  (Caps expands to four modifiers, which matches neither).

  CTRL+SHIFT+GRAVE, the LATCH: one tap starts dictation and it stays on
  after everything is released, until a bare ESCAPE press stops it.
  Escape is not consumed (nothing here grabs), so the focused app sees
  that Escape too - accepted, a bare Escape is benign nearly everywhere
  and it is the exact gesture asked for.

  These cannot live in xremap: a modmap sees single keys, never chords,
  and a keymap rule taps its output rather than holding it, so a
  chord->F13 rule would give push-to-talk a zero-length press.

Why these are watcher triggers while Right Ctrl is a modmap: nothing
here GRABS, so a trigger key keeps its native meaning during the hold.
That is only acceptable when holding it is already a no-op. The trigger
chords are bound by nothing on this machine and are taken from every app
by the niri swallows below (Ctrl+` is an editor terminal toggle
elsewhere; nothing installed here wants it). Holding an unremapped Right
Ctrl would assert Ctrl in the focused app (and crouch in a game), so
that key has to be destroyed at the modmap layer instead.

Not grabbing is not free: the focused app sees a chord too, and Ghostty
once encoded Hyper+Z as CSI 122;16u, which an app reading it as a plain
Ctrl+Z acted on (dictating into a terminal backgrounded whatever ran
there). The swallows are niri BINDS on Ctrl+Grave and Ctrl+Shift+Grave
(desktop/niri/config.kdl): niri consumes a bound key and never forwards
it, so no client sees the chords, while this watcher still does because
it reads evdev BELOW the compositor. The one gap is a fullscreen window,
where fullscreen-focus swaps those binds away and the chords reach the
app; that is accepted rather than patched per-app, since this watcher is
stopped there too and the fullscreen bind set is meant to stay small.

Devices are watched READ-ONLY (no EVIOCGRAB): grabbing would mean
re-injecting everything through uinput, a full proxy. The cost for the
mouse: the compositor also sees the long press, so an app under the
cursor may treat it as a middle click (primary-selection paste), and a
long middle-DRAG (browser autoscroll, pan) also triggers dictation.
Physical keyboards are opened too but stay silent while xremap holds its
grab; the chord arrives via xremap's virtual device.

This service is STOPPED while a fullscreen window is focused
(fullscreen-focus pauseUnits), so both triggers die in a game; Right Ctrl
stays live there through voxtype's own listener.

Needs the "input" group (granted in voxtype.nix). Virtual devices from
our own injection stack (dotool/ydotool/keyd) are excluded so typed
output can never feed back into the listener; xremap's device is
deliberately NOT excluded, it is where the chord comes from.

ONE LOOP TIMES THE HOLD AND DOES THE HOUSEKEEPING, so anything slow in
it lands on the user as a longer hold. HOLD_SECS is what the hold should
be, not a floor: the loop sleeps to the exact threshold rather than
polling toward it, and rescan is both cheap now and never run while a
press is pending. Measure before adding work here - a rescan that
re-opened every non-matching device took half a second and pushed one
hold in ten past its threshold with nothing logged.
"""

import os
import select
import subprocess
import time

import evdev
from evdev import ecodes

HOLD_SECS = 0.5
RESCAN_SECS = 10.0
VIRTUAL_NAMES = ("dotool", "ydotool", "keyd", "virtual")

CHORD_KEY = ecodes.KEY_GRAVE
# In practice this is always the LEFT Ctrl: input/mac-keys.nix job 6 modmaps the physical
# Right Ctrl to F13, so no right Ctrl ever reaches this watcher. Both codes are listed
# anyway, so a keyboard plugged in without that remap still triggers.
#
# xremap SYNTHESIZES a left Ctrl for the mac clipboard chords (Super+C -> Ctrl+C), and this
# watcher reads xremap's own virtual device, so a synthetic Ctrl does count as held here.
# None of those rules emits Grave, so none of them can start a recording; the only exposure
# is a Grave pressed inside the few milliseconds one of them holds Ctrl down.
CTRL_KEYS = frozenset((ecodes.KEY_LEFTCTRL, ecodes.KEY_RIGHTCTRL))
SHIFT_KEYS = frozenset((ecodes.KEY_LEFTSHIFT, ecodes.KEY_RIGHTSHIFT))
# Every modifier is tracked so the chord checks can be EXACT: Ctrl+Grave must not
# fire with Shift down (that is the latch) nor under Caps/Hyper (four modifiers).
TRACKED_MODS = CTRL_KEYS | SHIFT_KEYS | frozenset((
    ecodes.KEY_LEFTALT,
    ecodes.KEY_RIGHTALT,
    ecodes.KEY_LEFTMETA,
    ecodes.KEY_RIGHTMETA,
))


def rescan(devs, seen):
    """Open devices with a middle button or the full chord; keep the fds we have.

    REJECTED paths are remembered, not just accepted ones. Only 8 of this machine's
    36 event devices match, and re-opening the other 28 to re-read their capabilities
    cost 430-490ms EVERY pass, 423ms of it in the four USB keyboard nodes alone.
    Remembering rejections takes a steady-state pass to 0.1ms.

    It mattered because this runs from the main loop, which is also what times the
    hold: a scan landing inside a pending press blocked the threshold check for its
    own duration and silently added half a second to that one hold. The main loop now
    also refuses to call this while a press is pending, so the two fixes are
    independent - either alone would do, and both together mean the hold is the hold.

    seen maps path -> INODE, because A PATH IS NOT AN IDENTITY. /dev/input/eventN is
    handed out by number and reused, so a node this rejected can come back as the
    mouse. Keyed on the path alone that mouse was lost permanently and silently: the
    node never read as absent at a scan, so nothing ever invalidated the rejection,
    and only a service restart brought the trigger back. devtmpfs allocates inodes
    from a counter that only increases, so a recreated node always reads as new. One
    stat() per node, 30us for all 36 - which is what buys the identity check.
    """
    stamps = {}
    for path in evdev.list_devices():
        try:
            stamps[path] = os.stat(path).st_ino
        except OSError:
            continue  # vanished between the listing and the stat
    # Forget every path whose node is gone or has been RECREATED, closing any fd held
    # for it: that fd refers to hardware that no longer exists.
    for path in [p for p, ino in seen.items() if stamps.get(p) != ino]:
        del seen[path]
        stale = devs.pop(path, None)
        if stale is not None:
            stale.close()
    for path, ino in stamps.items():
        if path in seen:
            continue
        try:
            dev = evdev.InputDevice(path)
        except OSError:
            # Not readable yet (udev may still be settling). Deliberately NOT recorded
            # in seen, so the next pass retries it.
            continue
        seen[path] = ino
        caps = set(dev.capabilities().get(ecodes.EV_KEY, []))
        name = (dev.name or "").lower()
        wanted = ecodes.BTN_MIDDLE in caps or (
            CHORD_KEY in caps and ecodes.KEY_LEFTCTRL in caps and ecodes.KEY_ESC in caps
        )
        if wanted and not any(v in name for v in VIRTUAL_NAMES):
            devs[path] = dev
        else:
            dev.close()


def voxtype(cmd):
    subprocess.run(
        ["voxtype", "record", cmd],
        check=False,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def main():
    devs = {}
    seen = {}  # examined path -> its inode, matched or not (see rescan)
    last_scan = 0.0
    pressed_at = None  # middle-button press timestamp, pending the hold threshold
    mouse_dev = None  # path of the device holding that button down
    mods_down = set()  # chord modifiers currently held
    owner = None  # which trigger started the active dictation: None|"mouse"|"chord"
    while True:
        now = time.monotonic()
        # PENDING means the button is down and its threshold has not fired yet. It is
        # NOT "the button is down": once dictation is running, pressed_at is stale and
        # counting down to a threshold that already passed yields a zero timeout, i.e.
        # a busy loop for as long as the button is held. Measured at 1.9M passes/s and
        # a pinned core through every recording before this was guarded on owner.
        pending = pressed_at is not None and owner is None
        # Never scan while pending: rescan blocks this loop, and a blocked loop cannot
        # check the threshold, so its duration is added to that one hold. Deferring
        # costs nothing - the press itself proves the mouse is present. Scans DO run
        # during an active recording, so hotplug still works through a long dictation.
        if not pending and (now - last_scan > RESCAN_SECS or not devs):
            rescan(devs, seen)
            last_scan = time.monotonic()  # re-read: a cold scan takes real time
        # Wake EXACTLY at the threshold while pending, rather than polling toward it
        # and discovering it late; otherwise just wake occasionally for hotplug.
        # select() returns early on a real event either way, so a release is still
        # handled the moment it arrives.
        timeout = max(0.0, HOLD_SECS - (now - pressed_at)) if pending else 2.0
        ready, _, _ = select.select(list(devs.values()), [], [], timeout)
        for dev in ready:
            try:
                for ev in dev.read():
                    if ev.type != ecodes.EV_KEY:
                        continue
                    # ev.value: 1 press, 0 release, 2 autorepeat (ignored).
                    if ev.code == ecodes.BTN_MIDDLE:
                        if ev.value == 1:
                            pressed_at = time.monotonic()
                            mouse_dev = dev.path
                        elif ev.value == 0:
                            pressed_at = None
                            mouse_dev = None
                            if owner == "mouse":
                                voxtype("stop")
                                owner = None
                    elif ev.code in TRACKED_MODS:
                        if ev.value == 1:
                            mods_down.add(ev.code)
                        elif ev.value == 0:
                            mods_down.discard(ev.code)
                            # Hold-to-talk ends on any modifier release; the latch
                            # deliberately survives everything except Escape.
                            if owner == "chord":
                                voxtype("stop")
                                owner = None
                    elif ev.code == CHORD_KEY:
                        ctrls = mods_down & CTRL_KEYS
                        shifts = mods_down & SHIFT_KEYS
                        others = mods_down - ctrls - shifts
                        if ev.value == 1 and owner is None and ctrls and not others:
                            voxtype("start")
                            # Shift latches, bare Ctrl is hold-to-talk.
                            owner = "latch" if shifts else "chord"
                        elif ev.value == 0 and owner == "chord":
                            voxtype("stop")
                            owner = None
                    elif ev.code == ecodes.KEY_ESC:
                        if ev.value == 1 and owner == "latch":
                            voxtype("stop")
                            owner = None
            except OSError:
                # Device unplugged, or a transient read error. Forget it from BOTH maps:
                # dropping it from devs alone would leave the path in seen, and rescan
                # skips seen paths, so a device that errored while its node stayed put
                # would never be reopened - the trigger silently dead until a replug.
                devs.pop(dev.path, None)
                seen.pop(dev.path, None)
        # The device holding the button is gone - unplugged, or dropped by a read
        # error - so no release can ever arrive from it. Left alone, a recording it
        # started ran until voxtype's own max_duration_secs cap: two minutes of every
        # other app ducked, then a two-minute transcript pasted at the cursor.
        if mouse_dev is not None and mouse_dev not in devs:
            mouse_dev = None
            pressed_at = None
            if owner == "mouse":
                voxtype("stop")
                owner = None
        if (
            pressed_at is not None
            and owner is None
            and time.monotonic() - pressed_at >= HOLD_SECS
        ):
            voxtype("start")
            owner = "mouse"


main()
