# The one thing on the glass the colour pipeline half touches

> **Live since 2026-08-28.** `my.desktop.niri.warmPointer.enable`, in
> `modules/features/desktop/niri/warm-pointer/`. The pointer bitmaps ship pre-transformed by
> the pipeline stages the hardware cursor plane does not see, because it does not see all of
> them. `home.pointerCursor` moved here out of `desktop/gtk.nix` in the same change, and
> niri's own `cursor` block landed in `config.kdl` a few hours later.
>
> **This document was wrong once already and the correction is the most useful thing in it.**
> The first bake, shipped and superseded on the same day, undid one stage too many. Read
> *The bake that was still white* before anything else here.

## The report

*"It doesn't seem to be getting hit by the screen warmth that we set. I don't know if
that's intentional."*

It was not intentional. It arrived one day after
`2026-08-27_pointer-cursor-declared.md` fixed an unrelated pointer problem, and it looked
at first like that fix had gone wrong — which is worth recording, because the two are
genuinely connected and the connection is not the obvious one.

## Why the pointer is exempt, and only partly

**NVIDIA scans the hardware cursor plane out without the front of the CRTC colour
pipeline.** Every pixel niri renders goes through `DEGAMMA → CTM → GAMMA_LUT`, which is
where this machine's entire warm white lives. The pointer is not rendered by niri into that
framebuffer; it is handed to a separate plane, and that plane joins *part way down*. It
misses `DEGAMMA` and the `CTM`. It does not miss `GAMMA_LUT`.

Confirmed live rather than assumed: the boot journal shows niri applying
`mode Warm, response Measured` and `CTM set` on all three outputs, with the matrix taken
from the `srgb-clamp-matrix` override (_amended 2026-09-04: that file is gone since the
reinstall and the patch falls back to its baked `WARM` constant, the same nine numbers — see
the matrix note under *The three ways this goes wrong*_), while `gamma-hold` runs at
`1.0 1.0 1.0` — the
whole warm white is that CTM and nothing else, and the CTM is not gated to a connector.

**The plane is real and it is the one plane with no colour properties.** Enumerated on
`card1` with `DRM_CLIENT_CAP_UNIVERSAL_PLANES`: 12 planes, three per CRTC. On the CRTC the
pointer is currently on, plane 90 is `type=PRIMARY` (fb bound) and **plane 95 is
`type=CURSOR`, with a framebuffer bound** — so niri is genuinely scanning the pointer out on
hardware, not compositing it. Their property sets are the tell:

| plane | type | colour properties |
|---|---|---|
| 90 | PRIMARY | `NV_PLANE_DEGAMMA_LUT`, `NV_PLANE_BLEND_CTM`, `NV_PLANE_LMS_CTM`, `NV_PLANE_TMO_LUT`, `NV_INPUT_COLORSPACE`, … |
| 102 | OVERLAY | the same full set |
| **95** | **CURSOR** | **none of them** — only `COLOR_ENCODING`, `COLOR_RANGE`, `IN_FORMATS`, `alpha`, `pixel blend mode`, `type` |

Every other plane carries NVIDIA's whole per-plane colour stack. The cursor plane carries
none of it. **That table says nothing about the CRTC stages**, which is the trap the first
bake fell into: it is evidence about *per-plane* properties being used to reason about
*post-blend* ones.

## What is proven, and what is inferred

**PROVEN ON THE GLASS 2026-08-28: the CRTC `DEGAMMA_LUT` does not reach the plane.** This
needed proving, because in the generic DRM model CRTC colour ops are post-blend and the
textbook answer is that they DO reach a cursor plane.

`degamma-invert` puts an inverted ramp in CRTC `DEGAMMA_LUT` and clears the CTM, so
everything the pipeline touches goes photo-negative:

```sh
echo degamma-invert > ~/.config/niri/srgb-clamp-mode
niri msg output DP-3 off && niri msg output DP-3 on     # re-reads the mode file
# ... look at the pointer, then put it back
echo warm > ~/.config/niri/srgb-clamp-mode
niri msg output DP-3 off && niri msg output DP-3 on
```

