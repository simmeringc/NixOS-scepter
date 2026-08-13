#!/usr/bin/env python3
"""Measure each mouse's DPI relative to a reference mouse, and print the values to declare
in my.input.mouseDpi (see input/mouse-dpi/mouse-dpi.nix).

DPI cannot be read out of a mouse: no standard HID report carries it, and a spec sheet only
lists the sensor maximum, not the stage the DPI button happens to be on. So we measure it.
DPI is counts per inch by definition, so dragging two mice the same physical distance and
counting the raw REL_X/REL_Y events they emit gives their DPI ratio directly. No ruler is
needed because only the ratio matters: libinput divides motion by the declared DPI, so
scaling every mouse in the table by the same factor changes nothing.

Report rate comes out of the same drag for free, since the spacing between motion reports is
the rate. It is printed alongside but is NOT a sensitivity input: rate is how often the mouse
speaks, DPI is how much it says per inch, and only the latter affects pointer speed. It reads
low unless the mouse is dragged briskly, because an idle mouse sends nothing at all.

Usage:
    measure-mouse-dpi [--reference NAME] [--reference-dpi N]

Plug both mice in BEFORE starting: devices are enumerated once, at startup. Drag each one the
same span the same number of times (mousepad edge to edge, five brisk passes each), then press
Ctrl-C.
"""

import argparse
import glob
import os
import select
import struct
import sys

# struct input_event on 64-bit Linux: struct timeval (two longs), then type, code, value.
EV_FORMAT = "llHHi"
EV_SIZE = struct.calcsize(EV_FORMAT)

EV_SYN = 0x00
SYN_REPORT = 0x00
EV_REL = 0x02
REL_X = 0x00
REL_Y = 0x01

# Gaps longer than this are the user pausing between drags, not the device reporting slowly,
# so they are excluded from the report-rate estimate.
MAX_REPORT_GAP_S = 0.05

# What libinput assumes for any mouse that does not declare a DPI, and therefore the scale
# every measurement here is expressed against.
LIBINPUT_DEFAULT_DPI = 1000


def sysfs_attr(event_node, attr):
    """Read one sysfs attribute of an event device, e.g. 'name' or 'id/vendor'."""
    sysname = os.path.basename(event_node)
    try:
        with open(f"/sys/class/input/{sysname}/device/{attr}") as fh:
            return fh.read().strip()
    except OSError:
        return ""


def is_mouse(event_node):
    """True when the kernel advertises both REL_X and REL_Y, i.e. it reports pointer motion.

    Checked against capabilities rather than the ID_INPUT_MOUSE udev property because gaming
    mice expose several event nodes and only one of them actually carries the motion.
    """
    rel = sysfs_attr(event_node, "capabilities/rel")
    try:
        bits = int(rel, 16)
    except ValueError:
        return False
    return bool(bits & (1 << REL_X)) and bool(bits & (1 << REL_Y))


def open_mice():
    """Open every readable mouse event node, keyed by file descriptor."""
    watched = {}
    for node in sorted(glob.glob("/dev/input/event*"), key=lambda p: int(p[16:])):
        if not is_mouse(node):
            continue
        try:
            fd = os.open(node, os.O_RDONLY | os.O_NONBLOCK)
        except OSError as err:
            print(f"skipping {node}: {err}", file=sys.stderr)
            continue
        watched[fd] = {
            "node": node,
            "name": sysfs_attr(node, "name") or os.path.basename(node),
            "vendor": sysfs_attr(node, "id/vendor"),
            "product": sysfs_attr(node, "id/product"),
            "counts": 0,
            "gaps": [],
            "last_report": None,
            "moved_in_packet": False,
        }
    return watched


