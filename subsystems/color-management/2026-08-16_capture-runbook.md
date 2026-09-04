# 2026-08-16_capture-runbook.md: a measurement session end to end

The mechanical procedure for a measurement session with the Calibrite Display Pro HL.
Dated by when it was first written; edited in place to stay true, unlike the session
directories it produces, which are each dated by run. What to capture and *why* is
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
   from firmware, so one contributed from a *different* i1d3 unit works on ours. The
   site's HTML blocks scripted fetches, but the app endpoint answers them
   (found 2026-08-20):

   ```
   curl -A "DisplayCAL/3.9.19" \
     'https://colorimetercorrections.displaycal.net/?get&type=ccss&manufacturer_id=GSM'
   ```

   returns every LG CCSS concatenated; split on lines beginning `CCSS` and pick by
   `DESCRIPTOR`. The capture tools all take `--ccss <file>` and hand it to spotread
   as `-X`, replacing `-y`.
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

- **Warm layer released**, which since 2026-08-21 is the one that actually matters:
  `gamma-hold` normally holds the ramps. `device-manager warmth-engine off`, confirmed
  with `device-manager warmth`. The night light is the same switch: wlsunset is the
  fallback engine (`noctalia-nightlight.nix`, nominal 3144 K), disabled and following the
  same state file, so it is not running unless it was chosen — `pgrep -a wlsunset` if in
  doubt. `run-lg-session.py` does this itself now, but it did not until results doc §21.6,
  and a warm layer left running is invisible in the output. Since 2026-08-28 the LG's
  warmth is in the clamp's CTM (mode `warm`), not the ramp, so the next bullet releases it.
- Clamp **off if you are measuring the panel**, `warm` if you are measuring the daily
  pipeline, `clamp` for the gamut matrix. The Nix option has been `true` since
  2026-08-17, so the lever is the runtime mode file, not a rebuild:
  `echo off > ~/.config/niri/srgb-clamp-mode` plus a DP-3 modeset, then `echo warm` and
  another modeset afterwards. Confirm each switch in the journal (`applying mode Off`)
  before spending a reading, and remember to put it back — the desktop stays raw and
  unwarmed until you do.
- Record the OSD picture mode and brightness. Measure at the same brightness as the session
  you intend to compare against — everything through 2026-08-23 is at 32/100 — and re-read
  the ladder rather than trusting §18's, which had drifted 5% by 2026-08-23.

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

## 2. Getting the page onto the display, and running the capture

**`python3` is on PATH** (`hardware/argyllcms.nix` carries `pkgs.python3` in its Home
Manager half; `/etc/profiles/per-user/simmeringc/bin/python3`), so every script below runs
as plain `python3 <script>`. `lsusb` is still not installed.

### 2a. Paced capture — the default

One keypress per patch, on the display under test, and nothing between the machines:

```
cd ~/nixos/subsystems/color-management/tools
python3 measure-paced.py \
    --out ../measurements/<YYYY-MM-DD>/<display>/00-srgb-patches.txt --set srgb
```

Open `patch-display.html` on the display under test (copy it over, or serve it — see
2c), fullscreen it, leave it on patch 1, and press Enter in the terminal to start. The
script then names each patch, tells you when to advance, counts down while the panel
settles, fires the reading, and prints it.

- `--set p3` for the nine wide-gamut patches; `--patches 0,11,13,15` for a subset.
- `--settle 5` if three seconds feels rushed.
- Ctrl-C quits the instrument cleanly and keeps the readings taken so far.
- Raw instrument chatter lands in `<out>.spotread-log` when a run misbehaves.

**The countdown is the only safety mechanism.** The script cannot see the screen, so it
trusts that you advanced when told. Advance on the prompt, not after it.

### 2b. Driven capture — zero keypresses, needs a port open

`measure-server.py` serves the page and drives the meter together, so the run is fully
automatic. It needs the display machine to reach an HTTP server on this host, and
**this host's firewall opens only 22000**, with `tailscale0` trusted and Tailscale up
(this host is 100.64.0.2). So it works over Tailscale, or after opening a port, and not
otherwise.