Journal confirmed `applying mode DegammaInvert`, `CTM cleared`, `DEGAMMA Invert` on DP-3.
**The LG inverted. The pointer did not** — still a dark arrow with a light outline while
every pixel around it was negative.

Cost of running it: no window moved, all three outputs returned, and the only state change
was an empty trailing workspace on DP-3 taking a new id across the output cycle. Snapshot
`niri msg -j windows` and `workspaces` before touching an output and diff them after —
the check is free and it is the difference between "nothing broke" and "nothing appeared
to break".

**INFERRED, AND STILL NOT PROBED: that the plane joins specifically between the CTM and
`GAMMA_LUT`.** The probe above rules `DEGAMMA` out and says nothing about the other two.
The join point comes from the *symptom* instead, by elimination: a pointer whiter than the
desktop's white means one encode too many, a pointer oranger means one too few, and the
encoded bake came out whiter. That is sound but it is not a measurement, and the first bake
was every bit as confident.

**The probe that would settle it exists and costs ten seconds.** `regamma-invert` inverts
`NV_CRTC_REGAMMA_LUT`, which shares its hardware OLUT with `GAMMA_LUT`. Run it with
`gamma-hold` stopped, or that client's writes clobber the shared LUT:

```sh
systemctl --user stop gamma-hold
echo regamma-invert > ~/.config/niri/srgb-clamp-mode
niri msg output DP-3 off && niri msg output DP-3 on
# pointer inverts with the screen -> the OLUT does reach the cursor plane
echo warm > ~/.config/niri/srgb-clamp-mode
niri msg output DP-3 off && niri msg output DP-3 on
systemctl --user start gamma-hold
```

**This was already in the record, filed under someone else's name.**
`color-management/2026-08-20_compositor-color-landscape.md` and
`color-management/2026-08-26_kde-color-evaluation.md` both state the exemption —
*"the hardware cursor goes uncorrected on the KMS-offload path"* — as an NVIDIA caveat
inside the KWin evaluation, alongside the instruction to set "prefer accuracy" before
metering. It is a driver property, not a KWin one, so it was always true of our pipeline
too. It was written down as a thing to control for while measuring **something else**,
and never carried across to the desktop we actually run. That is why it cost a user
report to rediscover a fact this repo already held.

## Why it only became visible on 2026-08-28

**Black is a fixed point of every matrix.** Before 2026-08-27 the pointer was undeclared
and mostly black, so a pipeline that could not touch it changed nothing anybody could
see. Adwaita has a thick white outline — **35% of its opaque pixels**, against 49%
near-black — and white is where a warm CTM does its most visible work. Through the live
matrix, white leaves the pipeline at **(255, 186, 106)**. So the pointer went from
invisibly exempt to a cold white hole punched in a warm desktop.

The exemption did not change on 2026-08-27. Only the pointer's tone distribution did.

## The two fixes, and the cost that decided it

| | what it does | cost |
|---|---|---|
| `disable-cursor-plane` | niri debug option: composites the pointer into the primary framebuffer, so it goes through the CTM with everything else | a full output repaint per pointer move; pointer motion pinned to the frame cadence, **16.7 ms on DP-3 at 60 Hz**; direct scanout blocked while the pointer is over a fullscreen surface |
| **bake the transform in** (chosen) | pre-apply the stages the plane misses, so what it scans out is already what the pipeline would have produced by that point | a rebuild whenever the matrix moves |

The first was the initial recommendation here and it was wrong on its own terms: it was
offered as "you won't notice it," which is a claim about **latency**, not about GPU load.
The GPU load genuinely is nothing on a 5080. The 16.7 ms is not nothing, it is the main
monitor's whole frame, and it is felt as the pointer trailing the hand.

