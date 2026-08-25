"""Take me to the window that just notified me, wherever it is.

A notification tells you something happened somewhere else. Getting there was, until
this, a manual hunt: read the card, work out which app it was, remember which workspace
that app lives on, switch, then find the right window among however many that app has
open. This is the one chord that does all of it, and the SAME chord brings you home:
Mod+Alt+Tab jumps, Mod+Alt+Tab again returns you to the window you were on when you
jumped. Mod+Alt+Shift+Tab is that return half on its own, for when you want it without
wondering which way the toggle is pointing.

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

A RECORD THAT RESOLVES TO NOTHING IS SKIPPED, not an error: the chord looks past it to
the next one down and lands on the newest notification that HAS a window. This is what
keeps the repo's own notifications out of the way without a list to maintain -- a capture
script's notify-send has niri for a parent and ram-alert has systemd, neither ancestor
owns a window, so those records can never resolve.

THE FOCUS GOES THROUGH THE PLUGIN, not straight to niri, for the reason focus-app
records at length: a window on a workspace that is not on screen sits on a lane parked
on the invisible parking output, and `focus-window --id` aimed there hands the keyboard
to a hidden output that the plugin's watchdog takes back at once. The plugin switches
workspaces first. Its reply is what decides the fallback, never the exit status --
`noctalia-shell ipc call` exits 0 with no shell running and exits 0 again on
"Function not found.".

THE RETURN IS A TOGGLE ON ONE JUMP, not a walk back through history. Scope is one
notification at a time: one hop out, one hop home. The press returns you rather than
jumping when all three of these hold -- you are still standing on the window it took you
to, the origin window still exists, and NO NEWER NOTIFICATION has arrived since. That
last condition is the one that matters: something new interrupting while you are away is
exactly when you want the chord to take you there instead of home, so a fresh notification
always outranks the return. Returning clears the pair, so the press after it jumps again.

There is deliberately no time limit on the return. "Take me back" does not go stale --
if nothing new has notified you, going home is still the only other thing the chord could
mean, whether that is two seconds later or twenty minutes.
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
                    help="jump = go to the notification, or home again; back = home only; "
                         "state = a passive probe")
    ap.add_argument("--sources", required=True, help="the recorder's state file")
    ap.add_argument("--state", required=True, help="where the outstanding jump is kept")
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


def focused_id(wins):
    for win in wins:
        if win.get("is_focused"):
            return win["id"]
    return None


def window_by_id(wins, wid):
    for win in wins:
        if win["id"] == wid:
            return win
    return None


def outstanding(state, wins, target):
    """The window to return to, or None if this press should jump instead.

    Three conditions, and the third is the interesting one. You must still be standing on
    the window the jump took you to (otherwise you have already moved on by hand), the
    origin must still exist (a closed window is not somewhere to go), and the notification
    that drove the jump must still be the newest one -- because a notification arriving
    while you are away is precisely when the chord should take you TO it rather than home.
    """
    if not state:
        return None
    if state.get("target") != focused_id(wins):
        return None
    if target is not None and target["record"].get("ts") != state.get("recordTs"):
        return None
    return window_by_id(wins, state.get("origin"))


def save_state(path, data):
    try:
        tmp = path + ".tmp"
        with open(tmp, "w") as f:
            json.dump(data, f)
        os.replace(tmp, path)
    except OSError:
        pass  # a forgotten jump still jumped; it just cannot bring you home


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

    state = load_json(args.state, {})
    target = targets[0] if targets else None
    home = outstanding(state, wins, target)

    if args.verb == "state":
        json.dump({
            "records": len(records),
            "windows": len(wins),
            "focused": focused_id(wins),
            "jump": state,
            "wouldReturnTo": home["id"] if home else None,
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

    # `back` is the return half on its own: it never jumps, and it does not care whether a
    # newer notification has arrived, because the caller asked for home by name. It does
    # still require you to be standing where the jump left you -- returning from somewhere
    # you walked to by hand would be a jump to an unrelated window, not a return.
    if args.verb == "back":
        home = outstanding(state, wins, None)
        if home is None:
            notify("No jump to come back from.")
            return 1
        if args.dry_run:
            print(json.dumps({"action": "return", "windowId": home["id"],
                              "appId": home.get("app_id"), "title": home.get("title")}))
            return 0
        focus(home)
        save_state(args.state, {})
        return 0

    if home is not None:
        if args.dry_run:
            print(json.dumps({"action": "return", "windowId": home["id"],
                              "appId": home.get("app_id"), "title": home.get("title")}))
            return 0
        focus(home)
        save_state(args.state, {})
        return 0

    if target is None:
        # Say which of the two silences this is: nothing has notified, or everything
        # that did belongs to a window that is gone. They call for different reactions.
        if records:
            notify("Nothing that notified you has a window open.")
        else:
            notify("Nothing has notified you this session.")
        return 1

    win = target["window"]
    origin = focused_id(wins)

    if args.dry_run:
        print(json.dumps({"action": "jump", "tier": target["tier"], "windowId": win["id"],
                          "appId": win.get("app_id"), "title": win.get("title"),
                          "origin": origin,
                          "app": target["record"].get("app") or target["record"].get("desktopEntry")}))
        return 0

    focus(win)
    if origin is None or origin == win["id"]:
        # Nothing focused, or the notification was from the window you were already on.
        # Either way there is no round trip to remember, and storing one would leave the
        # next press pointing at where it already is.
        save_state(args.state, {})
    else:
        save_state(args.state, {"ts": int(time.time() * 1000), "origin": origin,
                                "target": win["id"], "recordTs": target["record"].get("ts")})
    return 0


if __name__ == "__main__":
    sys.exit(main())
