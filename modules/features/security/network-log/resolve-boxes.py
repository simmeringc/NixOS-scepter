"""Tag connect-trace events with the confined app that made them.

The kernel probe records a pid, which is the right thing for it to record: a
bpftrace program cannot read another process's environment, and the pid is
stable and unambiguous. But a pid alone does not say "this was Obsidian, inside
its box", and that mapping is the last thing the socket-table sampler does that
the probe does not. This closes that gap so the probe is a strict superset and
the sampler can be retired.

How a pid maps to a box: the application door sets WAYLAND_DISPLAY to
wayland-confined-<app> inside every sandbox, so any process carrying that
variable is both inside a box and self-identifying. Reading /proc/<pid>/environ
is what resolves it, and it must happen while the process is alive, which is why
this follows the live stream rather than post-processing the file: a short-lived
connection's process is often gone within seconds, and that is precisely the
case the probe exists to catch.

Reads connect.log lines on stdin, writes them back with app=<name> appended when
the pid belongs to a box, and app=- when it does not. Unresolvable pids are
recorded as app=? rather than dropped: a process that exited before it could be
read is a fact about the record, not a reason to lose it.
"""

import os
import re
import sys
from pathlib import Path

PID_RE = re.compile(r"\bpid=(\d+)\b")

# Resolutions are cached: a busy process opens many connections and re-reading
# its environment per event would be the expensive part of this loop. Bounded
# so a long-running collector cannot grow without limit.
CACHE_LIMIT = int(os.environ.get("RESOLVE_CACHE_LIMIT", "4096"))


def box_of(pid, cache):
    """The confined app owning this pid, '-' for host processes, '?' when the
    process is already gone."""
    if pid in cache:
        return cache[pid]

    try:
        environ = Path(f"/proc/{pid}/environ").read_bytes()
    except FileNotFoundError:
        # Exited between the connect and this read. Expected for exactly the
        # short-lived connections this stream is here to capture, so it is
        # recorded honestly rather than treated as an error.
        return "?"
    except OSError:
        return "?"

    # An empty read is a process whose memory is already gone (a zombie, or one
    # mid-exit). It opens fine and yields nothing, which would otherwise fall
    # through the loop below and be recorded as a confident "-" (host process)
    # and cached. That is the failure shape this whole subsystem keeps meeting:
    # a blank that reads as an answer. It is "?" instead, and not cached.
    if not environ:
        return "?"

    result = "-"
    for item in environ.split(b"\0"):
        if item.startswith(b"WAYLAND_DISPLAY=wayland-confined-"):
            result = item.decode(errors="replace").split("wayland-confined-", 1)[1]
            break

    if len(cache) >= CACHE_LIMIT:
        cache.clear()
    cache[pid] = result
    return result


def main():
    cache = {}
    for line in sys.stdin:
        line = line.rstrip("\n")
        if " EV " not in line and not line.startswith("EV "):
            # bpftrace's own output, including the ready line that proves the
            # probes attached. Passed through so the health signal survives.
            # Events carry a "[epoch] EV ..." prefix; anything else is chatter.
            print(line, flush=True)
            continue
        match = PID_RE.search(line)
        app = box_of(int(match.group(1)), cache) if match else "?"
        print(f"{line} app={app}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