The second was initially dismissed for going stale when the warmth is retuned. That
objection is weak **here specifically**: the Calibrite Display Pro HL has been returned
and `warm-layer.nix` already records that its constants cannot be re-derived on this
hardware. A knob that cannot turn is cheap to hard-code and expensive to pay frame
latency for.

## The bake that was still white

**The first bake undid one stage too many, and the symptom barely moved.** It applied

    v' = panel_encode( clamp( M · panel_decode(v) ) )

on the belief that the plane missed all three stages. It does not miss `GAMMA_LUT`, so the
OLUT encoded the already-encoded bitmap a second time. White went out at roughly
**(255, 220, 169)** against the desktop's **(255, 186, 106)** — still lighter than
everything around it, and reported, accurately, as still bright white.

**Two encodes is a subtler wrong answer than none**, which is why it survived a rebuild, a
relogin and a review before a second user report caught it. The reading that would have
caught it faster is a single question about direction:

- pointer **whiter** than the desktop's white → a stage is being applied **twice**
- pointer **oranger** → a stage is **missing**

An unbaked pointer is white because the encode of full white is full white; a
double-encoded pointer is *nearly* white for the same reason, only at the top of the range.
The two look alike and mean opposite things.

## What is applied

Per channel of each pixel, in straight (un-premultiplied) colour:

    v' = clamp( M · panel_decode(v) )          # GAMMA_LUT supplies the encode

`panel_decode` is a **port** of the identically named function in
`niri-srgb-clamp.patch`, carrying the same measured `RESPONSE_KNOTS` — the panel's own
tone response, not the sRGB curve, for the reason that patch documents. `M` is the CTM.
The clamp reproduces the value the desktop pixel has at the same point, and 8 bits could
not hold the matrix's negative off-diagonal results anyway.

**The bitmaps are stored linear**, which is the whole difference from the first attempt.
`panel_encode` is no longer part of the transform; it stays in the generator because
inverting `panel_decode` across all 256 inputs is a far stronger check on the ported curve
than its eleven knots alone.

**The port is verified at build time.** The generator fails the build unless the curve
reproduces every measured knot and `panel_encode` inverts `panel_decode` across the whole
8-bit domain. Measured: knots to `3e-17`, round trip to `5e-13`, both far inside one step
of the 16-bit LUT the patch feeds. A drift in the constants stops the build instead of
shipping a pointer baked for a white the screen does not show.

**Pixels are rewritten in place.** The TOC, chunk headers, hotspots and animation delays
are copied through byte for byte, so the only way the output can differ from the input is
in pixels. Verified across the theme: 63 entries, every file identical in size, every
alias still an alias, no broken links.

Verified on the shipped theme: 35 files, **zero pure opaque white pixels**, zero pixels
whose premultiplied channels exceed their alpha, and every opaque white at
`(255, 129, 37)` — exactly the clamped row sums `(1.013 → 1.0, 0.504176, 0.14354)`. Fed
back through `panel_encode`, that lands on `(255, 186, 106)`, the desktop's white.

## The three ways this goes wrong

**The matrix.** `matrix` in the module is a **copy** of the runtime
`~/.config/niri/srgb-clamp-matrix`, which stays hand-tunable on purpose — the patch
re-reads it on every apply, so a white can be tuned with no rebuild and no relogin. Nothing
makes the two agree. Retune the live one without rebuilding and the desktop moves while the
pointer stays, **with no error**:

```sh
diff <(grep -v '^#' ~/.icons/Adwaita-Warm/warm-matrix) \
     <(grep -v '^#' ~/.config/niri/srgb-clamp-matrix)
```

_Amended 2026-09-04: the runtime file is **optional, and currently absent**. The 2026-09-03
reinstall wiped `~/.config/niri/srgb-clamp-matrix` and nothing restores it (the patch's
`matrix_override()` finds no file and niri logs no `CTM taken from srgb-clamp-matrix
override` line). The CTM then comes from the patch's baked `WARM` constant — a third input
the paragraph above does not list. It decodes to exactly the module's matrix
(`0.749842 0.238768 0.024631 / -0.007926 0.507171 0.004931 / -0.002146 -0.006161 0.151847`),
so the glass is right, but the diff above fails on the missing file. Until the file is
recreated, diff against the patch instead: decode `WARM` the way
`subsystems/color-management/tools/clamp_constants.py` decodes `GAMUT`, and compare the nine
numbers to `~/.icons/Adwaita-Warm/warm-matrix`:_

