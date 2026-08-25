"""Take me to the window that just notified me, wherever it is.

A notification tells you something happened somewhere else. Getting there was, until
this, a manual hunt: read the card, work out which app it was, remember which workspace
that app lives on, switch, then find the right window among however many that app has
open. This is the one chord that does all of it (Mod+Alt+Tab; Mod+Alt+Shift+Tab walks
back toward the newest).

WHAT IT RESOLVES AGAINST, in order, and why the order is this way:

  1. An `appIdMap` override from the repo. An explicit statement beats every heuristic
     below, because its whole reason to exist is that one of them got it wrong.
  2. The SENDER'S PID CHAIN (notification-source-recorder.py). The only tier that can
     tell two windows of one app apart, and the reason this feature is precise rather
     than approximate: seven Ghostty windows, and the pid says which one is the Claude
     session waiting for input. The chain, not just the pid, so a script that notifies
     and exits lands you on the terminal it ran in.
  3. The `desktop-entry` hint against the window's app-id. What Ghostty and Chrome send;
     names the app exactly, the window not at all.
  4. The notification's app name against the app-id.
  5. A substring of either, at four characters or more.

Tiers 3-5 normalise both sides to letters and digits only, lowercased, and also compare
the last dot-separated segment of each. That is what makes "Trading View" find app-id
`TradingView` and "Ghostty" find `com.mitchellh.ghostty` with nothing configured. The
four-character floor on the substring tier is there so short names cannot collide their
way into the wrong app.

Where a tier matches several windows, the MOST RECENTLY FOCUSED one wins
(`focus_timestamp`, which niri reports per window). Same rule as focus-app.

A RECORD THAT RESOLVES TO NOTHING IS SKIPPED, not an error, and the walk moves to the
next one down. This is what keeps the repo's own notifications out of the way without a
list to maintain: a capture script's notify-send has niri for a parent and ram-alert has
systemd, and neither ancestor owns a window, so those records can never resolve and the
chord walks straight past them to the last thing that really wants you.

THE FOCUS GOES THROUGH THE PLUGIN, not straight to niri, for the reason focus-app
records at length: a window on a workspace that is not on screen sits on a lane parked
on the invisible parking output, and `focus-window --id` aimed there hands the keyboard
to a hidden output that the plugin's watchdog takes back at once. The plugin switches
workspaces first. Its reply is what decides the fallback, never the exit status --
`noctalia-shell ipc call` exits 0 with no shell running and exits 0 again on
"Function not found.".

Repeat presses walk older, and only for as long as the walk is plainly still one
gesture: past --reset-ms (2 s) with no press, the next one is a fresh jump to the newest
notification again. The walk clamps at both ends rather than wrapping, so leaning on the
chord parks you on the oldest resolvable notification instead of cycling forever.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import time

NOTIFY_APP = "Notification Jump"


def parse_args():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("verb", nargs="?", default="jump", choices=["jump", "back", "state"],
                    help="jump = older/newest, back = toward the newest, state = a passive probe")
    ap.add_argument("--sources", required=True, help="the recorder's state file")
    ap.add_argument("--state", required=True, help="where the walk's position is kept")
    ap.add_argument("--reset-ms", type=int, default=2000,
                    help="quiet time after which the next press is a fresh jump (default 2000)")
    ap.add_argument("--ignore-app", action="append", default=[],
                    help="app name or desktop entry never to jump to; repeatable")
    ap.add_argument("--map", action="append", default=[], dest="maps", metavar="NAME=APP_ID",
                    help="pin a notification's app name or desktop entry to an exact app-id; repeatable")
    ap.add_argument("--dry-run", action="store_true", help="resolve and report, focus nothing")
    return ap.parse_args()


def norm(text):
    """Letters and digits, lowercased. 'Trading View' and 'TradingView' are one string."""
    return re.sub(r"[^a-z0-9]", "", (text or "").lower())


def keys_for(text):
    """A name and its last dot-separated segment, both normalised, empties dropped.

    com.mitchellh.ghostty answers to both `commitchellhghostty` and `ghostty`, which is
    how a reverse-DNS desktop entry meets a bare app-id without a table of exceptions.
    """
    text = text or ""
    out = {norm(text)}
    if "." in text:
        out.add(norm(text.rsplit(".", 1)[1]))
    return {k for k in out if k}


def run(cmd, timeout=5):
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return proc.returncode, proc.stdout
    except (OSError, subprocess.SubprocessError):
        return 1, ""


def load_json(path, fallback):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return fallback


def windows():
    rc, out = run(["niri", "msg", "-j", "windows"])
    if rc != 0:
        return []
    try:
        wins = json.loads(out)
    except ValueError:
        return []
    return [w for w in wins if isinstance(w, dict) and w.get("id") is not None]


def focus_key(win):
    ft = win.get("focus_timestamp") or {}
    return (ft.get("secs") or 0, ft.get("nanos") or 0)


def newest(wins):
    return max(wins, key=focus_key) if wins else None


def resolve(rec, wins, overrides):
    """(window, tier) for a record, or (None, reason). Tiers are the docstring's order."""
    rec_keys = keys_for(rec.get("app", "")) | keys_for(rec.get("desktopEntry", ""))

    for key in rec_keys:
        if key in overrides:
            want = norm(overrides[key])
            hit = [w for w in wins if norm(w.get("app_id", "")) == want]
            if hit:
                return newest(hit), "map"
            # An override that names an app-id nothing is running is a miss, not a
            # licence to fall through: it was written to stop the guesses below.
            return None, "map-miss"

    pids = set(rec.get("pids") or [])
    if pids:
        hit = [w for w in wins if w.get("pid") in pids]
        if hit:
            return newest(hit), "pid"

    entry_keys = keys_for(rec.get("desktopEntry", ""))
    app_keys = keys_for(rec.get("app", ""))
    for keys, tier in ((entry_keys, "desktop-entry"), (app_keys, "app-name")):
        if not keys:
            continue
        hit = [w for w in wins if keys_for(w.get("app_id", "")) & keys]
        if hit:
            return newest(hit), tier

    for key in sorted(rec_keys, key=len, reverse=True):
        if len(key) < 4:
            continue
        hit = [w for w in wins
               if any(key in wk or wk in key for wk in keys_for(w.get("app_id", "")) if len(wk) >= 4)]
        if hit:
            return newest(hit), "substring"

    return None, "no window"


