"""Name the process behind each connection, for the network stream.

conntrack records flows (addresses and ports) but not which program opened
them, so the stream it writes cannot answer "what did this". This samples the
kernel's socket table, which does carry the owning process, and writes one
record per (socket, process) pair. Correlating the two streams by port and
timestamp is what turns "something contacted an unfamiliar host" into "THIS
program did".

Why sampling rather than an event stream: attribution needs the process to
still be alive to be readable, and there is no unprivileged event source that
carries both the flow and the PID. eBPF would give exact per-connect events and
is the eventual answer; this is deliberately the boring version that works
today, on this kernel, with no new dependency. Its known limit is stated rather
than hidden: a connection that opens and closes entirely between two samples is
missed. Short-lived connections are exactly what a beacon uses, so this is a
floor on attribution coverage, not a ceiling.

Two collectors, because confined applications are structurally invisible from
the host:

  host    - `ss` in the host network namespace. Covers every unconfined
            process, which is most of the system today.
  boxes   - the same, re-run inside each confined app's network namespace.
            A box gets its own namespace (that isolation is what closed the
            X11 leak), so its sockets do not appear in the host's table at
            all. Entering the namespace is the only way to see them, and the
            app id is known from the namespace's owning process, which is why
            these records carry a name the host collector cannot supply.

Output is one JSON object per line, appended, with the same shape from both
collectors so the archiver and any reader treat them uniformly.
"""

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

OUT = Path(os.environ.get("NETWORK_ATTRIB_LOG", "/var/log/network/attribution.log"))
SS = os.environ.get("NETWORK_ATTRIB_SS", "ss")
INTERVAL = float(os.environ.get("NETWORK_ATTRIB_INTERVAL", "2"))

# ss -tunp output, one socket per line. The process field is optional: kernel
# sockets and sockets whose owner exited have none, and those are still worth
# recording as flows with an explicitly unknown owner rather than dropped.
PROC_RE = re.compile(r'users:\(\("([^"]+)",pid=(\d+)')


def sample(namespace=None, app=None):
    """One pass over the socket table. Returns a list of records."""
    command = [SS, "-tunp", "--no-header"]
    if namespace:
        # `ip netns exec` needs the namespace to be named under /var/run/netns;
        # confined apps' namespaces are anonymous, so the caller enters them by
        # pid instead (nsenter) and passes namespace=None. Kept for named ones.
        command = ["ip", "netns", "exec", namespace] + command
    try:
        out = subprocess.run(
            command, capture_output=True, text=True, timeout=10, check=False
        ).stdout
    except (OSError, subprocess.SubprocessError) as exc:
        print(f"sample failed: {exc}", file=sys.stderr)
        return []

    now = time.time()
    records = []
    for line in out.splitlines():
        fields = line.split()
        if len(fields) < 6:
            continue
        match = PROC_RE.search(line)
        records.append(
            {
                "ts": round(now, 3),
                "proto": fields[0],
                "state": fields[1],
                "local": fields[4],
                "peer": fields[5],
                # The whole point of the record. None means the socket had no
                # readable owner at sample time, which is information, not a
                # gap to paper over.
                "process": match.group(1) if match else None,
                "pid": int(match.group(2)) if match else None,
                # Set only by the box collector, so a reader can tell a
                # confined app's traffic from the host's at a glance.
                "app": app,
            }
        )
    return records


def confined_namespaces():
    """Map each running confined app to a pid inside its network namespace.

    The door names every box's socket service confined-wayland-<app>, and the
    app's own processes are what hold the namespace. Finding them by the
    security-context socket rather than by process name keeps this working for
    any app the door wraps, without a list to maintain here.
    """
    found = {}
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR", "/run/user/1000"))
    for socket in runtime.glob("wayland-confined-*"):
        app = socket.name.replace("wayland-confined-", "")
        # The pasta process for a box carries the sandbox pid as its last
        # argument; that pid is inside the box's network namespace.
        try:
            out = subprocess.run(
                ["pgrep", "-af", "pasta"], capture_output=True, text=True, check=False
            ).stdout
        except (OSError, subprocess.SubprocessError):
            continue
        for line in out.splitlines():
            parts = line.split()
            if parts and parts[-1].isdigit():
                found[app] = int(parts[-1])
                break
    return found


def sample_box(app, pid):
    """Sample inside one confined app's network namespace, by pid."""
    command = ["nsenter", "-t", str(pid), "-n", SS, "-tunp", "--no-header"]
    try:
        out = subprocess.run(
            command, capture_output=True, text=True, timeout=10, check=False
        ).stdout
    except (OSError, subprocess.SubprocessError) as exc:
        print(f"box sample failed for {app}: {exc}", file=sys.stderr)
        return []

    now = time.time()
    records = []
    for line in out.splitlines():
        fields = line.split()
        if len(fields) < 6:
            continue
        match = PROC_RE.search(line)
        records.append(
            {
                "ts": round(now, 3),
                "proto": fields[0],
                "state": fields[1],
                "local": fields[4],
                "peer": fields[5],
                "process": match.group(1) if match else None,
                "pid": int(match.group(2)) if match else None,
                "app": app,
            }
        )
    return records


def main():
    OUT.parent.mkdir(parents=True, exist_ok=True)
    # Dedupe within a run: the same long-lived socket appears in every sample,
    # and writing it each time would turn a 2-second interval into a firehose
    # that says nothing new. A socket is recorded when it first appears.
    seen = set()

    while True:
        batch = sample()
        for app, pid in confined_namespaces().items():
            batch.extend(sample_box(app, pid))

        fresh = []
        for record in batch:
            key = (record["proto"], record["local"], record["peer"], record["app"])
            if key in seen:
                continue
            seen.add(key)
            fresh.append(record)

        if fresh:
            with OUT.open("a") as handle:
                for record in fresh:
                    handle.write(json.dumps(record) + "\n")

        # Bound the dedupe set so a long-running collector cannot grow without
        # limit; sockets churn, and an old key returning is worth re-recording.
        if len(seen) > 20000:
            seen.clear()

        time.sleep(INTERVAL)


if __name__ == "__main__":
    sys.exit(main())