def report_rate_hz(gaps):
    """Estimate the device's report rate from the gaps between motion reports.

    A mouse only sends a report when it has motion to report, so gaps measure how fast the
    hand is moving as much as how fast the device polls, and any average of them under-reports.
    The polling interval is the FLOOR the gaps cannot go below, so a low percentile is taken
    rather than a median. Not the raw minimum, which a single coalesced pair of reports would
    throw. This still reads low unless the mouse is dragged briskly enough to have something
    to say every interval.
    """
    usable = sorted(g for g in gaps if 0 < g <= MAX_REPORT_GAP_S)
    if len(usable) < 20:
        return None
    return 1.0 / usable[len(usable) // 10]


def collect(watched):
    """Accumulate motion counts until interrupted. Returns the devices that actually moved."""
    poller = select.poll()
    for fd in watched:
        poller.register(fd, select.POLLIN)

    try:
        while True:
            for fd, _ in poller.poll(500):
                info = watched[fd]
                try:
                    data = os.read(fd, EV_SIZE * 256)
                except (BlockingIOError, OSError):
                    continue
                for off in range(0, len(data) - EV_SIZE + 1, EV_SIZE):
                    sec, usec, etype, code, value = struct.unpack_from(EV_FORMAT, data, off)
                    # Absolute value, so back-and-forth passes accumulate instead of cancelling.
                    if etype == EV_REL and code in (REL_X, REL_Y):
                        info["counts"] += abs(value)
                        info["moved_in_packet"] = True
                    # One hardware report ends at each SYN_REPORT, so the spacing between the
                    # ones carrying motion IS the report rate. Kernel timestamps are used
                    # rather than clock readings here: they are taken at the driver, before
                    # any delay this script might add.
                    elif etype == EV_SYN and code == SYN_REPORT and info["moved_in_packet"]:
                        info["moved_in_packet"] = False
                        now = sec + usec / 1_000_000
                        if info["last_report"] is not None:
                            info["gaps"].append(now - info["last_report"])
                        info["last_report"] = now
            moved = [i for i in watched.values() if i["counts"]]
            if moved:
                line = "   ".join(f"{i['name'][:24]}: {i['counts']:>7}" for i in moved)
                print("\r  " + line[:180].ljust(180), end="", flush=True)
    except KeyboardInterrupt:
        print()
    return [i for i in watched.values() if i["counts"]]


def main():
    parser = argparse.ArgumentParser(
        # Set explicitly: argv[0] is the script's /nix/store path, not the command name.
        prog="measure-mouse-dpi",
        description="Measure mouse DPI relative to a reference mouse.",
        epilog="Drag each mouse the same distance the same number of times, then Ctrl-C.",
    )
    parser.add_argument(
        "--reference",
        metavar="NAME",
        help="Substring of the name of the mouse whose speed you like. "
        "Defaults to the one that emitted the fewest counts, i.e. the slowest.",
    )
    parser.add_argument(
        "--reference-dpi",
        type=int,
        default=LIBINPUT_DEFAULT_DPI,
        metavar="N",
        help=f"DPI already declared for the reference mouse (default: {LIBINPUT_DEFAULT_DPI}, "
        "which is what libinput assumes when nothing is declared).",
    )
    args = parser.parse_args()

    watched = open_mice()
    if not watched:
        print(
            "No readable mice found. This needs read access to /dev/input/event*, "
            "so run it as a user in the 'input' group.",
            file=sys.stderr,
        )
        return 1

    print("Watching:")
    for info in watched.values():
        print(f"  {info['node']:<20} {info['name']}")
    print(
        "\nDrag each mouse the SAME distance the SAME number of times.\n"
        "Mousepad edge to edge, five brisk passes each, is plenty. Ctrl-C when done.\n"
    )

    moved = collect(watched)
    if len(moved) < 2:
        print("\nNeed motion from at least two mice to compare them.", file=sys.stderr)
        return 1

    if args.reference:
        matches = [i for i in moved if args.reference.lower() in i["name"].lower()]
        if not matches:
            print(f"\nNo mouse matched '{args.reference}'.", file=sys.stderr)
            return 1
        reference = matches[0]
    else:
        reference = min(moved, key=lambda i: i["counts"])

    print(f"\nReference: {reference['name']} at {args.reference_dpi} DPI\n")
    print("Measured:\n")
    for info in sorted(moved, key=lambda i: -i["counts"]):
        hz = report_rate_hz(info["gaps"])
        rate = f"{round(hz):>5} Hz or better" if hz else "  too little motion to time"
        print(f"  {info['name']:<28} {info['counts']:>8} counts   {rate}")

    print("\nDeclare these in my.input.mouseDpi.devices:\n")
    for info in sorted(moved, key=lambda i: -i["counts"]):
        # Equal feel means equal counts-per-declared-DPI, so the ratio of raw counts over the
        # same distance is exactly the ratio the declared DPI values must have.
        dpi = round(args.reference_dpi * info["counts"] / reference["counts"])
        print(f'  "{info["name"]}" = {{')
        print(f'    vendor = "{info["vendor"]}";')
        print(f'    product = "{info["product"]}";')
        print(f"    dpi = {dpi};")
        print("  };")
    print(
        "\nSet each `bus` to usb or bluetooth to match how the mouse is attached, "
        "then rebuild and replug."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
