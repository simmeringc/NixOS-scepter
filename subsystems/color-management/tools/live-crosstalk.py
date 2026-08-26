#!/usr/bin/env python3
"""Live crosstalk readout, for hunting the monitor's own picture settings.

    live-crosstalk.py [--ccss FILE] [--settle 1.0] [--both] [--port 8754]

Splits the LG: patch on the right, numbers on the left, so there is nothing to look at
but the monitor you are adjusting. Put the sensor in the middle of the right half.

What it watches. The clamp desaturates sRGB green by adding a little red and blue, and on
this panel only about 68 % of that light arrives, because a dim channel is worth roughly
half as much beside a channel at full drive as it is alone (results doc §22). That ratio
is the number here. **It should be 1.00.** It reads about 0.49 for red and 0.40 for blue
with the panel as it was found, and if some in-panel enhancement is responsible then
turning that enhancement off is visible here within one cycle.

Each cycle measures black, red alone, green alone, red-beside-green and the triple the
clamp actually asks for, then prints the ratio and how far the rendered green sits from
sRGB spec. About ten seconds. --both adds the blue arm and roughly doubles that.

Deliberately noisier than a capture session: averaging is off by default and the settle is
short, because a factor-of-two effect does not need a capture-grade reading and waiting
twenty seconds per adjustment does. Confirm anything that looks real with a proper
`run-lg-session.py --sets crosstalk` run before writing it down.

The clamp goes OFF for the duration, because this measures the panel rather than the
pipeline, and the warm layer is released. Both are restored on the way out, including on
Ctrl-C.
"""

import argparse
import http.server
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meter import Meter, spotread_argv  # noqa: E402
from analyze import crosstalk_patches  # noqa: E402  (one patch-order source)

HERE = os.path.dirname(os.path.abspath(__file__))
MODE_FILE = os.path.expanduser("~/.config/niri/srgb-clamp-mode")
SPEC_GREEN = (0.3000, 0.6000)

# Indices into crosstalk_patches(): 0 white, 1 black, 2 R alone, 3 G alone, 4 R+G,
# 5 B alone, 6 G+B, 7 the triple the clamp asks for.
WHITE, BLACK, R_ALONE, G_ALONE, R_G, B_ALONE, G_B, TRIPLE = 0, 1, 2, 3, 4, 5, 6, 7
# The panel's OWN white with the gain sliders at their factory 50/50/50, measured
# 2026-08-23 clamp off through the correction. NOT D65: the native white is supposed to
# sit off D65, and the compositor's white fold is what moves it. So this is the reference
# for "have I disturbed the gains", which is the only white question this screen can ask.
NATIVE_WHITE = (0.3059, 0.3077)

state = {"color": [0, 0, 0], "numbers": None, "status": None, "generation": 0}
acked = {"generation": -1, "wakeLock": "?"}
lock = threading.Lock()


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=HERE, **kw)

    def log_message(self, *a):
        pass

    def _json(self, obj):
        body = json.dumps(obj).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        # Exact match, not startswith: the page itself is /live-readout.html, which a
        # prefix test also swallows, and the browser then gets JSON where the HTML
        # should be — silently, because the page it never loaded cannot complain.
        if self.path.split("?")[0] == "/live":
            with lock:
                self._json(dict(state))
            return
        super().do_GET()

    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        try:
            body = json.loads(self.rfile.read(n) or b"{}")
        except Exception:
            body = {}
        if self.path == "/ack":
            with lock:
                acked["generation"] = body.get("generation", -1)
                acked["wakeLock"] = body.get("wakeLock", "?")
        self._json({"ok": True})


def niri(*args):
    return subprocess.run(["niri", "msg", *args], capture_output=True, text=True)


def modeset():
    """A full output cycle: the only thing that re-arms the colour hardware, and what
    makes both 1-D stages re-read the mode file."""
    niri("output", "DP-3", "off")
    time.sleep(2)
    niri("output", "DP-3", "on")
    time.sleep(2)


def clamp_off():
    try:
        was = open(MODE_FILE).read().strip()
    except OSError:
        was = "clamp"
    open(MODE_FILE, "w").write("off\n")
    modeset()
    return was