```sh
cd ~/nixos && python3 - <<'PY'
import re, sys
sys.path.insert(0, 'subsystems/color-management/tools'); import clamp_constants as c
b = c.PATCH.read_text().split("const WARM: [u64; 9] = [", 1)[1].split("];", 1)[0].replace("_", "")
print(*(f"{c._s31_32(int(w, 16)):.6f}" for w in re.findall(r"0x([0-9a-fA-F]+)", b)))
PY
```

**The transform, which that diff CANNOT see.** Right matrix, wrong pipeline stages, diff
clean — that is precisely how the encoded bake passed review. The built theme therefore
also ships `warm-bake`, naming what was applied, so a theme on disk says what it is:

```sh
cat ~/.icons/Adwaita-Warm/warm-bake       # output=linear, encode=gamma-lut, white=255,129,37
```

**The clamp mode.** The bake now depends on `GAMMA_LUT` carrying the panel OETF. Modes
`warm` and `clamp` both put it there. Mode `off` leaves that stage holding the bare client
ramp and the pointer scans out unencoded — a dark orange arrow. No other mode has been
checked against the pointer:

```sh
cat ~/.config/niri/srgb-clamp-mode        # must be: warm
```

**A client gamma ramp is no longer one of these, and the previous version of this document
had that wrong.** `GAMMA_LUT` composes the encode with whatever ramp a `wlr-gamma-control`
client last set, `lut[i] = ramp[OETF(i/(N-1))]`; that client is `gamma-hold`, whose default
outside `~/.config/niri/warm-layer` is `0.9854 / 0.6762 / 0.4046`. Under the encoded bake
the pointer skipped that ramp and the desktop did not, so a reset silently reinstated this
bug. Under the linear bake both index the same LUT with a linear value, so a ramp lands on
the pointer and the desktop alike. Keep `warm-layer` at unity for the reasons the
colour-management record gives — the pointer is no longer one of them.

**An output the patch never programmed now shows a wrong pointer**, where the encoded bake
would have given it a right-looking one. Every current output is programmed; a new monitor
or a virtual output that misses the clamp is the case to watch.

## What the bake is not exact about

**Precision, not blending — and that is a straight improvement.** The plane blends where it
joins, before `GAMMA_LUT`, so both it and the background are linear at that point and the
antialiased fringe composites in linear light, exactly as a pointer composited into the
framebuffer would. The encoded bake blended in encoded space and got that wrong.

What it costs instead is quantisation: a linear value in 8 bits spends its codes on the
highlights, and the OLUT stretches the darks back out. Measured over every pixel of the
stock theme against what the desktop path emits for the same colour: **92.6% exact, 96.3%
within two codes, worst case 13.8 codes** on a near-black pixel at 36% alpha. Flat black
and flat white are both exact. Accepted — the tail is entirely dark, mostly transparent
fringe. Do not soften those numbers to "a code or two"; the tail is real, it is just
confined to where nothing reads it.

## niri does not read the environment

**`niri` themes and sizes its own pointer from the `cursor` block in `config.kdl`, and from
nothing else.** `cursor.rs` only ever calls `env::set_var` on `XCURSOR_THEME` and
`XCURSOR_SIZE`; it never calls `env::var`. It *writes* both for everything it spawns.

That is the opposite of what `2026-08-27_pointer-cursor-declared.md` originally claimed, and
the consequence went unnoticed for a day: `home.pointerCursor` was sizing and theming every
**client** while niri drew its own pointer from its compiled-in defaults, `"default"` and
`24`. The size matched by coincidence, so the knob looked like it worked. The theme resolved
only because `~/.icons/default/index.theme` carries `Inherits=Adwaita-Warm` — and a loader
that skips `Inherits` answers with its own built-in pointer, which is pure white.

