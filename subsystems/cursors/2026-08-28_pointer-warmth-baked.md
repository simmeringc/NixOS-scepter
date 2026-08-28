# The one thing on the glass the colour pipeline never touches

> **Live since 2026-08-28.** `my.desktop.niri.warmPointer.enable`, in
> `modules/features/desktop/niri/warm-pointer/`. The pointer bitmaps ship with the
> srgb-clamp warm CTM already applied, because the hardware they are scanned out on
> refuses to apply it for us. `home.pointerCursor` moved here out of `desktop/gtk.nix`
> in the same change.

## The report

*"It doesn't seem to be getting hit by the screen warmth that we set. I don't know if
that's intentional."*

It was not intentional. It arrived one day after
`2026-08-27_pointer-cursor-declared.md` fixed an unrelated pointer problem, and it looked
at first like that fix had gone wrong — which is worth recording, because the two are
genuinely connected and the connection is not the obvious one.

## Why the pointer is exempt

**NVIDIA scans the hardware cursor plane out without the CRTC colour pipeline.** Every
pixel niri renders goes through `DEGAMMA → CTM → GAMMA_LUT`, which is where this
machine's entire warm white lives. The pointer is not rendered by niri into that
framebuffer; it is handed to a separate plane, and that plane is composited past the
colour stages. So the desktop is warm and the pointer is not.

Confirmed live rather than assumed: the boot journal shows niri applying
`mode Warm, response Measured` and `CTM set` on all three outputs, with the matrix taken
from the `srgb-clamp-matrix` override, while `gamma-hold` runs at `1.0 1.0 1.0` — the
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
none of it.

**PROVEN ON THE GLASS 2026-08-28, and it needed proving.** Everything above is *per-plane*
properties, while the CTM is a *CRTC* property — and in the generic DRM model CRTC colour
ops are post-blend, so the textbook answer is that they DO reach a cursor plane. The whole
change rests on NVIDIA departing from that, which had been inferred from three strands and
never tested.

The probe settles it. `degamma-invert` puts an inverted ramp in CRTC `DEGAMMA_LUT` and
clears the CTM, so everything the pipeline touches goes photo-negative:

```sh
echo degamma-invert > ~/.config/niri/srgb-clamp-mode
niri msg output DP-3 off && niri msg output DP-3 on     # re-reads the mode file
# ... look at the pointer, then put it back
echo warm > ~/.config/niri/srgb-clamp-mode
niri msg output DP-3 off && niri msg output DP-3 on
```

Journal confirmed `applying mode DegammaInvert`, `CTM cleared`, `DEGAMMA Invert` on DP-3.
**The LG inverted. The pointer did not** — still a dark arrow with a light outline while
every pixel around it was negative. The CRTC colour pipeline does not reach the cursor
plane on this driver, so the bake is the right correction and not a doubling.

Cost of running it: no window moved, all three outputs returned, and the only state change
was an empty trailing workspace on DP-3 taking a new id across the output cycle. Snapshot
`niri msg -j windows` and `workspaces` before touching an output and diff them after —
the check is free and it is the difference between "nothing broke" and "nothing appeared
to break".

**Run this before trusting any future change to which stage carries what.** It is ten
seconds, it needs no meter, and it is the only thing here that distinguishes a real
mechanism from a plausible one.

**This was already in the record, filed under someone else's name.**
`color-management/2026-08-20_compositor-color-landscape.md` and
`color-management/2026-08-26_kde-color-evaluation.md` both state it —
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
| **bake the transform in** (chosen) | pre-apply the pipeline's own function to the bitmaps, so the untransformed plane scans out an already-warm pointer | a rebuild whenever the matrix moves |

The first was the initial recommendation here and it was wrong on its own terms: it was
offered as "you won't notice it," which is a claim about **latency**, not about GPU load.
The GPU load genuinely is nothing on a 5080. The 16.7 ms is not nothing, it is the main
monitor's whole frame, and it is felt as the pointer trailing the hand.

The second was initially dismissed for going stale when the warmth is retuned. That
objection is weak **here specifically**: the Calibrite Display Pro HL has been returned
and `warm-layer.nix` already records that its constants cannot be re-derived on this
hardware. A knob that cannot turn is cheap to hard-code and expensive to pay frame
latency for.

## What is applied

Per channel of each pixel, in straight (un-premultiplied) colour:

    v' = panel_encode( clamp( M · panel_decode(v) ) )

`panel_decode` / `panel_encode` are **ports** of the identically named functions in
`niri-srgb-clamp.patch`, carrying the same measured `RESPONSE_KNOTS` — the panel's own
tone response, not the sRGB curve, for the reason that patch documents. `M` is the CTM.
The clamp matches the hardware's clamp ahead of the GAMMA stage, without which the
matrix's negative off-diagonal terms would wrap instead of clip.

