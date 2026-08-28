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

**The shape.** The macOS arrow is narrower and straighter-edged than Adwaita's, with a
**thinner** white outline and a squared-off tail where Adwaita's is rounded. This is most of
what "not the right pointer" means and it is a straight theme swap. Rendered side by side it
is a smaller difference than it sounds — see the comparison note below before spending on it.

**The drop shadow — already solved, and this item said otherwise at first.** macOS draws a
soft shadow under the pointer, XCursor has no concept of one, so a theme that has a shadow
has it baked into the pixels. That was written up here as a risk to the bake, on the grounds
that a shadow is dark low-alpha pixels and those are where the linear bake is least precise.
**Adwaita already has a drop shadow.** It is on the glass right now, through the bake,
looking correct. There is no new risk to measure; a shadowed macOS theme is doing what the
current theme already does.

**The size ladder — a theme CAN buy this, which this item also had wrong.** macOS scales its
pointer smoothly; here the apparent size can only be a size the theme ships divided by the
integer output scale, and Adwaita ships six. Wanting "a smidge smaller" ran straight into
that. But `apple-cursor` ships **fourteen** sizes, giving 8, 10, 11, 12, 14, 16, 20, 24, 28,
32, 36, 40, 44 and 48 logical px on DP-3 where Adwaita gives 12, 15, 18, 24, 36, 48. That is
a fine enough ladder to stop the problem being one. Resampling intermediate bitmaps in the
generator — which would mean giving up its "rewrite pixels in place, copy every other byte
through" safety property — is only worth considering if the chosen theme has a coarse ladder.

**Pointer acceleration.** The Mac's pointer *feel* is as much its acceleration curve as its
artwork, and that is a libinput concern in the `input` block, not a cursor theme at all.
Separate change, separate evidence, probably worth trying first because it is free and
reversible.

## Candidates, built and measured 2026-08-28

Sizes are what each theme's `default` cursor actually ships, taken from the built package,
with the logical size on DP-3 (integer scale 2) beside it:

| theme | bitmaps + aliases | shipped sizes | logical on DP-3 | note |
|---|---|---|---|---|
| **Adwaita** (current) | 35 + 28 | 24, 30, 36, 48, 72, 96 | 12, 15, 18, 24, 36, 48 | the baseline; has a drop shadow already |
| **apple-cursor** `macOS` | 44 + 101 | 16, 20, 22, 24, 28, 32, 40, 48, 56, 64, 72, 80, 88, 96 | 8 … 48 in fourteen steps | closest look, finest ladder, **unfree and uncached** |
| **capitaine-cursors** | 47 + 64 | 24, 30, 36, 48, 60, 72 | 12, 15, 18, 24, 30, 36 | macOS-inspired, based on Breeze; one extra rung |
| **WhiteSur-cursors** | 47 + 64 | 32, 40, 48, 64 | 16, 20, 24, 32 | macOS-inspired, based on capitaine; a *coarser* ladder |

`lyra-cursors` and `graphite-cursors` are also capitaine derivatives and were not measured.

**Rendered side by side at 96 px, `apple-cursor`'s `macOS` is a narrower, straighter arrow
than Adwaita's with a thinner white outline**; Adwaita's is broader and its tail stroke is
rounded. Both carry a drop shadow. The difference is real but modest — worth knowing before
paying anything for it. `apple-cursor` also ships `macOS-White`, which inverts the fill to
white with a black outline; that is the accessibility variant, not what macOS uses, so the
one to want is plain `macOS`.

**What `apple-cursor` actually costs**, checked rather than assumed:

- **`meta.license` is a pair**: `GPL-3.0-only` for the tooling and `Unfree` for the artwork,
  the latter with `redistributable = false`. It is a clone of Apple's designs, which is the
  whole reason.
- **Not in the binary cache** on `x86_64-linux` or `aarch64-linux` — Hydra does not build
  non-redistributable packages. It builds locally instead, in seconds, because the package
  only unpacks bitmaps. In practice this costs nothing.
- **No allowlist work.** `nixpkgs.config.allowUnfree` is already `true` repo-wide
  (`base/nix.nix`, mirrored in `hosts/home.nix`), so it simply installs. An earlier draft of
  this item claimed a predicate entry was needed; that was wrong.
- **The size has to be re-picked.** Nominal sizes differ, so `xcursor-size 20` asks for 40
  and lands on the 40 px bitmap, giving 20 logical px where Adwaita gives 18. **A theme swap
  silently changes the apparent size** whichever theme wins.

## What must not break

- The two assertions in `warm-pointer.nix` hold `config.kdl` and the module to the same
  theme name and size. A swap changes both; they will fail the build until it does.
- `warm-bake` in the built theme names the transform. If the generator grows a resampler,
  it should say so there too.
- The bake is aimed at a join point that is **inferred, not probed** — see the warmth
  record. A theme swap is a bad time to discover that; run `regamma-invert` first if it
  still has not been run by then.

## The smallest useful first step

Add `sourceTheme` to the module, point it at `apple-cursor`'s `macOS`, re-pick the size
against its ladder, rebuild, and look. It is the closest to the real thing, it has the
finest ladder of anything measured, its shadow is no different in kind from the one already
on screen, and the unfree flag costs nothing here because `allowUnfree` is already on and
the package builds in seconds.

`capitaine-cursors` is the fallback if the unfree artwork is unwanted on principle. It is
free, macOS-inspired, and its ladder is one rung finer than Adwaita's — enough to be an
improvement, not enough to make the size question go away.