```
python3 measure-server.py --out <...>/00-srgb-patches.txt --set srgb
```

Open the URL it prints with `?drive=1` on the end and fullscreen it. Per patch it sets
the color, waits for the page to confirm the compositor has actually shown it, waits
`--settle`, then reads.

**Why the page is driven rather than the meter watching for a color change.** Patches 8
and 9 of the sRGB set are both `#000000` (standalone black, then gray 0%). A change
detector cannot see that boundary, so it would fire once instead of twice and silently
misalign every reading after it — a failure that produces a complete-looking file full
of wrong data. The driver knows the index because it chose it.

### 2c. Serving the page

```
cd ~/nixos/subsystems/color-management/tools && python3 -m http.server 8000
```

Same firewall caveat as 2b. Copying the file to the Mac works too and needs nothing
open, at the cost of leaving a file on the Mac.

Keys, when advancing by hand: space forward, backspace back, `g` swaps sRGB for P3,
`f` fullscreen, `?` help. Nothing is drawn on screen but the patch itself.

---

## 3. Read

The meter plugs into **this** machine and reads whatever it is held against, so one
instrument covers both displays without moving anything but the sensor.

```
mkdir -p ~/nixos/subsystems/color-management/measurements/$(date +%F)/{lg-dp3,macbook}
```

The capture scripts in §2 invoke `spotread -e -x -y <type> -Y a <logfile>` for you:
`-e` emissive absolute, `-x` Yxy, `-y` the display type from §0a, `-Y a` averaging.
By hand it is the same command, one Enter per reading, advancing the patch first.

**spotread only writes its log on a clean exit.** Quit with `q`, never Ctrl-C, or a
finished run is lost. The scripts handle this on your behalf, including on Ctrl-C.

Patch order is the page's own order, which follows §14.3: white → primaries → secondaries
→ black → gray ramp 0–100% → the 24 ColorChecker patches. 43 readings per display.

Then, **Mac only**, the P3 set logged separately as `01-p3-patches.txt`. Nine
readings. This is the one capture that records what per-surface color management actually
buys — the thing §13 says one fixed CTM cannot deliver.

Measure **both displays in one sitting**, same evening, same meter, same room. Cross-session
drift is large enough to muddy exactly the differences at issue. (The Mac was never sold —
`2026-08-26_mac-into-the-lg.md` — so a pairing can be redone; one sitting is still the rule.)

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

## 6. The two-arm shadow session (the measured-response LUTs)

What the measured-response LUTs needed, run on 2026-08-23. What it is for is results doc
§19.6, what it found is §21, and this is how to run it again — for a re-fit, or for any
other change to the two 1-D stages.

**Do not run only the 43-patch set.** Every ColorChecker patch sits above code 52, where
the two curves agree within 3 %, so that run shows nothing and reads as "the change did
nothing". The `shadow` set is the one that can see it.

**Preconditions**, on top of §1: the patched niri must be the *running* binary, not merely
the built one — its store path is baked into `ExecStart`, so it goes live at login, and a
`nixos-rebuild switch` alone leaves the old one running. Check before spending the meter:

```sh
grep -qa srgb-clamp-response "$(readlink -f /proc/$(pgrep -x niri | head -1)/exe)" \
  && echo "patched niri is live" || echo "STOP: relogin first"
```

**The run.** Both arms in one sitting, one panel state, nothing else touched — that is the
whole point, and it is the comparison §18.3 could not make across two sessions.

