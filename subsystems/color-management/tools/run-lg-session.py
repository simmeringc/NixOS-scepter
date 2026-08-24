#!/usr/bin/env python3
"""Full LG capture session: set the stage, run the flight, put it all back.

    run-lg-session.py [--out-dir DIR] [--sets srgb,p3,shadow] [--settle 2]

The LG runs on this machine, so unlike the Mac there is nothing to hold and no
keypresses to reach: the browser and the meter are both local, the page is served
on 127.0.0.1 (so the firewall is not involved), and measure-server.py drives both.
The screen is fullscreen and unreadable for the whole run, which is the point.

What it does, in order:

  1. Preflight. Meter present, niri running, DP-3 connected, clamp off.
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

The one thing it deliberately does NOT check is warm-up, because it cannot: give
the panel 30 minutes before you start it.
"""

import argparse
import datetime
import json
import os
import shutil
import subprocess
import tempfile
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SETTINGS = os.path.expanduser("~/.config/noctalia/settings.json")
VENDOR = "0765"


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


RESPONSE_FILE = os.path.expanduser("~/.config/niri/srgb-clamp-response")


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


def preflight():
    say("Preflight", "==")

    mid = meter_present()
    if not mid:
        fail("no colorimeter on the USB bus. Plug it in, or replug it.")
    say(f"meter {mid}")

    if not shutil.which("spotread"):
        fail("spotread not on PATH (my.hardware.argyllcms.enable)")

    r = niri("-j", "outputs")
    if r.returncode != 0:
        fail("niri is not answering. Is the session up?")
    outs = json.loads(r.stdout)
    if "DP-3" not in outs:
        fail(f"DP-3 not connected. Outputs: {', '.join(outs)}")
    lg = outs["DP-3"]
    say(f"DP-3 {lg['make']} {lg['model']} serial {lg['serial']}")

    # The clamp must be off, because "measure the native panel" IS the clamp-off
    # state (results doc §14.4).
    #
    # Checked by looking for the patch's own string literals in the running
    # binary, which is ground truth and cheap. The documented check in §8 is
    # `journalctl -b 0 | grep srgb-clamp`, and that is now WRONG on this host:
    # LAUREL logs every executed command to the audit journal, so any shell
    # command naming an srgb-clamp file matches and the check reads as a
    # positive forever after.
    patched = clamp_patched()
    if patched is None:
        say("!! could not identify the running niri; check the clamp by hand")
    elif patched:
        say("!! the running niri IS the sRGB-clamp patched build.")
        say("!! This session is supposed to measure the NATIVE panel.")
        if input("   Continue anyway? [y/N] ").strip().lower() != "y":
            sys.exit(1)
    else:
        say("clamp off (running niri is the stock build)")

    say("panel warm-up is NOT checked. 30 minutes on before you started, yes?")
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
    return engine


def warmth_restore(was):
    if was is None:
        return
    say(f"restoring the warm layer to {was}", "==")
    subprocess.run(["device-manager", "warmth-engine", was],
                   capture_output=True, text=True)


def launch_browser(url):
    """Chrome in app mode: no tabs, no toolbar, no URL bar to leak light onto
    the panel. Fullscreened through niri afterwards because --start-fullscreen
    is unreliable under ozone/Wayland."""
    exe = shutil.which("google-chrome-stable") or shutil.which("chromium")
    if not exe:
        fail("no Chrome/Chromium found to display the patches")

    # The dedicated profile directory is what makes this an INDEPENDENT process,
    # and it is load-bearing rather than tidiness. Chrome is normally already
    # running on this host; without it the new --app window is opened by the
    # EXISTING Chrome, Popen returns a stub that exits immediately, terminate()
    # kills nothing, and the run ends with a fullscreen patch window stranded
    # over the desktop. The fresh profile also guarantees no extension and no
    # per-profile colour setting sits in the measurement path.
    profile = tempfile.mkdtemp(prefix="patch-chrome-")

    # Put it on the LG rather than wherever focus happens to be — Virtual-1, the
    # parked vkms output, is a real possibility and would measure nothing.
    niri("action", "focus-monitor", "DP-3")
    time.sleep(0.5)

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
    # acts on the focused window and is a TOGGLE, so firing it blind can
    # fullscreen the terminal or un-fullscreen something already full.
    for _ in range(40):
        time.sleep(0.5)
        r = niri("-j", "focused-window")
        try:
            w = json.loads(r.stdout) if r.stdout.strip() else None
        except ValueError:
            w = None
        if w and "chrom" in (w.get("app_id") or "").lower():
            break
    else:
        proc.terminate()
        shutil.rmtree(profile, ignore_errors=True)
        fail("the Chrome window never took focus. Refusing to fullscreen a "
             "random window and measure it.")

    niri("action", "fullscreen-window")
    time.sleep(1.5)
    return proc, profile


def close_browser(handle):
    if not handle:
        return
    proc, profile = handle
    proc.terminate()
    try:
        proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        proc.kill()
    shutil.rmtree(profile, ignore_errors=True)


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
    preflight()

    was = None
    warm_was = None
    browser = None
    try:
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
                    "crosstalk": "50-crosstalk.txt"}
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