`config.kdl` now names the theme outright and carries the size, and the module asserts the
two declarations agree at evaluation time rather than trusting prose:

```
cursor {
    xcursor-theme "Adwaita-Warm"
    xcursor-size 20
}
```

**Size selects a bitmap, it does not scale one.** niri asks the theme for
size × integer output scale, takes the nearest image it ships, and draws it at
image size ÷ scale. Adwaita ships 24, 30, 36, 48, 72, 96, so at DP-3's integer scale of 2
the apparent size can only be 12, 15, 18, 24, 36 or 48 logical px. Anything from 17 to 21
lands on the same 36 px image. There is no fine adjustment without generating an
intermediate bitmap.

## Applying a change

**A running compositor loads its cursor theme once, at startup**, so a rebuild alone leaves
the old pointer on screen and a full logout and login is the documented way to apply one.

**There is a faster way and it is worth knowing.** niri reloads the cursor and clears its
texture cache whenever the parsed `cursor` block changes (`niri.rs`, guarded on
`config.cursor != old_config.cursor`). `config.kdl` is an out-of-store symlink into the
working tree, so changing `xcursor-size` to a neighbouring value and back forces two
reloads, and the second re-reads the bitmaps from the new store path. Pick a neighbour that
selects the same image — 19 and 20 both land on 36 px — and nothing visibly resizes. A
comment change will not do it: comments are not in the parsed config.

## The general rule

**The textbook pipeline is not the pipeline, and knowing that is not the same as knowing
where it diverges.** Generic DRM puts CRTC colour ops after plane blending, which says the
pointer should have been warm all along. It was not. But the correction shipped on
2026-08-28 assumed the divergence was total, and it is partial — the plane misses the front
of the pipeline and rides the back of it. The first probe was run, produced a true result,
and that result was over-read: `DEGAMMA does not reach the plane` was taken to mean
`no CRTC stage reaches the plane`. **A probe proves the stage it inverts and nothing else.**

**A caveat recorded against one candidate applies to whatever else shares its cause.**
The NVIDIA cursor-plane exemption was captured twice, correctly, as a thing to control for
when metering KWin. Nobody asked whether the machine we actually run had the same
hardware and therefore the same hole — and it did, the whole time. When a note names a
*driver* or a *protocol* rather than a *product*, it is describing our stack too.

**A silent-failure story deserves a guard, not a longer paragraph.** Both times this broke,
the previous version of this document had already written down the thing that went wrong as
a check to perform by hand. Checks nobody runs are prose. The theme now ships `warm-bake`
and the module asserts against `config.kdl`, because those fail on their own.

Same shape as the `accepted but ignored` entries elsewhere in `subsystems/`: no error, no
diff, just a different result on the glass.

## Amendment 2026-09-03: the orange pointer came back on a fresh home

The root reinstall reproduced the bug this record fixed, from the other side. Both inputs
the bake assumes were runtime files in the home directory and neither was declared:
`~/.config/niri/srgb-clamp-mode` (`warm`, the CTM carrying the warmth) and
`~/.config/niri/warm-layer` (the ramp at unity for the LG). With no files, the clamp came
up bare and gamma-hold held its measured warm ramp, so the desktop was warmed by the ramp
and the pointer, already warm from the bake, was warmed again by it: bright orange. Now
declared: the clamp module seeds the mode file to `warm` when absent, and the host lists
DP-3 and DP-2 in `warmLayer.outputDefaults` at unity, the declared resting state the
warm-layer module already had for guest panels.

_Amended 2026-09-04: there is a third runtime input, `~/.config/niri/srgb-clamp-matrix`, and
it is the one that stayed missing. Harmless today, because the patch's baked `WARM` equals
the module matrix; see the matrix note under *The three ways this goes wrong*._
