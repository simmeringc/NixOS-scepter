#!/usr/bin/env python3
"""Full LG capture session: set the stage, run the flight, put it all back.

    run-lg-session.py [--out-dir DIR] [--sets srgb,p3,shadow] [--settle 2]

The LG runs on this machine, so unlike the Mac there is nothing to hold and no
keypresses to reach: the browser and the meter are both local, the page is served
on 127.0.0.1 (so the firewall is not involved), and measure-server.py drives both.
The screen is fullscreen and unreadable for the whole run, which is the point.

What it does, in order:

  1. Preflight. Meter present, niri running, DP-3 connected, and the clamp in the
     state --expect-clamp declares. Both states are real sessions: off
     characterises the native panel, on verifies what shipped.
  2. Night light OFF. It is Noctalia's, forced 3100K and effectively 24/7, and it
     writes GAMMA_LUT continuously. Measuring through it would characterize
     wlsunset rather than the panel. Restored on the way out, including on Ctrl-C.
  3. Warm layer RELEASED, for the same reason and by the same contract. Since
     2026-08-21 the ramps are usually held by `gamma-hold`, not by wlsunset, so
     step 2 alone leaves a warm cast on every reading and reports success while
     doing it (results doc 21.6). Pass --keep-warm to measure the lived state
     deliberately.
  4. Browser fullscreen on DP-3, showing the patch page.
  5. The capture, one set at a time.
  6. Restore, then a reminder of what to write in NOTES.md.

The one thing it does not check is warm-up. Run warmup-watch.py first: it holds
white and reads until the drift settles, which is the same 30 minutes every set
of notes has asked for, except measured rather than assumed.
"""

import argparse
import datetime
import json
import os
import shutil
import signal
import subprocess
import tempfile
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SETTINGS = os.path.expanduser("~/.config/noctalia/settings.json")
VENDOR = "0765"

# Which browser draws the patches, first found wins. Any Chromium build will do —
# what the measurement needs is app mode, an isolated profile and a passthrough
# colour path, and they share all three. Named rather than assumed because Chrome
# was uninstalled on 2026-08-25 (`feat(browsers): drop InfiniteTabsFreezing and
# uninstall chrome`) and this list was the only thing still pointing at it, which
# stopped every patch session dead. live-crosstalk.py carries the same list.
BROWSERS = ("brave", "google-chrome-stable", "chromium")
# app_id prefixes those browsers give an --app window, for confirming the window
# that took focus is the one about to be measured.
BROWSER_APP_IDS = ("brave", "chrom")


def say(msg, kind="  "):
    print(f"{kind} {msg}", flush=True)


def fail(msg):
    print(f"\n  STOP: {msg}\n", flush=True)
    sys.exit(1)


def meter_present():
    root = "/sys/bus/usb/devices"
    for d in os.listdir(root):
        try:
            with open(os.path.join(root, d, "idVendor")) as fh:
                if fh.read().strip() == VENDOR:
                    with open(os.path.join(root, d, "idProduct")) as ph:
                        return f"{VENDOR}:{ph.read().strip()}"
        except OSError:
            continue
    return None


def niri(*args):
    return subprocess.run(["niri", "msg", *args], capture_output=True, text=True)


