"""Hold-to-talk watcher for voxtype: the triggers xremap cannot express.

Voxtype's own hotkey listener takes exactly ONE key (F13, fed by the Right
Ctrl modmap in input/mac-keys.nix). Every further trigger lands
here instead, driving the daemon through its signal interface (`voxtype
record start` / `stop`), which needs no key remapping at all:

  MIDDLE MOUSE, held HOLD_SECS: dictation starts at the threshold and
  release stops it. A short click (under the threshold) never reaches
  voxtype, so ordinary middle-click behavior is untouched.

  CAPS+Z (Hyper+Z): xremap expands held Caps into the four left modifiers
  (mac-keys.nix job 1), so on xremap's virtual device the chord is
  LeftCtrl+LeftAlt+LeftShift+LeftMeta plus Z. Dictation starts the instant
  Z goes down with all four held; releasing Z or any modifier stops it.
  This cannot live in xremap: a modmap sees single keys, never chords, and
  a keymap rule taps its output rather than holding it, so a chord->F13
  rule would give push-to-talk a zero-length press.

Why these are watcher triggers while Right Ctrl is a modmap: nothing
here GRABS, so a trigger key keeps its native meaning during the hold.
That is only acceptable when holding it is already a no-op. Holding
Hyper+Z asserts a chord nothing binds; holding an unremapped Right Ctrl
would assert Ctrl in the focused app (and crouch in a game), so that key
has to be destroyed at the modmap layer instead.

Not grabbing is not free: the focused app sees the chord too, and Ghostty
encoded it as CSI 122;16u, which an app reading as a plain Ctrl+Z acted on
(dictating into a terminal backgrounded whatever ran there). The swallow is
a niri BIND on Mod+Ctrl+Alt+Shift+Z (desktop/niri/config.kdl): niri consumes
a bound key and never forwards it, so no client sees the chord, while this
watcher still does because it reads evdev BELOW the compositor. The one gap
is a fullscreen window, where fullscreen-focus swaps that bind away and the
chord reaches the app; that is accepted rather than patched per-app, since
this watcher is stopped there too and the fullscreen bind set is meant to
stay small.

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
"""

import select
import subprocess
import time

import evdev
from evdev import ecodes

HOLD_SECS = 0.25
RESCAN_SECS = 10.0
VIRTUAL_NAMES = ("dotool", "ydotool", "keyd", "virtual")

CHORD_KEY = ecodes.KEY_Z
CHORD_MODS = frozenset((
    ecodes.KEY_LEFTCTRL,
    ecodes.KEY_LEFTALT,
    ecodes.KEY_LEFTSHIFT,
    ecodes.KEY_LEFTMETA,
))


def rescan(devs):
    """Open new devices with a middle button or the full chord; keep fds we have."""
    for path in evdev.list_devices():
        if path in devs:
            continue
        try:
            dev = evdev.InputDevice(path)
        except OSError:
            continue
        caps = set(dev.capabilities().get(ecodes.EV_KEY, []))
        name = (dev.name or "").lower()
        wanted = ecodes.BTN_MIDDLE in caps or (CHORD_KEY in caps and CHORD_MODS <= caps)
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
    last_scan = 0.0
    pressed_at = None  # middle-button press timestamp, pending the hold threshold
    mods_down = set()  # chord modifiers currently held
    owner = None  # which trigger started the active dictation: None|"mouse"|"chord"
    while True:
        now = time.monotonic()
        if now - last_scan > RESCAN_SECS or not devs:
            rescan(devs)
            last_scan = now
        # Poll fast while a press is pending so the hold threshold is sharp;
        # otherwise just wake occasionally for hotplug rescans.
        timeout = 0.05 if pressed_at is not None else 2.0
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
                        elif ev.value == 0:
                            pressed_at = None
                            if owner == "mouse":
                                voxtype("stop")
                                owner = None
                    elif ev.code in CHORD_MODS:
                        if ev.value == 1:
                            mods_down.add(ev.code)
                        elif ev.value == 0:
                            mods_down.discard(ev.code)
                            # Releasing Caps releases all four at once; first one ends it.
                            if owner == "chord":
                                voxtype("stop")
                                owner = None
                    elif ev.code == CHORD_KEY:
                        if ev.value == 1 and owner is None and mods_down == CHORD_MODS:
                            voxtype("start")
                            owner = "chord"
                        elif ev.value == 0 and owner == "chord":
                            voxtype("stop")
                            owner = None
            except OSError:
                # Device unplugged; drop it, rescan picks it up on return.
                devs.pop(dev.path, None)
        if (
            pressed_at is not None
            and owner is None
            and time.monotonic() - pressed_at >= HOLD_SECS
        ):
            voxtype("start")
            owner = "mouse"


main()
