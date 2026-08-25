"""Record WHICH PROCESS sent each notification, while that process is still alive.

The notification funnel (subsystems/notifications/) knows what was said and by which
app. It does not know which WINDOW said it, and for the two senders that matter most
here that is the whole question: seven Ghostty windows, one of which is the Claude
session waiting for input, and a Chrome that owns several windows at once.

The answer is the D-Bus SENDER. Every Notify call arrives on a connection, that
connection belongs to a process, and on this desktop each Ghostty window IS its own
process, so the sender pid names the window exactly. Measured 2026-08-25: an OSC 777
notification out of a probe Ghostty resolved to pid 3976754, and `niri msg --json
windows` reported that same pid on that same window.

NOTHING IN THE NOTIFICATION ITSELF CARRIES THIS. Ghostty sends `desktop-entry`
(com.mitchellh.ghostty) and no `sender-pid` hint at all, which identifies the app and
not the window -- that is precisely the case the app-id ladder in notify-jump cannot
resolve on its own. libnotify DOES send `sender-pid`, so `notify-send` needs no bus
lookup. Both were measured on the wire the same day. Quickshell's Notification type
exposes `hints` but not the sender, so this could not have been a noctalia-shell patch:
the sender only exists on the bus, which is why this is a monitor and not a patch.

WHY THE PID CHAIN AND NOT JUST THE PID. A script that finishes and calls notify-send
is a process with no window; its PARENT is the terminal window you want to land on.
The chain is walked here rather than at press time because notify-send has exited by
then -- /proc is gone, the ancestry is unrecoverable, and the record would be a dead
number. Recording is the only moment the information exists.

The transport is `busctl --user monitor --json=short`, chosen for structure over quiet.
It matches far more than notifications (measured: ~2.6 KB/s, ~9 messages/s, mostly bus
connection churn and unrelated Properties.Get traffic), all of which is dropped by the
member filter below at a cost too small to measure. dbus-monitor takes a real match
rule and would be quiet, but prints a text format whose arrays and variants have to be
hand-parsed; a structured feed that reads one field by name cannot silently mis-parse a
notification body that happens to look like D-Bus syntax.

The record is deliberately thin: app name, desktop entry, summary, pid chain, timestamp.
No body. Notification bodies are the sensitive part and nothing here needs them --
the summary is only ever shown back in the "no window for X" notice and the state probe.
It lives in $XDG_RUNTIME_DIR, so it is tmpfs, 0700, and gone at logout, which is also
correct on the merits: pids and window ids mean nothing across a session boundary.
"""

import argparse
import json
import os
import subprocess
import sys
import time

# How deep to walk a sender's ancestry. A terminal is one or two hops above a script;
# twelve is well past anything real and stops a /proc loop dead.
MAX_CHAIN = 12


def parse_args():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", required=True, help="state file to write (JSON, newest first)")
    ap.add_argument("--keep", type=int, default=32, help="records to keep (default 32)")
    return ap.parse_args()


def pid_chain(pid):
    """The sender and every ancestor above it, up to but not including init.

    Read from /proc directly rather than through `ps` because this runs in the
    microseconds after a Notify call and a fork is the one thing that could lose the
    race with a notify-send that is already exiting.
    """
    out = []
    seen = set()
    while pid and pid > 1 and pid not in seen and len(out) < MAX_CHAIN:
        seen.add(pid)
        out.append(pid)
        try:
            with open("/proc/%d/stat" % pid, "rb") as f:
                stat = f.read().decode("utf-8", "replace")
            # comm is parenthesised and may itself contain spaces and brackets, so the
            # fields after it are found from the LAST ')' rather than by splitting.
            pid = int(stat[stat.rindex(")") + 2:].split()[1])
        except (OSError, ValueError, IndexError):
            break
    return out


def connection_pid(sender, cache):
    """The pid behind a unique bus name, asked of the bus daemon itself.

    Only reached when the sender sent no `sender-pid` hint, which in practice means a
    long-lived app (Ghostty, Chrome, Thunderbird) whose connection is still open. A
    sender that has already gone answers NameHasNoOwner immediately rather than hanging,
    so the miss costs nothing; the timeout is there for a wedged bus, not for that.
    """
    if sender in cache:
        return cache[sender]
    pid = None
    try:
        proc = subprocess.run(
            ["busctl", "--user", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus",
             "org.freedesktop.DBus", "GetConnectionUnixProcessID", "s", sender],
            capture_output=True, text=True, timeout=2,
        )
        if proc.returncode == 0:
            pid = int(proc.stdout.split()[-1])
    except (OSError, ValueError, IndexError, subprocess.SubprocessError):
        pid = None
    # Unique names are never reused, so a miss is as permanent as a hit and both cache.
    cache[sender] = pid
    return pid


def write_records(path, records):
    """Replace the state file atomically: the reader is a keybind and may fire mid-write."""
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(records, f)
    os.replace(tmp, path)


def record_of(msg, cache):
    """One Notify call -> one record, or None if it is not a notification at all."""
    if msg.get("member") != "Notify":
        return None
    if msg.get("interface") != "org.freedesktop.Notifications":
        return None
    if msg.get("type") != "method_call":
        return None
    data = msg.get("payload", {}).get("data", [])
    # susssasa{sv}i: app_name, replaces_id, app_icon, summary, body, actions, hints, timeout
    if len(data) < 8:
        return None
    hints = {k: v.get("data") for k, v in (data[6] or {}).items()}

    pid = hints.get("sender-pid")
    try:
        pid = int(pid) if pid is not None else None
    except (TypeError, ValueError):
        pid = None
    if pid is None:
        pid = connection_pid(msg.get("sender") or "", cache)

    return {
        "ts": int(time.time() * 1000),
        "app": str(data[0] or ""),
        "desktopEntry": str(hints.get("desktop-entry") or ""),
        "summary": str(data[3] or ""),
        "sender": msg.get("sender") or "",
        "pids": pid_chain(pid) if pid else [],
    }


def main():
    args = parse_args()
    cache = {}
    records = []
    write_records(args.out, records)

    # The service name narrows nothing much (see the header) but is what busctl accepts;
    # the real filter is record_of. Line buffered so a notification is recorded when it
    # is sent and not when a 4 KB pipe buffer happens to fill.
    proc = subprocess.Popen(
        ["busctl", "--user", "monitor", "--json=short", "org.freedesktop.Notifications"],
        stdout=subprocess.PIPE, text=True, bufsize=1,
    )
    for line in proc.stdout:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except ValueError:
            # busctl prints a banner and can print diagnostics; neither is a message.
            continue
        try:
            rec = record_of(msg, cache)
        except Exception as exc:  # a malformed message must never end the recorder
            print("notification-source-recorder: skipped a message: %s" % exc, file=sys.stderr)
            continue
        if rec is None:
            continue
        records.insert(0, rec)
        del records[args.keep:]
        write_records(args.out, records)

    # Falling out of the loop means busctl died. Exit non-zero so systemd restarts it:
    # a recorder that is not running is a chord that silently jumps nowhere.
    rc = proc.wait()
    print("notification-source-recorder: busctl exited %d" % rc, file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