def keep_awake():
    """Hold the session awake for the whole capture.

    A capture is long and completely silent as far as an idle timer is concerned,
    and an idled-out panel keeps returning readings that look plausible — a lock
    screen reads around 0.5 cd/m2, not 0. live-crosstalk.py lost six cycles that
    way, and this session locked itself once while its tooling was being fixed,
    so the same three defences apply here.

    The logind inhibitor covers idle and sleep; the one-pixel pointer nudge is
    what an idle timer actually watches for, and on the run that prompted this
    the inhibitor alone did not hold.
    """
    procs = []
    if shutil.which("systemd-inhibit"):
        procs.append(subprocess.Popen(
            ["systemd-inhibit", "--what=idle:sleep", "--who=run-lg-session",
             "--why=colour measurement in progress", "sleep", "infinity"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
    else:
        say("!! no systemd-inhibit; the session may idle out mid-capture")

    stop = threading.Event()

    def nudge():
        if not shutil.which("ydotool"):
            say("!! no ydotool; the pointer nudge is not running")
            return
        while not stop.wait(30):
            for dx in (1, -1):
                subprocess.run(["ydotool", "mousemove", "--", str(dx), "0"],
                               capture_output=True)
                time.sleep(0.05)

    threading.Thread(target=nudge, daemon=True).start()
    return procs, stop


def release_awake(handle):
    if not handle:
        return
    procs, stop = handle
    stop.set()
    for p in procs:
        p.terminate()


def locked():
    """True/False if the graphical session is locked, None if it cannot be told.

    A locked niri answers `msg action` with rc 0 and does nothing, so a capture
    started against one opens a patch window that can never be raised and then
    measures the lock screen — a directory full of readings that look like a
    very dark panel rather than an error.

    Sessions are enumerated rather than asked for as 'self': this runs from a
    shell whose own session logind does not recognise ("Caller does not belong
    to any known session"), and the self form fails there. A check that can only
    ever answer False is the failure it is meant to catch, so an indeterminate
    answer is None and says so rather than passing.
    """
    r = subprocess.run(["loginctl", "list-sessions", "--no-legend"],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return None
    seen = False
    for line in r.stdout.splitlines():
        sid = line.split()[0] if line.split() else None
        if not sid:
            continue
        s = subprocess.run(["loginctl", "show-session", sid,
                            "-p", "LockedHint", "-p", "Type", "-p", "Active"],
                           capture_output=True, text=True)
        if s.returncode != 0:
            continue
        f = dict(kv.split("=", 1) for kv in s.stdout.splitlines() if "=" in kv)
        if f.get("Type") not in ("wayland", "x11") or f.get("Active") != "yes":
            continue
        seen = True
        if f.get("LockedHint") == "yes":
            return True
    return False if seen else None


def windows():
    """Every window niri knows about, or [] if it will not say."""
    r = niri("-j", "windows")
    if r.returncode != 0:
        return []
    try:
        return json.loads(r.stdout or "[]")
    except ValueError:
        return []


RESPONSE_FILE = os.path.expanduser("~/.config/niri/srgb-clamp-response")
MODE_FILE = os.path.expanduser("~/.config/niri/srgb-clamp-mode")


def mode_now():
    """Whether the clamp is correcting right now: 'on' or 'off'.

    The mode file is the only thing that answers this. Asking the binary instead —
    which this preflight used to do — stopped working the day the patch became
    permanent: every build carries it now, so the binary reads 'clamp present' in
    both states and the check degenerated into a prompt the operator clicked
    through. Both clamp-off runs on 2026-08-23 were taken that way.
    """
    try:
        with open(MODE_FILE) as fh:
            value = fh.read().strip()
    except OSError:
        value = ""
    return "off" if value == "off" else "on"


def response_now():
    """Which transfer curve the clamp's two 1-D stages are carrying right now.

    Read rather than passed in, so the filename can never disagree with what the
    compositor actually applied. Missing file = the measured curve, which is the
    same default niri itself uses.
    """
    try:
        with open(RESPONSE_FILE) as fh:
            value = fh.read().strip()
    except OSError:
        value = ""
    return value if value in ("srgb", "measured") else "measured"


def clamp_patched():
    """True if the running niri carries the sRGB-clamp patch, None if unknown.

    The patch adds these string literals; the stock nixpkgs build has none of
    them. Reading the binary beats reading the journal, which on this host is
    polluted by LAUREL's audit records of our own commands."""
    r = subprocess.run(["pgrep", "-x", "niri"], capture_output=True, text=True)
    pids = r.stdout.split()
    if not pids:
        return None
    try:
        exe = os.path.realpath(f"/proc/{pids[0]}/exe")
        with open(exe, "rb") as fh:
            data = fh.read()
    except OSError:
        return None
    return any(n in data for n in (b"applied sRGB-clamp", b"srgb-clamp-mode"))


def preflight(expect_clamp):
    say("Preflight", "==")

    mid = meter_present()
    if not mid:
        fail("no colorimeter on the USB bus. Plug it in, or replug it.")
    say(f"meter {mid}")

    if not shutil.which("spotread"):
        fail("spotread not on PATH (my.hardware.argyllcms.enable)")

    lock = locked()
    if lock:
        fail("the session is LOCKED. niri accepts actions and discards them "
             "while locked, so the patch window could never be raised and the "
             "capture would measure the lock screen. Unlock and rerun.")
    elif lock is None:
        say("!! could not tell whether the session is locked; if the panel is "
            "showing a lock screen, stop now")
    else:
        say("session unlocked")

    r = niri("-j", "outputs")
    if r.returncode != 0:
        fail("niri is not answering. Is the session up?")
    outs = json.loads(r.stdout)
    if "DP-3" not in outs:
        fail(f"DP-3 not connected. Outputs: {', '.join(outs)}")
    lg = outs["DP-3"]
    say(f"DP-3 {lg['make']} {lg['model']} serial {lg['serial']}")

    # Which state the panel is being measured in is declared on the command line
    # and then CHECKED, rather than warned about and confirmed by hand. Both are
    # legitimate sessions now: clamp off characterises the native panel, clamp on
    # verifies what shipped. A run whose files say one and whose compositor was
    # doing the other is unrecoverable after the fact, so a mismatch is fatal.
    #
    # Note this reads the mode FILE. The binary check below can no longer answer
    # it: the patch is in every build now, so it is only good for "is the clamp
    # available at all".
    patched = clamp_patched()
    if patched is None:
        say("!! could not identify the running niri; check the clamp by hand")
    elif not patched:
        say("!! the running niri has no sRGB-clamp patch — the mode file does "
            "nothing and this is the stock pipeline")
        if expect_clamp == "on":
            fail("asked for a clamp-ON session on a build with no clamp.")

    actual = mode_now()
    if actual != expect_clamp:
        want = "clamp" if expect_clamp == "on" else "off"
        fail(f"asked for a clamp-{expect_clamp.upper()} session, but "
             f"{MODE_FILE} says the clamp is {actual}.\n"
             f"         Fix it with: echo {want} > {MODE_FILE} && "
             f"niri msg output DP-3 off && niri msg output DP-3 on\n"
             f"         (the modeset is what makes the compositor re-read it)")
    say(f"clamp {actual}"
        + (f", response {response_now()}" if actual == "on" else ""))

    say("panel warm-up is NOT checked here — warmup-watch.py does that.")
    return lg


def nightlight_read():
    try:
        with open(SETTINGS) as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return None


def nightlight_set(enabled):
    """Noctalia watches settings.json; flipping .nightLight.enabled is the
    supported lever. pkill is not, because Noctalia respawns wlsunset."""
    cfg = nightlight_read()
    if cfg is None:
        return False
    cfg.setdefault("nightLight", {})["enabled"] = enabled
    tmp = SETTINGS + ".tmp-session"
    with open(tmp, "w") as fh:
        json.dump(cfg, fh, indent=2)
    os.replace(tmp, SETTINGS)  # atomic, same directory
    return True


def wlsunset_running():
    return subprocess.run(["pgrep", "-x", "wlsunset"],
                          capture_output=True).returncode == 0


def nightlight_off():
    say("Night light", "==")
    cfg = nightlight_read()
    if cfg is None:
        say("!! could not read Noctalia settings; check the screen is not warm")
        return None
    was = cfg.get("nightLight", {}).get("enabled", False)
    if not was and not wlsunset_running():
        say("already off")
        return was
    nightlight_set(False)
    for _ in range(30):
        if not wlsunset_running():
            say("off, wlsunset gone")
            return was
        time.sleep(0.5)
    say("!! wlsunset still running after 15s. Turn night light off in Noctalia")
    say("!! by hand, or the readings characterize wlsunset, not the panel.")
    if input("   Continue anyway? [y/N] ").strip().lower() != "y":
        nightlight_set(was)
        sys.exit(1)
    return was


def nightlight_restore(was):
    if was is None:
        return
    say(f"restoring night light to enabled={was}", "==")
    nightlight_set(was)


def warmth_engine():
    """Which gamma engine holds the ramps right now, or None if unknowable.

    The warm layer is a SECOND writer of the same GAMMA_LUT the night light used
    to own, and since 2026-08-21 it is normally the only one: night-light off and
    `gamma-hold` running is the everyday state. Checking only the night light
    therefore passes while the panel is still 2760K warm.
    """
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


def warmth_multipliers():
    """The per-channel multipliers gamma-hold is holding right now."""
    if not shutil.which("device-manager"):
        return None
    r = subprocess.run(["device-manager", "warmth", "--json"],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return None
    try:
        m = json.loads(r.stdout).get("multipliers") or {}
        return (m["red"], m["green"], m["blue"])
    except (ValueError, KeyError):
        return None


def warmth_off(keep):
    say("Warm layer", "==")
    engine = warmth_engine()
    if engine is None:
        say("!! could not read the warm-layer state. If `gamma-hold` is running,")
        say("!! every reading below is of the warm layer, not the panel.")
        return None
    if keep:
        say(f"engine {engine}, LEFT RUNNING (--keep-warm): this measures the "
            "lived state, not the panel")
        return None
    if engine == "off":
        say("already released")
        return None
    # Captured BEFORE the release, because releasing loses it: `warmth-engine off`
    # discards runtime multipliers and re-acquiring reloads the module's reference
    # values instead. A session that fits new multipliers and then takes one clean
    # reading would otherwise hand the desktop back the OLD warm white and say
    # nothing about it.
    held = warmth_multipliers()
    subprocess.run(["device-manager", "warmth-engine", "off"],
                   capture_output=True, text=True)
    time.sleep(2)
    now = warmth_engine()
    if now != "off":
        say(f"!! warm layer still reports {now!r} after the release.")
        if input("   Continue anyway? [y/N] ").strip().lower() != "y":
            sys.exit(1)
    else:
        say(f"released (was {engine}), the calibrated base alone")
    return (engine, held)


def warmth_restore(was):
    """Put back the engine AND the multipliers it was holding, not just the engine."""
    if was is None:
        return
    engine, held = was
    say(f"restoring the warm layer to {engine}"
        + (f" at {' '.join(held)}" if held else ""), "==")
    if held:
        subprocess.run(["device-manager", "warmth-set", *held], capture_output=True)
    subprocess.run(["device-manager", "warmth-engine", engine],
                   capture_output=True, text=True)


def launch_browser(url):
    """A Chromium browser in app mode: no tabs, no toolbar, no URL bar to leak
    light onto the panel. Fullscreened through niri afterwards because
    --start-fullscreen is unreliable under ozone/Wayland."""
    exe = next((p for p in map(shutil.which, BROWSERS) if p), None)
    if not exe:
        fail(f"none of {', '.join(BROWSERS)} found to display the patches")

    # The dedicated profile directory is what makes this an INDEPENDENT process,
    # and the run depends on it rather than it being tidiness. The browser is
    # normally already running on this host; without a separate profile the new
    # --app window is opened by the EXISTING process, Popen returns a stub that
    # exits immediately, terminate() kills nothing, and the run ends with a
    # fullscreen patch window stranded over the desktop. The fresh profile also
    # guarantees no extension and no per-profile colour setting sits in the
    # measurement path.
    profile = tempfile.mkdtemp(prefix="patch-browser-")

    # Put it on the LG rather than wherever focus happens to be — Virtual-1, the
    # parked vkms output, is a real possibility and would measure nothing.
    niri("action", "focus-monitor", "DP-3")
    time.sleep(0.5)

    before = {w["id"] for w in windows()}

    proc = subprocess.Popen([
        exe,
        f"--user-data-dir={profile}",
        f"--app={url}",
        "--new-window",
        # Explicit rather than assumed: sRGB in, sRGB out, no transform. The
        # results doc §11.2 found --force-color-profile ignored under ozone, in
        # which case the default is also passthrough. Either way, no transform.
        "--force-color-profile=srgb",
        "--no-first-run",
        "--no-default-browser-check",
        "--disable-extensions",
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    # Fullscreen the browser, not whatever else had focus. fullscreen-window
    # acts on the FOCUSED window and is a TOGGLE, so firing it blind can
    # fullscreen the terminal or un-fullscreen something already full.
    #
    # Waiting for the new window to take focus by itself is what this used to do,
    # and it deadlocked: `focused-window` can be null for as long as niri has no
    # focus anywhere, which is the state the session was in when a run was started
    # from a terminal on another output. So the window is found by diffing the
    # window list — exact, since only one window opens here — and focused by id.
    new = None
    for _ in range(60):
        time.sleep(0.5)
        fresh = [w for w in windows() if w["id"] not in before
                 and any(n in (w.get("app_id") or "").lower()
                         for n in BROWSER_APP_IDS)]
        if fresh:
            new = fresh[0]
            break
    if new is None:
        close_browser((proc, profile))
        fail(f"no {os.path.basename(exe)} window appeared in 30s. Refusing to "
             f"fullscreen a random window and measure it.")

    niri("action", "focus-window", "--id", str(new["id"]))
    time.sleep(0.5)
    r = niri("-j", "focused-window")
    try:
        focused = json.loads(r.stdout) if r.stdout.strip() else None
    except ValueError:
        focused = None
    if not focused or focused.get("id") != new["id"]:
        close_browser((proc, profile))
        fail("the patch window would not take focus, so fullscreen-window would "
             "act on something else. Is a menu or the lock screen up?")

    niri("action", "fullscreen-window")
    time.sleep(1.5)
    return proc, profile


def close_browser(handle):
    """Terminate the browser, then make sure it is actually gone.

    Popen.terminate() alone is not enough: the process it holds is the launcher,
    and the browser that survives it keeps a fullscreen white window over the
    desktop with the meter still on it. Every process carrying this run's profile
    path is swept, which is precise — the path is a fresh mkdtemp nothing else
    can be using.
    """
    if not handle:
        return
    proc, profile = handle
    proc.terminate()
    try:
        proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        proc.kill()

    for sig, wait in ((signal.SIGTERM, 3.0), (signal.SIGKILL, 1.0)):
        strays = pids_using(profile)
        if not strays:
            break
        for pid in strays:
            try:
                os.kill(pid, sig)
            except OSError:
                pass
        time.sleep(wait)
    if pids_using(profile):
        say(f"!! a browser process is still holding {profile}; "
            f"a patch window may be stranded on the panel")

    shutil.rmtree(profile, ignore_errors=True)


def pids_using(profile):
    """PIDs whose command line names this profile directory."""
    found = []
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        try:
            with open(f"/proc/{entry}/cmdline", "rb") as fh:
                if profile.encode() in fh.read():
                    found.append(int(entry))
        except OSError:
            continue
    return found


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out-dir", default=None,
                    help="default: ../measurements/<today>/lg-dp3")
    ap.add_argument("--sets", default="srgb",
                    help="comma list: srgb,p3,shadow (default srgb — see below)")
    ap.add_argument("--settle", type=float, default=2.0)
    ap.add_argument("--port", type=int, default=8753)
    ap.add_argument("-y", dest="dtype", default="l")
    ap.add_argument("--ccss", default=None,
                    help="spectral correction .ccss (overrides -y)")
    ap.add_argument("--expect-clamp", choices=("on", "off"), default="off",
                    help="the state the panel is to be measured in, checked "
                         "against ~/.config/niri/srgb-clamp-mode before "
                         "anything is captured (default off)")
    ap.add_argument("--keep-warm", action="store_true",
                    help="leave the warm layer running (measures the lived "
                         "state, not the panel)")
    args = ap.parse_args()

    out_dir = args.out_dir or os.path.join(
        HERE, "..", "measurements",
        datetime.date.today().isoformat(), "lg-dp3")
    out_dir = os.path.abspath(out_dir)
    os.makedirs(out_dir, exist_ok=True)

    print(f"\n  LG capture session -> {out_dir}\n")
    preflight(args.expect_clamp)

    was = None
    warm_was = None
    browser = None
    awake = None
    try:
        awake = keep_awake()
        was = nightlight_off()
        warm_was = warmth_off(args.keep_warm)
        say("settling 10s after the gamma ramp cleared")
        time.sleep(10)

        for name in [s.strip() for s in args.sets.split(",") if s.strip()]:
            page = "patch-display-p3.html" if name == "p3" else "patch-display.html"
            # The shadow arm runs twice per session, once per transfer curve, so its
            # file is named for the curve in force — never overwrite the other arm.
            outs = {"p3": "01-p3-patches.txt", "srgb": "00-srgb-patches.txt",
                    "shadow": f"20-shadow-{response_now()}.txt",
                    "crosstalk": "50-crosstalk.txt",
                    "secondary": "90-secondary.txt"}
            out = os.path.join(out_dir, outs[name])
            # A reading is irreplaceable — the panel state that produced it is gone
            # the moment anything moves. The set name alone does not identify a run
            # (clamp on vs off both write 00-srgb-patches.txt), so refuse rather than
            # silently overwrite; --out-dir is how you take a second one.
            if os.path.exists(out):
                fail(f"{out} already exists. Point --out-dir somewhere else, or "
                     f"move that file first. Refusing to overwrite a reading.")
            url = f"http://127.0.0.1:{args.port}/{page}?drive=1"

            say(f"set '{name}' -> {os.path.basename(out)}", "==")
            cmd = [sys.executable, os.path.join(HERE, "measure-server.py"),
                   "--out", out, "--set", name, "--settle", str(args.settle),
                   "--port", str(args.port), "-y", args.dtype]
            if args.ccss:
                cmd += ["--ccss", os.path.abspath(args.ccss)]
            server = subprocess.Popen(cmd)
            time.sleep(2)  # let it bind before the browser asks for the page
            browser = launch_browser(url)
            rc = server.wait()
            close_browser(browser)
            if rc != 0:
                say(f"capture for '{name}' exited {rc} — the log may be "
                    "short. Check it before trusting it.", "!!")
            browser = None
            time.sleep(1)
    except KeyboardInterrupt:
        say("interrupted", "!!")
    finally:
        close_browser(browser)
        release_awake(awake)
        warmth_restore(warm_was)
        nightlight_restore(was)

    print(f"""
  Done. Written to {out_dir}

  Next:
    nix run nixpkgs#python3 -- {os.path.join(HERE, 'analyze.py')} \\
        {os.path.join(out_dir, '00-srgb-patches.txt')}

  Then write NOTES.md, recording at minimum: the OSD picture mode and
  brightness, that night light was off, the -y type used ({args.dtype}, with no
  spectral correction unless you sourced a .ccss), and the room lighting.
  A reading without its conditions is not a measurement.

  On the P3 set for this display: it is nearly meaningless here and is not run
  by default. Stock niri does no colour management, so an unmanaged browser
  converts color(display-p3) to sRGB before scanout and you measure the same
  native primaries the sRGB set already gave you. The P3 set only says
  something on a colour-managed display, which is exactly the Mac's point.
""")


if __name__ == "__main__":
    main()