def clamp_restore(was):
    open(MODE_FILE, "w").write(f"{was}\n")
    modeset()


def warmth_engine():
    if not shutil.which("device-manager"):
        return None
    r = subprocess.run(["device-manager", "warmth", "--json"],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return None
    try:
        return json.loads(r.stdout).get("engine")
    except ValueError:
        return None


def warmth_off():
    """Release the warm layer and WAIT for it, rather than assuming.

    The command returns before gamma-hold has actually let go of the ramps, and the
    first live run measured its whole opening cycle through a warm layer that was still
    up: green read 52.6 cd/m2 and then 105.5 on the next pass. Poll until it is gone."""
    engine = warmth_engine()
    if engine in (None, "off"):
        return None
    subprocess.run(["device-manager", "warmth-engine", "off"], capture_output=True)
    for _ in range(20):
        time.sleep(0.5)
        if warmth_engine() == "off":
            return engine
    print("  !! the warm layer still reports itself held; readings will be warm")
    return engine


def warmth_restore(was):
    if was:
        subprocess.run(["device-manager", "warmth-engine", was], capture_output=True)


# Kept in step with run-lg-session.py's list of the same name: any Chromium build
# will do, and Chrome stopped being one of them when it was uninstalled 2026-08-25.
BROWSERS = ("brave", "google-chrome-stable", "chromium")
BROWSER_APP_IDS = ("brave", "chrom")


def launch_browser(url):
    exe = next((p for p in map(shutil.which, BROWSERS) if p), None)
    if not exe:
        sys.exit(f"none of {', '.join(BROWSERS)} found")
    profile = tempfile.mkdtemp(prefix="live-browser-")
    niri("action", "focus-monitor", "DP-3")
    time.sleep(0.5)
    proc = subprocess.Popen([
        exe, f"--user-data-dir={profile}", f"--app={url}", "--new-window",
        "--force-color-profile=srgb", "--no-first-run",
        "--no-default-browser-check", "--disable-extensions",
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(40):
        time.sleep(0.5)
        r = niri("-j", "focused-window")
        try:
            w = json.loads(r.stdout) if r.stdout.strip() else None
        except ValueError:
            w = None
        app_id = (w or {}).get("app_id") or ""
        if any(n in app_id.lower() for n in BROWSER_APP_IDS):
            break
    else:
        proc.terminate()
        shutil.rmtree(profile, ignore_errors=True)
        sys.exit("the window never took focus; refusing to fullscreen something else")
    niri("action", "fullscreen-window")
    time.sleep(1.5)
    return proc, profile


def keep_awake():
    """Three defences against the session idling out mid-measurement, because a dark
    panel still returns readings and they look plausible (the first live run lost six
    cycles to it, and a lock screen reads 0.5 cd/m2 rather than 0).

    The page asks for a screen wake lock, which should be enough on its own; this adds a
    logind inhibitor and a periodic one-pixel pointer nudge, because on the run that
    prompted this the wake lock alone did not hold. The nudge is what an idle timer
    actually watches for."""
    procs = []
    if shutil.which("systemd-inhibit"):
        procs.append(subprocess.Popen(
            ["systemd-inhibit", "--what=idle:sleep", "--who=live-crosstalk",
             "--why=colour measurement in progress", "sleep", "infinity"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))

    stop = threading.Event()

    def nudge():
        if not shutil.which("ydotool"):
            return
        while not stop.wait(30):
            for dx in (1, -1):
                subprocess.run(["ydotool", "mousemove", "--", str(dx), "0"],
                               capture_output=True)
                time.sleep(0.05)

    t = threading.Thread(target=nudge, daemon=True)
    t.start()
    return procs, stop


def lan_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("192.0.2.1", 1))
        return s.getsockname()[0]
    finally:
        s.close()


def xy(v):
    s = sum(v)
    return (v[0] / s, v[1] / s) if s else (0.0, 0.0)


def show(index, patches, interrupted):
    """Put a patch up and wait for the page to say it is actually on the glass."""
    r, g, b, _ = patches[index]
    with lock:
        state["color"] = [r, g, b]
        state["generation"] += 1
        want = state["generation"]
    deadline = time.time() + 15
    while time.time() < deadline:
        with lock:
            if acked["generation"] == want:
                return True
        if interrupted():
            return False
        time.sleep(0.05)
    return False


def publish(numbers=None, status=None):
    with lock:
        if numbers is not None:
            state["numbers"] = numbers
        if status is not None:
            state["status"] = status


def ratio_row(label, value):
    if value is None:
        return f'<div class="row dim">{label} &mdash; measuring&hellip;</div>'
    cls = "good" if value > 0.90 else ("warn" if value > 0.70 else "bad")
    return (f'<div class="big {cls}">{value:.2f}</div>'
            f'<div class="cap">{label} &nbsp;&mdash;&nbsp; want 1.00</div>')


def main():
    sys.stdout.reconfigure(line_buffering=True)
    ap = argparse.ArgumentParser()
    ap.add_argument("--ccss", default=None)
    ap.add_argument("--settle", type=float, default=1.0)
    ap.add_argument("--both", action="store_true", help="also measure the blue arm")
    ap.add_argument("--port", type=int, default=8754)
    ap.add_argument("-y", dest="dtype", default="l")
    ap.add_argument("--avg", default="", help="spotread -Y averaging; off by default here")
    args = ap.parse_args()

    patches = crosstalk_patches()
    # White is in every cycle on purpose. The panel's own gain sliders can
    # walk green onto spec by dimming the green channel, which drags white
    # with it — so the cost of a change has to be as visible as its benefit.
    order = [BLACK, WHITE, R_ALONE, G_ALONE, R_G, TRIPLE]
    if args.both:
        order = [BLACK, WHITE, R_ALONE, G_ALONE, R_G, B_ALONE, G_B, TRIPLE]

    interrupted = False

    def on_sigint(sig, frm):
        nonlocal interrupted
        interrupted = True

    signal.signal(signal.SIGINT, on_sigint)

    srv = http.server.ThreadingHTTPServer(("0.0.0.0", args.port), Handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()

    print("\n  Live crosstalk readout.")
    print("  Putting the clamp in 'off' so this measures the PANEL, not the pipeline.")
    was_clamp = clamp_off()
    was_warm = warmth_off()
    print(f"  clamp was '{was_clamp}', warm layer was {was_warm or 'already off'}\n")

    awake, awake_stop = keep_awake()

    tmp = tempfile.mkdtemp(prefix="live-meter-")
    log = os.path.join(tmp, "live.txt")
    meter = None
    browser = None
    try:
        url = f"http://127.0.0.1:{args.port}/live-readout.html"
        browser = launch_browser(url)
        publish(numbers='<div class="row dim">starting the instrument&hellip;</div>',
                status="warming up")

        meter = Meter(spotread_argv(log, args.dtype, args.avg, args.ccss),
                      log + ".spotread-log")
        meter.wait_ready()
        print("  Instrument ready. Sensor goes in the middle of the RIGHT half.\n")
        print(f"  {'cycle':>5s} {'red':>6s} {'blue':>6s}   {'rendered green':>16s}"
              f" {'vs spec':>8s}   {'white':>16s} {'off fac':>7s}  {'green Y':>7s}")

        cycle = 0
        r_ratio = b_ratio = last_y = best_d = None
        while not interrupted:
            cycle += 1
            xyzs = {}
            for i in order:
                if not show(i, patches, lambda: interrupted):
                    break
                time.sleep(args.settle)
                xyzs[i] = meter.read()
                if interrupted:
                    break
            if len(xyzs) < len(order):
                break

            k = xyzs[BLACK]
            sub = lambda v: [v[j] - k[j] for j in range(3)]  # noqa: E731
            alone_r = sub(xyzs[R_ALONE])
            beside_r = [xyzs[R_G][j] - xyzs[G_ALONE][j] for j in range(3)]
            r_ratio = beside_r[1] / alone_r[1] if alone_r[1] else None
            if args.both:
                alone_b = sub(xyzs[B_ALONE])
                beside_b = [xyzs[G_B][j] - xyzs[G_ALONE][j] for j in range(3)]
                b_ratio = beside_b[1] / alone_b[1] if alone_b[1] else None

            green = xy(sub(xyzs[TRIPLE]))
            d = ((green[0] - SPEC_GREEN[0]) ** 2
                 + (green[1] - SPEC_GREEN[1]) ** 2) ** 0.5
            white = xy(sub(xyzs[WHITE]))
            dw = ((white[0] - NATIVE_WHITE[0]) ** 2
                  + (white[1] - NATIVE_WHITE[1]) ** 2) ** 0.5
            green_y = xyzs[G_ALONE][1]
            best_d = d if best_d is None else min(best_d, d)

            # A blanked screen still returns readings and they look plausible: a live run
            # lost six cycles to the idle timeout before anyone noticed, and a lock screen
            # reads 0.5 cd/m2 rather than 0. Compare against the PREVIOUS cycle, not a
            # fixed baseline, because turning the monitor's brightness down mid-session is
            # a legitimate thing to do and must not read as a failure. A blank is a
            # collapse, not a change.
            blanked = last_y is not None and green_y < last_y * 0.25
            moved = (not blanked and last_y is not None
                     and abs(green_y - last_y) > last_y * 0.10)

            rows = [
                f'<div class="big {"good" if d < 0.010 else "bad"}">{d:.4f}</div>',
                '<div class="cap">green error &nbsp;&mdash;&nbsp; lower is better</div>',
                '<div class="row dim">&nbsp;</div>',
                f'<div class="row">green &nbsp;{green[0]:.4f}, {green[1]:.4f}'
                f' &nbsp;<span class="dim">best {best_d:.4f}</span></div>',
                f'<div class="row">white &nbsp;{white[0]:.4f}, {white[1]:.4f}'
                f' &nbsp;<span class="{"good" if dw < 0.003 else "bad"}">'
                f'{dw:.4f}</span> <span class="dim">off factory</span></div>',
                f'<div class="row dim">red beside green &nbsp;{r_ratio:.2f}'
                f' &nbsp;(want 1.00)</div>',
            ]

            if k[1] > 0.6:
                rows.append('<div class="row warn">black reads high &mdash; is the '
                            'monitor menu sitting over the sensor?</div>')
            if blanked:
                rows.append('<div class="row bad">the screen went dark &mdash; these '
                            'numbers mean nothing. Wake it and carry on.</div>')
            elif moved:
                rows.append('<div class="row warn">panel brightness moved &mdash; fine '
                            'if that was you. The ratio does not depend on it.</div>')
            publish(numbers="".join(rows),
                    status=f'cycle {cycle} &middot; green {green_y:.1f} cd/m2 '
                           f'&middot; black {k[1]:.4f} &middot; ctrl-c in the terminal '
                           f'to stop and put the clamp back')

            bs = f"{b_ratio:6.2f}" if b_ratio is not None else "     -"
            flag = ("   <-- SCREEN BLANKED, ignore" if blanked
                    else ("   <-- brightness moved" if moved else ""))
            last_y = green_y
            print(f"  {cycle:>5d} {r_ratio:6.2f} {bs}   {green[0]:7.4f},{green[1]:7.4f}"
                  f" {d:8.4f}   {white[0]:7.4f},{white[1]:7.4f} {dw:7.4f}  "
                  f"{green_y:7.2f}{flag}")
    except KeyboardInterrupt:
        pass
    finally:
        print("\n  Stopping: closing the instrument, then putting the clamp back.")
        if meter:
            meter.close()
        if browser:
            proc, profile = browser
            proc.terminate()
            try:
                proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                proc.kill()
            shutil.rmtree(profile, ignore_errors=True)
        srv.shutdown()
        awake_stop.set()
        for pr in awake:
            pr.terminate()
        warmth_restore(was_warm)
        clamp_restore(was_clamp)
        shutil.rmtree(tmp, ignore_errors=True)
        print(f"  clamp back to '{was_clamp}', warm layer "
              f"{'back to ' + was_warm if was_warm else 'left off'}.\n")


if __name__ == "__main__":
    main()
