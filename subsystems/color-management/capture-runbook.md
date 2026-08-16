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

## 0. The meter test — do this first, inside the return window

Blocking, and it has never been run: as of writing the meter has not been plugged in.
Everything below assumes it passes.

```
for d in /sys/bus/usb/devices/*/idVendor; do
  printf '%s:%s\n' "$(cat "$d")" "$(cat "${d%idVendor}idProduct")"
done | grep 0765
spotread -e
```

`lsusb` is not installed on this host; the sysfs loop above is the substitute.

| Result | Meaning | Action |
|---|---|---|
| no `0765:` line | dead unit or USB-C adapter fault | try another port/cable, then return |
| `0765:` present, any product ID | udev rule matches the **vendor**, so the PID does not matter | **pass** — record the real pair in §14.2 |
| enumerates, `spotread` says "Don't know unlock code" or hangs at instrument setup | protocol-level, not fixable downstream | return; hunt a used CCDIS3 |

The middle row is the expected outcome. Record the actual product ID in
`2026-07-05_srgb-clamp-results.md` §14.2, which currently carries `5020` as an
unconfirmed guess.

**Then check the display types**, which only exist once the instrument is attached:

```
spotread -\? 2>&1 | grep -A20 ' -y '
```

ArgyllCMS 3.4.1 ships **no** `.ccss`/`.ccmx` correction files, so the only spectral
corrections available are the ones stored in the meter's own firmware and enumerated
here. Pick the closest class per panel — mini-LED/OLED-ish for the MacBook, white-LED
IPS for the LG. If the list comes back generic-only, note it: an uncorrected colorimeter
sits ΔE 2–3 off on white, the same size as the effect being chased.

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

## 2. Serve the page to the Mac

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

`-e` emissive absolute, `-x` Yxy output, `-y` the display type from §0. Press Enter per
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
