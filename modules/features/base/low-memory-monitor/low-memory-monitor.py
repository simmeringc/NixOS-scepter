"""org.freedesktop.LowMemoryMonitor on the system bus, fed by MemAvailable and PSI.

Chrome is the only consumer on this machine, and the reason this exists at all: every
memory-driven way of shedding tabs that Chrome ships is compiled out on Linux
(TotalMemoryLimitMb, DiscardOnCommitLimit, SustainedPMUrgentDiscarding and
InfiniteTabsFreezingOnMemoryPressure are all Windows or Mac; the platform pressure
evaluator returns nullptr). The one hook left open is this D-Bus interface, which Chrome
listens to when started with --enable-features=LinuxLowMemoryMonitor. So Chrome already
knows how to discard tabs under pressure; nothing on desktop Linux was telling it there
was any. This does.

The interface is a freedesktop one and this is a faithful implementation of it rather
than something Chrome-shaped, so the published level meanings are kept: 50 medium, 100
low, 255 critical. Which of those Chrome treats as its own "critical" is a Chrome-side
decision and lives with the browser flags, not here.

No shebang on purpose: writePython3Bin next door stamps one pointing at the interpreter
from this flake's locked nixpkgs, and runs flake8 over this file at build time.
"""

import argparse
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

BUS_NAME = "org.freedesktop.LowMemoryMonitor"
OBJECT_PATH = "/org/freedesktop/LowMemoryMonitor"

# Levels from the low-memory-monitor documentation. Chrome reads them as thresholds
# rather than an enum: >= its critical_level is critical, >= its moderate_level is
# moderate, anything less is no pressure at all.
LEVEL_NONE = 0
LEVEL_MEDIUM = 50
LEVEL_LOW = 100
LEVEL_CRITICAL = 255


def mem_available_percent():
    """MemAvailable as a percentage of MemTotal.

    MemAvailable rather than MemFree: free memory is meaningless on a machine that uses
    its spare RAM for page cache, which is every machine. This is the kernel's own
    estimate of what a new allocation could actually get without swapping.
    """
    total = None
    available = None
    with open("/proc/meminfo", encoding="ascii") as meminfo:
        for line in meminfo:
            if line.startswith("MemTotal:"):
                total = int(line.split()[1])
            elif line.startswith("MemAvailable:"):
                available = int(line.split()[1])
            if total is not None and available is not None:
                break
    if not total:
        # Unreadable or nonsense: report no pressure rather than invent an emergency.
        return 100.0
    return available / total * 100.0


def psi_some_avg10():
    """Share of the last 10s in which at least one task stalled on memory.

    A second opinion, and one that catches what MemAvailable cannot. This machine has
    77 GiB of swap, so it can be thrashing badly while MemAvailable still looks healthy;
    PSI measures the stall itself rather than the headroom.
    """
    try:
        with open("/proc/pressure/memory", encoding="ascii") as pressure:
            for line in pressure:
                if not line.startswith("some "):
                    continue
                for field in line.split()[1:]:
                    key, _, value = field.partition("=")
                    if key == "avg10":
                        return float(value)
    except (OSError, ValueError):
        # No PSI (kernel built without it) leaves MemAvailable as the only signal.
        pass
    return 0.0


class LowMemoryMonitor(dbus.service.Object):
    def __init__(self, bus, args):
        bus_name = dbus.service.BusName(BUS_NAME, bus, do_not_queue=True)
        super().__init__(bus_name, OBJECT_PATH)
        self.args = args
        self.last_level = LEVEL_NONE

    @dbus.service.signal(BUS_NAME, signature="y")
    def LowMemoryWarning(self, level):  # noqa: N802  (freedesktop signal name)
        """Emitted on the system bus. The decorator does the sending."""

    def current_level(self):
        available = mem_available_percent()
        stalled = psi_some_avg10()

        if available < self.args.emergency_percent or stalled >= self.args.psi_critical:
            return LEVEL_CRITICAL
        if available < self.args.critical_percent or stalled >= self.args.psi_low:
            return LEVEL_LOW
        if available < self.args.moderate_percent:
            return LEVEL_MEDIUM
        return LEVEL_NONE

    def tick(self):
        level = self.current_level()

        # Repeat while there is pressure rather than only on change. Chrome expires a
        # pressure vote 20 seconds after the last signal (kResetVotePeriod), so a
        # single edge-triggered emit would be forgotten and the machine would sit in
        # trouble with Chrome believing everything was fine. Repeating also drives
        # Chrome's discard loop, which sheds one page per pressure event rather than
        # emptying the tab strip at once.
        if level != LEVEL_NONE:
            self.LowMemoryWarning(dbus.Byte(level))
        elif self.last_level != LEVEL_NONE:
            self.LowMemoryWarning(dbus.Byte(LEVEL_NONE))

        if level != self.last_level:
            print(
                f"level {self.last_level} -> {level} "
                f"(MemAvailable {mem_available_percent():.1f}%, "
                f"PSI some avg10 {psi_some_avg10():.1f})",
                file=sys.stderr,
                flush=True,
            )
        self.last_level = level
        return True  # keep the GLib timeout running


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--interval", type=float, default=5.0,
                        help="seconds between checks; must stay well under Chrome's "
                             "20s vote expiry")
    parser.add_argument("--moderate-percent", type=float, default=25.0)
    parser.add_argument("--critical-percent", type=float, default=15.0)
    parser.add_argument("--emergency-percent", type=float, default=8.0)
    parser.add_argument("--psi-low", type=float, default=15.0)
    parser.add_argument("--psi-critical", type=float, default=30.0)
    args = parser.parse_args()

    DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()

    try:
        monitor = LowMemoryMonitor(bus, args)
    except dbus.exceptions.NameExistsException:
        # Something already owns the name, almost certainly a real low-memory-monitor.
        # Exit loudly rather than fight it: two publishers would interleave levels.
        print(f"{BUS_NAME} is already owned; refusing to start", file=sys.stderr)
        return 1
    except dbus.exceptions.DBusException as exc:
        # Overwhelmingly this is AccessDenied: the bus policy granting own= is missing,
        # or it names a user this process is not running as. Both are configuration
        # mistakes worth one readable line in the journal instead of a traceback.
        print(f"cannot own {BUS_NAME}: {exc}", file=sys.stderr)
        return 1

    print(
        f"owning {BUS_NAME}: medium <{args.moderate_percent}%, "
        f"low <{args.critical_percent}%, critical <{args.emergency_percent}% "
        f"MemAvailable; every {args.interval}s",
        file=sys.stderr,
        flush=True,
    )

    GLib.timeout_add(int(args.interval * 1000), monitor.tick)
    GLib.MainLoop().run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
