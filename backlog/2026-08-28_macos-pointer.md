# 2026-08-28_macos-pointer.md: making the pointer feel like the Mac's

_Captured 2026-08-28. Status: **candidate work, not scheduled. Nothing built.** Occasion:
finishing the warm-pointer bake and noticing that a pointer which is now the right colour is
still not the right pointer. Subject: what "more like macOS" actually decomposes into, and
which parts this repo can reach._

## Where this starts from

The pointer is Adwaita at size 20, warmed by
`modules/features/desktop/niri/warm-pointer/` and declared twice on purpose — once for
clients, once in `desktop/niri/config.kdl` for niri itself.
`subsystems/cursors/2026-08-28_pointer-warmth-baked.md` is the record and this item does not
restate it. Two facts from there govern everything below:

- **Any theme swap has to go through the bake.** The hardware cursor plane misses `DEGAMMA`
  and the `CTM`, so a theme pointed at directly comes back cold against a warm desktop. The
  generator currently hard-codes `pkgs.adwaita-icon-theme`; a swap needs a `sourceTheme`
  option first, which is small but is the actual first task.
- **Size selects a bitmap, it does not scale one.** That is the constraint the whole "feels
  like macOS" question keeps running into, below.

## What "more like macOS" decomposes into

Four separable things, in rough order of how much they change the feel:

**The shape.** The macOS arrow is narrower and more upright than Adwaita's, with a thicker
white outline. This is the bulk of the difference and it is a straight theme swap.

**The drop shadow.** macOS draws a soft shadow under the pointer. XCursor has no concept of
one, so a theme that has it has it baked into the pixels — and those pixels are exactly
dark, low-alpha greys, which is the one region where the linear bake is least precise
(92.6% of Adwaita's pixels are exact, but the worst case is 13.8 codes on a near-black pixel
at 36% alpha, and a shadow is nothing but such pixels). **Measure the shadow through the
bake before committing to a shadowed theme.** If it bands, that is an argument for a
shadowless macOS-alike rather than an argument against the bake.

**The size ladder.** This is the one that cannot be bought with a theme. macOS scales its
pointer smoothly. Here the apparent size can only be one of the sizes the theme ships,
divided by the integer output scale — on DP-3 that is six values and nothing between them.
Wanting "a smidge smaller" already ran into this once and the answer was that no such step
exists. Fixing it means generating intermediate bitmaps by resampling, which turns the
generator from "rewrite pixels in place, copy every other byte through" into "rebuild the
XCursor container" — and that in-place property is its main safety argument. Worth doing
only if the ladder is what actually grates.

**Pointer acceleration.** The Mac's pointer *feel* is as much its acceleration curve as its
artwork, and that is a libinput concern in the `input` block, not a cursor theme at all.
Separate change, separate evidence, probably worth trying first because it is free and
reversible.

## Candidates, built and measured 2026-08-28

Sizes are what each theme's `default` cursor actually ships, taken from the built package,
with the logical size on DP-3 (integer scale 2) beside it:

| theme | bitmaps + aliases | shipped sizes | logical on DP-3 | note |
|---|---|---|---|---|
| **Adwaita** (current) | 35 + 28 | 24, 30, 36, 48, 72, 96 | 12, 15, 18, 24, 36, 48 | the baseline |
| **capitaine-cursors** | 47 + 64 | 24, 30, 36, 48, 60, 72 | 12, 15, 18, 24, 30, 36 | macOS-inspired, based on Breeze; one extra rung |
| **WhiteSur-cursors** | 47 + 64 | 32, 40, 48, 64 | 16, 20, 24, 32 | macOS-inspired, based on capitaine; a *coarser* ladder |
| **apple-cursor** | not built | — | — | **`meta.unfree = true`** — derivative of Apple's artwork |

`lyra-cursors` and `graphite-cursors` are also capitaine derivatives and were not measured.

**`apple-cursor` is the closest to the real thing and is unfree**, which is a decision to
make deliberately rather than discover at rebuild time: it needs an `allowUnfree` predicate
entry, and this repo currently keeps that list short on purpose.

**WhiteSur is the most macOS-looking of the free ones and has the worst ladder** — four
sizes, none of them near the current 18 logical px. Note the trap: its nominal sizes are
larger across the board, so `xcursor-size 20` under WhiteSur asks for 40 and lands on 40,
giving 20 logical px, not 18. **A theme swap silently changes the apparent size**, and the
`config.kdl` size will need re-picking against whatever theme wins.

## What must not break

- The two assertions in `warm-pointer.nix` hold `config.kdl` and the module to the same
  theme name and size. A swap changes both; they will fail the build until it does.
- `warm-bake` in the built theme names the transform. If the generator grows a resampler,
  it should say so there too.
- The bake is aimed at a join point that is **inferred, not probed** — see the warmth
  record. A theme swap is a bad time to discover that; run `regamma-invert` first if it
  still has not been run by then.

## The smallest useful first step

Add `sourceTheme` to the module, point it at `capitaine-cursors`, rebuild, and look. It is
the closest ladder to what is on screen now, it is free, it needs no resampler, and it
answers the only question that matters cheaply: is the shape the thing that was bothering
us, or the size?