**The port is verified at build time.** The generator fails the build unless the curve
reproduces every measured knot and `panel_encode` inverts `panel_decode` across the whole
8-bit domain. Measured: knots to `3e-17`, round trip to `5e-13`, both far inside one step
of the 16-bit LUT the patch feeds. A drift in the constants stops the build instead of
shipping a pointer baked for a white the screen does not show.

**Pixels are rewritten in place.** The TOC, chunk headers, hotspots and animation delays
are copied through byte for byte, so the only way the output can differ from the input is
in pixels. Verified across the theme: 63 entries, every file identical in size, every
alias still an alias, no broken links.

Spot-checked on the shipped `default` cursor at size 36: 673 transparent pixels
unchanged, 120 opaque black unchanged, all 42 opaque white moved to
`BGRA (106, 186, 255)` and none left at stock white.

## The two drifts this can suffer

**The matrix.** `matrix` in the module is a **copy** of the runtime
`~/.config/niri/srgb-clamp-matrix`, which stays hand-tunable on purpose — the patch
re-reads it on every apply, so a white can be tuned with no rebuild and no relogin. Nothing
makes the two agree. Retune the live one without rebuilding and the desktop moves while the
pointer stays, **with no error**: the same silent shape as the bug this work exists to
close. The built theme ships the matrix it was baked with, so:

```sh
diff <(grep -v '^#' ~/.icons/Adwaita-Warm/warm-matrix) \
     <(grep -v '^#' ~/.config/niri/srgb-clamp-matrix)
```

**`gamma-hold` leaving unity — and the diff above CANNOT see this one.** The bake
reproduces `DEGAMMA → CTM → re-encode`. But GAMMA_LUT does not carry the re-encode alone:
under a mode that encodes there, `set_gamma` composes it with whatever ramp a
`wlr-gamma-control` client last set — `lut[i] = ramp[OETF(i/(N-1))]`. That client is
`gamma-hold`. At `1.0 1.0 1.0` the composition **is** the plain re-encode and the bake is
exact, which is why this works today and is the settled design: the colour-management record
puts warmth in the CTM specifically so it cannot stack on the ramp.

But `warm-layer.nix`'s **default**, used whenever `~/.config/niri/warm-layer` is missing or
reset, is `0.9854 / 0.6762 / 0.4046`. Let that come back and the desktop takes a second,
large warm multiply the pointer never sees — reinstating this bug exactly, while the matrix
diff still reports clean. So check the engine too:

```sh
head -n1 ~/.config/niri/warm-layer        # must be: 1.0 1.0 1.0
```

Both are manual checks by design; automating them would mean a unit whose only job is to
notice files nobody edits.

## What the bake is not exact about

**Antialiased edges.** The cursor plane is alpha-blended with the framebuffer *after* the
colour pipeline, in encoded space. A composited pointer would blend *before* it, in the
framebuffer. The two agree exactly at alpha 0 and alpha 255 and differ slightly in between,
so the outline's antialiased fringe is marginally off from what compositing would produce.
A sub-pixel effect on a 1–2 px border; accepted, and no measurement in this subsystem can
see it.

**The clamp at the top of the range.** The red row sums to `1.013241`, so white's red
channel exceeds unity and is clipped. The bake clips it, on the assumption the hardware
clips it too rather than wrapping. That assumption is untested and it lands on the pointer's
most visible pixels — if it is wrong, white is the colour that shows it.

## Applying a change

Same rule as the theme swap next door: **a running compositor loads its cursor theme once,
at startup**, so a rebuild alone leaves the old pointer on screen. A full logout and login
is what applies it.

## The general rule

**The textbook pipeline is not the pipeline.** Generic DRM puts CRTC colour ops after plane
blending, which says the pointer should have been warm all along. It was not, and three
independent strands of evidence pointed the right way before anything was tested — but the
strands were all circumstantial, and a mechanism this cheap to probe should never have been
shipped on inference. **`degamma-invert` and its sibling probe modes exist for exactly this
and cost ten seconds.** The results doc already says the per-stage probes are the decisive
scanout-liveness test and to reach for them first; this is the second time that advice was
available and taken late.

**A caveat recorded against one candidate applies to whatever else shares its cause.**
The NVIDIA cursor-plane exemption was captured twice, correctly, as a thing to control for
when metering KWin. Nobody asked whether the machine we actually run had the same
hardware and therefore the same hole — and it did, the whole time. When a note names a
*driver* or a *protocol* rather than a *product*, it is describing our stack too.

Same shape as the `accepted but ignored` entries elsewhere in `subsystems/`: no error, no
diff, just a different result on the glass.