def build_targets(records, wins, ignored, overrides):
    """(targets, misses), newest first.

    Targets carry one entry per WINDOW, not per record: five notifications from one
    terminal are one place to go, and without the dedup a walk would spend five presses
    standing still. Misses are kept only for the state probe -- at press time a record
    that resolves to nothing is simply not a step.
    """
    targets = []
    misses = []
    seen = set()
    for rec in records:
        rec_keys = keys_for(rec.get("app", "")) | keys_for(rec.get("desktopEntry", ""))
        if rec_keys & ignored:
            continue
        win, tier = resolve(rec, wins, overrides)
        if win is None:
            misses.append({"app": rec.get("app") or rec.get("desktopEntry"),
                           "summary": rec.get("summary"), "why": tier})
            continue
        if win["id"] in seen:
            continue
        seen.add(win["id"])
        targets.append({"record": rec, "window": win, "tier": tier})
    return targets, misses


def step_index(args, count):
    """Where this press lands. A press inside --reset-ms continues the last walk."""
    if count == 0:
        return 0
    prev = load_json(args.state, {})
    fresh = (time.time() * 1000 - (prev.get("ts") or 0)) > args.reset_ms
    if fresh:
        return 0
    index = (prev.get("index") or 0) + (1 if args.verb == "jump" else -1)
    return max(0, min(index, count - 1))


def notify(message, summary="Notification jump"):
    # The funnel's rule (subsystems/notifications/): the notification area, never a
    # toast, and a notice that invites no action carries a short flat timeout.
    run(["notify-send", "-a", NOTIFY_APP, "-t", "2500", summary, message])


def focus(win):
    """The plugin first (it can cross a workspace), bare niri when there is no shell."""
    _, out = run(["noctalia-shell", "ipc", "call", "plugin:sc-niri-desktops",
                  "focusWindow", str(win["id"])])
    if out.strip() != "ok":
        run(["niri", "msg", "action", "focus-window", "--id", str(win["id"])])


def main():
    args = parse_args()
    ignored = set()
    for name in args.ignore_app:
        ignored |= keys_for(name)
    ignored |= keys_for(NOTIFY_APP)

    overrides = {}
    for item in args.maps:
        name, _, app_id = item.partition("=")
        if not name or not app_id:
            continue
        for key in keys_for(name):
            overrides[key] = app_id

    records = load_json(args.sources, [])
    if not isinstance(records, list):
        records = []
    wins = windows()
    targets, misses = build_targets(records, wins, ignored, overrides)

    if args.verb == "state":
        json.dump({
            "records": len(records),
            "windows": len(wins),
            "walk": load_json(args.state, {}),
            "targets": [{
                "app": t["record"].get("app") or t["record"].get("desktopEntry"),
                "summary": t["record"].get("summary"),
                "tier": t["tier"],
                "windowId": t["window"]["id"],
                "appId": t["window"].get("app_id"),
                "title": t["window"].get("title"),
            } for t in targets],
            "unresolved": misses,
        }, sys.stdout, indent=2)
        print()
        return 0

    if not targets:
        # Say which of the two silences this is: nothing has notified, or everything
        # that did belongs to a window that is gone. They call for different reactions.
        if records:
            notify("Nothing that notified you has a window open.")
        else:
            notify("Nothing has notified you this session.")
        return 1

    index = step_index(args, len(targets))
    target = targets[index]
    win = target["window"]

    if args.dry_run:
        print(json.dumps({"index": index, "tier": target["tier"], "windowId": win["id"],
                          "appId": win.get("app_id"), "title": win.get("title"),
                          "app": target["record"].get("app") or target["record"].get("desktopEntry")}))
        return 0

    focus(win)
    try:
        tmp = args.state + ".tmp"
        with open(tmp, "w") as f:
            json.dump({"ts": int(time.time() * 1000), "index": index, "windowId": win["id"]}, f)
        os.replace(tmp, args.state)
    except OSError:
        pass  # a walk that forgets its place still jumps; it just starts fresh next press
    return 0


if __name__ == "__main__":
    sys.exit(main())
