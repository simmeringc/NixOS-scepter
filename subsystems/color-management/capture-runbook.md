# Capture runbook

The mechanical procedure for a measurement session with the Calibrite Display Pro HL.
Undated on purpose: it is meant to stay true and get edited, unlike the session
directories it produces. What to capture and *why* is
[`2026-07-05_srgb-clamp-results.md`](./2026-07-05_srgb-clamp-results.md) §14.3; this is
the how.

The apparatus is [`tools/patch-display.html`](./tools/patch-display.html) — a
self-contained page that fills the screen with one solid patch at a time, advanced by
hand. Nothing gets installed on the Mac.

---

## 0. The meter test — **PASSED 2026-08-16**

Kept for re-running after a driver or nixpkgs bump. The verdict and what it settled are
in `2026-07-05_srgb-clamp-results.md` §14.2b.

```
for d in /sys/bus/usb/devices/*/idVendor; do
  printf '%s:%s\n' "$(cat "$d")" "$(cat "${d%idVendor}idProduct")"
done | grep 0765
spotread -\? 2>&1 | grep -A6 -- '-c listno'
```

`lsusb` is not installed on this host; the sysfs loop above is the substitute.

Expected: `0765:5020`, and Argyll listing port 1 as
`X-Rite i1 DisplayPro, ColorMunki Display`. The Display Pro HL is an i1d3 down to the
product ID, so the unlock code works and no overlay bump to Argyll 3.5.0 is needed. If it
instead says "Don't know unlock code" or hangs at instrument setup, that is
protocol-level and not fixable downstream.

## 0a. Spectral corrections — do this before the session

**The display types are generic-only**, confirmed with the meter attached:

```
$ spotread -\? 2>&1 | grep -A20 -- ' -y '
 -y n|l    i1D3: Non-Refresh display [Default,CB1]
    r|c    i1D3: Refresh display [CB2]
```

`-Y y` (read even the slow serial-specific types off the instrument) adds nothing, and
nixpkgs' argyllcms ships **zero** `.ccss`/`.ccmx` files. So there is no mini-LED type, no
OLED type, no wide-gamut-LCD type. Nothing that matches either panel being measured.

An uncorrected colorimeter sits ΔE 2–3 off on white, the same size as the effect being
chased. Worse here than that sounds: the two panels are different classes (wide-gamut IPS
vs mini-LED), so the errors do not cancel and the LG-vs-Mac comparison carries the
*difference of two different* errors. That comparison is the whole deliverable.

**Get a `.ccss` per panel.** Best source first:

1. **[colorimetercorrections.displaycal.net](https://colorimetercorrections.displaycal.net/)**
   — community CCSS/CCMX by display model. Search for the LG (27" wide-gamut IPS,
   `LG HDR 4K 0x0006359D`, 27UP850 / 27UN880 class) and for the MacBook Pro mini-LED.
   A CCSS is display-side spectral data and the i1d3 supplies its own sensitivity curves
   from firmware, so one contributed from a *different* i1d3 unit works on ours. The site
   blocks scripted fetches, so use a browser.
2. **The vendor `.edr` set** via `oeminst`, if the database comes up empty. Needs a
   `my.xrite.com` account; no direct download link exists. Take it from X-Rite or
   Calibrite only, never a third-party mirror: a tampered EDR silently corrupts the
   measurements, which is worse than malware because it looks like data.

```
oeminst -n <installer>                      # dry run: show what it finds, install nothing
oeminst    <installer>                      # install to ~/.local/share/ArgyllCMS
spotread -\? 2>&1 | grep -A20 -- ' -y '     # confirm the new types appear
```

**Know what the vendor set does and does not give you.** It adds CRT, LCD CCFL IPS, LCD
CCFL Wide Gamut IPS, LCD RGB LED IPS, LCD White LED IPS, and Projector. **No mini-LED and
no WLED PFS/KSF.** Neither panel here has a real match in that list, so it is a better
baseline than generic, not a solution. The community database is the only route to an
actual match.

**Applying a correction does not need `oeminst`.** `spotread -X file.ccss` takes a file
directly; `oeminst` only promotes it into the `-y` menu. So a downloaded CCSS is usable
immediately:

```
spotread -e -x -X ~/path/to/lg-panel.ccss  <logfile>
```

Record the exact correction filename, or `-y l` if none, in each `NOTES.md`.

**Why before and not after:** Argyll applies corrections at measurement time and offers
no supported way to re-correct a finished log. On an i1d3 both CCSS and CCMX resolve to a
3×3 on the same raw sensor data, so re-correcting is not mathematically impossible, but
reconstructing the generic matrix to undo it is error-prone work you do not want to be
doing after the Mac has shipped.

If nothing suitable can be found in time, measure with `-y l` on both panels, say so
loudly in `NOTES.md`, and treat the absolute numbers as provisional.

---

## 1. Preconditions

Both displays, 30 minutes of warm-up before the first reading, and the room dark or at
least unchanging. Curtains shut. No lamp behind you, and nothing reflecting in the glass.

**LG (DP-3), driven by this machine**

- Night light **off**. It is `wlsunset -t 3100` respawned by Noctalia, so killing the
  process is not enough — turn it off in Noctalia, then confirm with `pgrep -a wlsunset`.
- Clamp stays **off** (`my.desktop.niri.srgbClamp.enable = false`, current state). That
  *is* the native-panel measurement condition; no rebuild needed.
- Record the OSD picture mode and brightness.

**MacBook**

- **True Tone off, Night Shift off, auto-brightness off.** True Tone especially: it
  tracks ambient light and silently poisons every reading.
- Sleep and screen saver set to Never for the session.
- Record the brightness slider position and the selected Displays → Color Profile.

**Browser**

Both machines display the same page. On the Mac, Safari color-manages it (sRGB → display
profile) — that is the rendering being captured. On this machine the browser must be
**unmanaged**, i.e. no ICC profile loaded, so the codes reach the panel untouched. Verify
before starting rather than assuming.

---

## 2a. Driven mode (preferred)

`tools/measure-server.py` serves the page *and* drives the meter, so a run costs
one command and zero keypresses:

```
cd ~/nixos/subsystems/color-management/tools
python3 measure-server.py --out <session>/<display>/00-srgb-patches.txt --set srgb
```

It prints a LAN URL. Open that on the display under test, fullscreen it, and the run
starts by itself. Per patch it sets the color, waits for the page to confirm the
compositor has actually shown it, waits `--settle` (default 2s), then fires one reading.

- `--set p3` for the nine wide-gamut patches, `--patches 0,11,13,15` for a subset.
- `--settle 3` if the panel is slow to stabilize.
- Ctrl-C quits the instrument cleanly and keeps the readings taken so far.
- Raw instrument chatter lands in `<out>.spotread-log` if a run misbehaves.

**Why the page is driven rather than the meter watching for a color change.** Patches 8
and 9 of the sRGB set are both `#000000` (standalone black, then gray 0%). A change
detector cannot see that boundary, so it would fire once instead of twice and silently
misalign every reading after it — a failure that produces a complete-looking file full of
wrong data. The driver knows the index because it chose it.

## 2. Serve the page to the Mac (manual fallback)

Serve it from here rather than copying it over. Nothing is left on a machine about to be
wiped and sold.

```
cd ~/nixos/subsystems/color-management/tools && python3 -m http.server 8000
```

Open `http://<this-host-lan-ip>:8000/patch-display.html` in Safari on the Mac, and the
same file locally on the LG. Fullscreen both (`f`, or Ctrl+Cmd+F on the Mac) and hide the
Mac's menu bar.

Keys: space advances, backspace goes back, `g` swaps the sRGB set for the P3 set, `l`
pins the label, `?` shows help. The label auto-hides after ~1.6s and sits top-left — read
the center of the screen.

---

## 3. Read

The meter plugs into **this** machine and reads whatever it is held against, so one
`spotread` session covers both displays.

```
mkdir -p ~/nixos/subsystems/color-management/measurements/$(date +%F)/{lg-dp3,macbook}
spotread -e -x -y <type> <session-dir>/<display>/00-srgb-patches.txt
```

`-e` emissive absolute, `-x` Yxy output, `-y` the display type from §0a. Press Enter per
reading; advance the patch on the display first.

Patch order is the page's own order, which follows §14.3: white → primaries → secondaries
→ black → gray ramp 0–100% → the 24 ColorChecker patches. 43 readings per display.

Then, **Mac only**, `g` to the P3 set and log it separately as `01-p3-patches.txt`. Nine
readings. This is the one capture that records what per-surface color management actually
buys — the thing §13 says one fixed CTM cannot deliver — and it is unrecoverable once the
machine ships.

Measure **both displays in one sitting**, same evening, same meter, same room. Cross-session
drift is large enough to muddy exactly the differences at issue, and after the sale the
pairing can never be redone.

---

## 4. Write it down

Per the [`measurements/README.md`](./measurements/README.md) conventions:

```
measurements/<YYYY-MM-DD>/
  lg-dp3/{NOTES.md,00-srgb-patches.txt}
  macbook/{NOTES.md,00-srgb-patches.txt,01-p3-patches.txt}
```

`NOTES.md` carries meter model, ArgyllCMS version, the `-y` type used, room conditions,
warm-up time, and every display setting from §1. A reading without its conditions is not
a measurement. Raw output goes in unedited.

Summaries, the comparison, and the ΔE table go back into
`2026-07-05_srgb-clamp-results.md` as §14.6 — not into the session directory, which holds
evidence rather than conclusions.

---

## 5. Known gap: the Mac's native gamut

§14.3's capture list says "primaries R/G/B" for both displays, but the phrase does not
mean the same thing on each, and it is worth being explicit before the readings get
misread later.

On the LG under stock niri, full-field `#FF0000` is unmanaged, so it lands on the panel's
**native** red — a real gamut measurement. On the Mac, Safari color-manages, so `#FF0000`
lands on **sRGB** red rendered by the panel, not the panel's native red. The two columns
are not the same quantity.

That is fine, because the goal is "what does this input code look like on the Mac", and
the color-managed rendering is exactly that. But it means:

- The Mac's sRGB column should come back close to the sRGB spec. If it does, the
  deflation §14.3 Priority 2 predicts has happened, and the meter's lasting value is on
  the LG. Read that as confirmation, not as a wasted session.
- The Mac's **native** panel gamut is not recoverable from the sRGB set. The P3 set in §3
  is the closest available substitute: with a P3-based display profile selected, the
  transform is near-identity, so those readings approximate the panel's P3 corner. True
  native primaries would need color management defeated entirely, which macOS does not
  offer. Not worth chasing.
- The genuinely per-unit, unrecoverable numbers are the Mac's **white point**, its
  **luminance**, and **how far it deviates from spec**. Those come out of the same
  readings. They are the reason for the deadline.
