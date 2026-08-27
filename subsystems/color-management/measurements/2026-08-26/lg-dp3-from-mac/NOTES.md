# LG "HDR 4K" (DP-3) — 2026-08-26, driven by the MacBook

**The comparison this project existed to make, and never made until now:** one panel, one
picture mode, two computers. Every previous "match the Mac" number compared the LG against
the MacBook's *own screen* — two different panels bridged by the sRGB standard, with the
panel difference and the pipeline difference inseparable. Here the panel cancels.

## Conditions

The Mac drives the LG over its own input; this machine's DP-3 is disconnected, so DDC cannot
reach the monitor from here and every monitor setting below was read from the OSD by the
operator.

- **LG picture mode: Custom (`0x0b`)** — switched from Custom Game specifically for this
  test, because the Mac's input had been in Custom Game the whole time and a mode difference
  would have measured the mode instead of the software. Brightness 21, contrast 70,
  sharpness 80, Super Resolution+ off, Black Stabilizer 50 — identical to the settings this
  machine's own runs use.
- **Mac: Night Shift off, f.lux not running, no other colour adjustment.** Colour profile is
  **"LG HDR 4K"**, the display's own profile.
- Safari, fullscreen, driven mode over the LAN. Same meter, same `lg-27up850n-w-i1-pro-2.ccss`.
- **Two independent runs agreeing to 0.13 % per channel.** `00-srgb-patches-run1-unverified.txt`
  was taken before the Mac's state had been checked; it is kept because it turned out to
  agree, which is itself the evidence that nothing changed between them.

## The result

| | **Mac → LG** | **this machine → LG** |
|---|---|---|
| ColorChecker mean ΔE00 | **2.76** | **1.00** |
| max ΔE00 | 5.57 (CC07 orange) | 1.39 |
| patches over ΔE 2.0 | **15 of 24** | **0 of 24** |
| white | 0.3424, 0.3422 — **5081 K** | 0.3110, 0.3273 — 6609 K |
| Δu'v' from D65 | **0.0191** | **0.0013** |
| red / green / blue d_xy | 0.0100 / **0.0303** / 0.0026 | 0.0048 / **0.0016** / 0.0008 |
| cyan / magenta / yellow | 0.0201 / 0.0303 / **0.0344** | 0.0022 / 0.0032 / **0.0018** |

**This machine renders this monitor about three times more accurately than macOS does.**

## Why, as far as the measurements support it

| | gamut rendered |
|---|---|
| the panel's native gamut, clamp off | **1.107× sRGB** |
| what macOS renders | **1.053×** |
| what this machine renders | **1.000×** |
| what the EDID claims (~95 % DCI-P3) | ~1.35× |

macOS is not failing to correct — it corrects **about halfway**. That is the signature of a
correction aimed at a panel that is not this one, and §14.6 already established the reason a
profile would be wrong here: **this monitor's EDID overstates its gamut by 3.3×**, claiming
~95 % DCI-P3 for a panel that measures 1.11× sRGB. macOS builds "LG HDR 4K" from what the
display reports. This machine's matrix was derived from what the display *measures*.

The white is a second, independent error: 5081 K against our 6609 K, **Δu'v' 0.0191 from
D65**, five to ten times the threshold for noticing. And it is not only white balance —
adapting the Mac's primaries onto our white still leaves blue out by 0.026 and green by
0.025, so the gamut mapping is wrong underneath the cast.

**Stated as inference:** the profile mismatch is the leading explanation and it fits every
number, but it was not confirmed by reading the ICC profile itself. That is the one step that
would turn this from well-supported into settled.

## What it means for the project

**The premise was wrong.** Six weeks of work assumed the Mac was the reference and this
machine was chasing it. On the MacBook's *own screen* that held — it measures ColorChecker
0.73. **On this monitor it does not.** The Mac's advantage was its panel, not its colour
handling.

It also explains the report that started this session — that the LG "looks perfect" when the
Mac drives it. It does not measure perfect; it measures 5081 K with 15 of 24 patches visibly
off. What was being responded to was almost certainly **sharpness**, because the Mac's input
was in Custom Game (sharpness 100) the entire time while this machine's was in Custom
(sharpness 50). Warm and sharp reads as pleasant. It is not accurate.

**Which sharpness the numbers belong to.** The "this machine" column is the
`../lg-dp3-sharp100/` run, taken at sharpness 100. The monitor now sits at **80** — the OSD
steps in tens and 100 read over-sharp. Nothing was re-measured for it: sharpness moves
ColorChecker mean by 0.05 across its entire 50→100 range, with 0 of 24 patches over threshold
at either end, so 80 is inside the panel's overnight drift. It does not touch any conclusion
here.

| File | Contents |
|---|---|
| `00-srgb-patches.txt` | 43 patches, Mac→LG, Mac state verified. The run of record. |
| `00-srgb-patches-run1-unverified.txt` | The first run, before the Mac's state was checked. Agrees to 0.13 %. |
| `01-analysis.txt` | `analyze.py` over the run of record. Every number quoted above. |
| `01-analysis-run1-unverified.txt` | The same, over run 1, for the agreement check. |
| `*.spotread-log` | Raw instrument transcript for each run. |
| `lg-27up850n-w-i1-pro-2.ccss` | The spectral correction in force. Same file as every other LG session. |

Reproduce either analysis with:

    python3 tools/analyze.py measurements/2026-08-26/lg-dp3-from-mac/00-srgb-patches.txt