```sh
cd subsystems/color-management/tools
CCSS=../measurements/2026-08-20/lg-dp3/lg-27up850n-w-i1-pro-2.ccss

arm () {                                  # $1 = srgb | measured
  echo "$1" > ~/.config/niri/srgb-clamp-response
  niri msg output DP-3 off; sleep 3; niri msg output DP-3 on; sleep 3
  journalctl --user -b 0 -u niri --since -30s |
    grep -o 'applying mode [A-Za-z]*, response [A-Za-z]*' | tail -1
}

arm srgb        # arm A: the curve that shipped before — READ the line it prints
./run-lg-session.py --sets shadow --ccss "$CCSS"

arm measured    # arm B: the panel's own curve
./run-lg-session.py --sets shadow --ccss "$CCSS"

./analyze-shadow.py ../measurements/$(date +%F)/lg-dp3/20-shadow-{srgb,measured}.txt
rm ~/.config/niri/srgb-clamp-response     # absent and `measured` mean the same thing
```

**Switch arms with a modeset, not a VT hop.** An output off/on is what the born-dead-boot
revive service does and it re-arms scanout (§11.4), which a VT switch does not; it also
rebuilds the surface, which is what makes both 1-D stages re-read the file. Then *read the
journal line* before spending a reading — the arm is cheap to confirm and expensive to get
wrong, and read-back of the blob is not the same evidence.

The output filename carries the curve, read from the compositor's own state file rather
than from the command line, so the arms cannot overwrite each other and the name cannot
disagree with what was applied.

**Reading the result.** `analyze-shadow.py` black-subtracts every chromaticity, and §19.6
explains why that is not optional: the panel's leak is bluish and the old curve is
blue-deficient at these codes, so the two partly cancel and *raw* composite chromaticity
makes the old curve look better than the fix below code 32. The 2026-08-23 run came out
flat at 0.0007–0.0023 on the `measured` arm against a peak of 0.0120 at code 12 on the
`srgb` arm, 10 of 11 steps better and none worse.

**Trust the middle of the ramp.** Code 8 sits at the black leak *and* below the lowest
measured knot at code 26, so it is unpinned twice over and both arms behave oddly there.
Codes 12–64 are the result, and under the warm layer the leak eats everything below
code 20.

**Then, cheap while the meter is set up:** the 43-patch run for the record
(`--sets srgb`), and the warm-layer checks. `--keep-warm` measures the lived state instead
of releasing it; a shadow set run that way, both arms, is what §21.3's white check and
§21.4's level-dependent tint came out of.

---

## 7. The crosstalk set (is a dim channel worth the same beside a bright one?)

The set that found why green is still off (results doc §22). Ten patches, about a minute,
and it is the A/B to re-run after **any** change to the monitor's own picture settings.

**Clamp OFF for this one** — it measures the panel, not the pipeline. Runtime, no rebuild:

```sh
echo off > ~/.config/niri/srgb-clamp-mode
niri msg output DP-3 off; sleep 3; niri msg output DP-3 on; sleep 3
journalctl --user -b 0 -u niri --since -30s | grep -o 'applying mode [A-Za-z]*'  # expect Off
./run-lg-session.py --sets crosstalk --ccss "$CCSS"
./analyze-crosstalk.py ../measurements/$(date +%F)/lg-dp3/50-crosstalk.txt \
                       ../measurements/2026-08-23/lg-dp3/00-srgb-patches.txt
echo warm > ~/.config/niri/srgb-clamp-mode    # and modeset again, or the desktop stays raw
```

**The number to watch is the ratio.** Each dim channel is read alone and again beside full
green; the ratio of the two contributions was **0.49** (red) and **0.40** (blue) on
2026-08-23. A ratio near 1.0 means the panel is channel-independent and the clamp can land
green; anything like a half means the panel is discarding the correction as fast as the
compositor applies it.

The tenth patch hands the panel exactly the codes the clamp produces for sRGB green, so
the second argument — any clamp-on 43-patch run — turns the last block into the control:
if those two agree, the CTM and LUTs are delivering and the fault is in the glass.

**Why this cannot be done over DDC.** Turning a picture-mode enhancement off has to happen
on the monitor's own buttons: §17.6 established that every colour write on this panel
fails `DDCRC_VERIFY`, commits nothing, and leaves the panel in a corrupted state until a
modeset. Read VCPs freely; write only `0x10`.
