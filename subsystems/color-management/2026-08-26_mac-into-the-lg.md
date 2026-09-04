# Driving the LG from the Mac: the comparison this project has never made

Written 2026-08-26. **Run the same day**: results doc §35 and
`measurements/2026-08-26/lg-dp3-from-mac/NOTES.md` hold the result (Mac → LG ColorChecker
mean ΔE00 2.76, this machine → LG 1.00). The procedure below stands for a re-run.

## Why this is the right test, and why every previous one was second best

The acceptance criterion, in the user's words: *"when we plug the Mac into the LG we see
those colours perfectly on the LG."*

Every measurement in this project so far compares **the LG driven by this machine** against
**the MacBook's own screen**. Those are two different panels — a wide-gamut IPS and a
mini-LED — so the comparison only works by routing both through the sRGB spec and arguing
that the Mac is accurate enough to stand in for it. That argument held (the Mac measured
ColorChecker mean ΔE00 0.73), but it costs a lot: every difference has to be attributed
between the two panels and the two pipelines, and the panels are not the same.

Driving the LG from the Mac removes the panel from the comparison entirely. One panel, one
set of OSD settings, one meter, one sitting; the only thing that changes is which machine
is sending the pixels. Whatever difference appears is **exactly what this machine's colour
pipeline gets wrong**, with nothing left to argue about.

It is also the only measurement that captures what macOS does that niri cannot. niri 26.04
speaks `zwlr_gamma_control` and nothing else — verified by searching the running binary for
every colour-management protocol name — so it has one correction for the whole screen. macOS
colour-manages per surface. On the same panel, that difference becomes a number.

## Before touching anything

The panel's calibration is specific to its current OSD state and this comparison is void if
that moves:

- **Picture Mode must stay Custom** (VCP `0x15` = `0x0b`). Do not let the input switch change
  it — some monitors keep picture mode per input, and if the Mac's input is on a different
  mode the whole test measures that instead.
- Brightness, contrast 70, colour preset 6500 K, gains 50/50/50 — read them before and after
  with `device-manager brightness` and `ddcutil getvcp 0x10 0x12 0x14 0x15`.
- **Never write a colour VCP** (results doc §17.6): they fail and corrupt the panel until a
  modeset. Brightness `0x10` is the one exception.

## The run

1. **This machine first**, so both halves share a panel state. Warm layer released, clamp on:

       cd subsystems/color-management/tools
       ./warmup-watch.py --ccss <ccss> --log <dir>/10-warmup.txt
       ./run-lg-session.py --expect-clamp on --sets srgb --ccss <ccss> --out-dir <dir>

2. **Move the cable.** Mac into the LG, same physical input if possible. Confirm the picture
   mode did not change.

3. **Same page on the Mac.** It is served over the LAN for exactly this reason — nothing gets
   installed on the Mac. Start the server here, open the page in Safari on the Mac,
   fullscreen it on the LG, and advance patches by hand while `spotread` runs here.
   The capture runbook has the manual procedure.

   Safari colour-manages, so what is being captured is macOS rendering sRGB onto the LG's
   profile. That is the target.

4. **Both arms, one sitting.** Do not split them across a night: the panel drifts about
   0.002 in xy over seven hours, which is the size of the entire remaining white error.

## What the answer means

Compare the two 43-patch runs patch by patch.

- **They agree to well under ΔE00 1** — then this machine is already rendering sRGB as well
  as macOS does, the calibration work is finished, and whatever still looks different is
  either brightness, the warm layer, or content that is not sRGB. Go to the P3 question
  below.
- **They disagree** — the difference is this machine's pipeline, measured on the panel that
  matters, and it is directly actionable. Feed it back into the matrix the same way §25 did.

Then the question that probably matters more, and which the sRGB set cannot answer:

- **Show wide-gamut content on both.** The P3 set on this machine measures the same as the
  sRGB set, because with no colour-management protocol the browser converts P3 to sRGB before
  scanout and the clamp then squashes what is left. On the Mac driving the same panel, P3
  content should render substantially wider. **If that gap is large, it is the thing the eye
  is reacting to**, and no amount of matrix work closes it — it needs per-surface colour
  management, which niri does not have.

## The thing to stop believing

The subsystem has said since 2026-08-15 that the MacBook is being sold and that a single
2026-08-16 reading is the only reference left. **It has not been sold.** It answers on the
LAN in 0.4 ms (checked 2026-08-26). Two tools and the device-manager option description had
hardened that into a reason not to re-measure. Re-measure.
