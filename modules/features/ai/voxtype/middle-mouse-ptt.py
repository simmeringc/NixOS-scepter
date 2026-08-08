"""Middle-mouse push-to-talk for voxtype.

Hold the middle mouse button for HOLD_SECS and dictation starts
(`voxtype record start`); release stops and transcribes. A short click
(under the threshold) never reaches voxtype, so ordinary middle-click
behavior is untouched.

Devices are watched READ-ONLY (no EVIOCGRAB): grabbing a pointer would
mean re-injecting all its events through uinput, a full proxy. The cost
of not grabbing: the compositor also sees the long press, so an app
under the cursor may treat it as a middle click (primary-selection
paste), and a >1s middle-DRAG (browser autoscroll, pan) also triggers
dictation. Acceptable for v1; revisit with a movement-cancel if it
bites.

Needs the "input" group (granted in voxtype.nix). Virtual devices from
our own injection stack (dotool/ydotool/keyd) are excluded so typed
output can never feed back into the listener.
"""

import select
import subprocess
import time

import evdev
from evdev import ecodes

HOLD_SECS = 0.25
RESCAN_SECS = 10.0
VIRTUAL_NAMES = ("dotool", "ydotool", "keyd", "virtual")


def rescan(devs):
    """Open any new devices that have a middle button; keep fds we have."""
    for path in evdev.list_devices():
        if path in devs:
            continue
        try:
            dev = evdev.InputDevice(path)
        except OSError:
            continue
        caps = dev.capabilities().get(ecodes.EV_KEY, [])
        name = (dev.name or "").lower()
        if ecodes.BTN_MIDDLE in caps and not any(
            v in name for v in VIRTUAL_NAMES
        ):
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
    pressed_at = None
    dictating = False
    while True:
        now = time.monotonic()
        if now - last_scan > RESCAN_SECS or not devs:
            rescan(devs)
            last_scan = now
        # Poll fast while a press is pending so the 1s threshold is sharp;
        # otherwise just wake occasionally for hotplug rescans.
        timeout = 0.05 if pressed_at is not None else 2.0
        ready, _, _ = select.select(list(devs.values()), [], [], timeout)
        for dev in ready:
            try:
                for ev in dev.read():
                    if ev.type != ecodes.EV_KEY or ev.code != ecodes.BTN_MIDDLE:
                        continue
                    if ev.value == 1:
                        pressed_at = time.monotonic()
                    elif ev.value == 0:
                        pressed_at = None
                        if dictating:
                            voxtype("stop")
                            dictating = False
            except OSError:
                # Device unplugged; drop it, rescan picks it up on return.
                devs.pop(dev.path, None)
        if (
            pressed_at is not None
            and not dictating
            and time.monotonic() - pressed_at >= HOLD_SECS
        ):
            voxtype("start")
            dictating = True


main()
