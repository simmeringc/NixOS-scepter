# 2026-08-15_font-improvements.md: what the browser actually gets

_Snapshot: 2026-08-15. Status: item 0 SHIPPED (`e48c48e`). Items 1 to 6 are PLANNED, no
code. Item 1 is a regression that ships alongside item 0 and should land first. Subject:
`modules/features/desktop/fonts.nix`, with a touch to
`modules/features/desktop/gtk.nix`._

_Amended 2026-08-23: Firefox was removed and Chrome is the only browser
(`subsystems/browsers/2026-08-23_chrome-only.md`). The measurements below were taken in
Firefox and stand as measurements; item 5's Firefox half is VOID, its GTK half is not. The
`system-ui`-through-GTK caveat no longer applies, because Chrome resolves the generic
through fontconfig._

## Where it stands

Reported symptom: Firefox text on a banking page and on Twitter read thin and technical
next to Chrome on macOS.

It was not a rendering problem, which is where this kind of complaint usually goes. The
panel is 4K at scale 1.5, about 163 DPI effective, running grayscale antialiasing with
`hintslight` and `rgba=none`. That is the same pipeline macOS has used since it dropped
subpixel antialiasing in Mojave. Turning on subpixel rendering or heavier hinting would
have made it worse, not better.

It was substitution. Pages name the macOS and Windows UI fonts directly, none of those
ship on Linux, and fontconfig fell back to whatever sorted highest. What the browser was
actually being handed:

| site asks for | resolved to (before) | resolved to (after `e48c48e`) |
| --- | --- | --- |
| `-apple-system`, `BlinkMacSystemFont` | DejaVu Sans | Inter |
| `system-ui` | DejaVu Sans | Inter |
| `Helvetica` | TeX Gyre Heros | Inter |
| `Helvetica Neue` | DejaVu Sans | Inter |
| `Segoe UI` | **Noto Sans CJK KR** | Inter |
| `Roboto` | DejaVu Sans | Roboto |
| `Arial` | Liberation Sans | Liberation Sans (unchanged, deliberate) |

Two mechanisms did the damage. `30-metric-aliases.conf` maps Helvetica onto TeX Gyre
Heros, a URW clone of the print Helvetica with no screen hinting and no optical sizing,
which is exactly the thin mechanical look that prompted this. And `Segoe UI` had no rule
at all, so it fell through to a Korean face whose Latin glyphs are worse again.

Item 0 installed Inter, Noto Sans and Roboto, pointed the UI family names at Inter through
`fonts.fontconfig.localConf`, and set `defaultFonts.sansSerif`. The localConf rules land in
`/etc/fonts/local.conf`, read at priority 51, which is after `30-metric-aliases.conf` at 30.
That ordering is the only reason they win, and it is noted at the option in `fonts.nix`.

What follows is what item 0 did not cover, plus one thing it broke.

## 1. Cantarell now resolves to an Arabic UI face

This is a regression introduced by item 0, and it is the reason this document leads with it.

```
fc-match Cantarell
  -> /nix/store/...-noto-fonts-2026.07.01/share/fonts/noto/NotoSansArabicUI.ttf
```

Sorted, the top four candidates are Noto Sans Arabic UI, Noto Sans Kannada UI, Noto Naskh
Arabic UI, then Inter. Before item 0 this landed on DejaVu Sans, because none of those
Noto faces existed on the box. Installing `noto-fonts` for coverage also handed fontconfig
a pile of new `* UI` subfamilies that can win a fallback sort.

The path: `45-latin.conf` gives Cantarell the sans-serif generic, and `60-latin.conf`
prefers `Noto Sans` at the head of its sans-serif list. That file is priority 60, so it runs
after the `defaultFonts.sansSerif` block at 52 and reorders what 52 set up. Cantarell matters
because it is GNOME's UI font, so GTK apps and GNOME-adjacent web properties ask for it by
name.

The exact ordering interaction inside `60-latin.conf` was not fully unpicked, and it does
not need to be. The fix is the mechanism already proven by `Segoe UI` in item 0: a
family-specific `<prefer>` at priority 51 inserts Inter directly behind the requested name,
ahead of any generic expansion a later file adds. Add `Cantarell` to `uiFamilies` in
`fonts.nix` and it resolves like the rest.

Worth doing in the same pass: audit for other families that regressed the same way. The
sweep that found this one covered about twenty common web families; a wider sweep against
the Noto `* UI` set would say whether Cantarell is alone.

## 2. Monospace stacks are unhandled, and two of them land on a proportional face

Code blocks on GitHub, docs sites and dashboards ask for a stack like
`SFMono-Regular, Consolas, "Liberation Mono", Menlo, monospace`. Today:

| asks for | resolves to | correct? |
| --- | --- | --- |
| `Consolas` | DejaVu Sans Mono | monospace, but dated |
| `SF Mono`, `SFMono-Regular` | DejaVu Sans Mono | monospace, but dated |
| `Menlo` | **Inter** | wrong, proportional |
| `Monaco` | **Inter** | wrong, proportional |

The split is explained by `45-latin.conf`: it knows `Consolas` and gives it the monospace
generic, and it does not know `Menlo` or `Monaco`, which are Apple fonts. Those two fall
through to sans-serif and now pick up Inter.

Menlo and Monaco were already wrong before item 0, landing on DejaVu Sans, so this is not a
regression. It is a pre-existing bug that item 0 made more visible by making the wrong answer
prettier and therefore harder to notice.

Fix: a second alias group in `localConf` pointing the mono family names at
`JetBrainsMono Nerd Font`, which is already installed and already in the closure for the
terminal. Same `<prefer>` shape as `uiFamilies`, different target. Refactor `preferInter`
into a two-argument `preferFamily family: target` when doing this.

## 3. Georgia has no stand-in

`Georgia` resolves to DejaVu Serif. Georgia is the default body serif on a lot of news
sites, blogs and banking long-form copy, and DejaVu Serif is a poor stand-in for it.

nixpkgs has `gelasio`, which is metric-compatible with Georgia, the same relationship
Liberation has to Arial. Install it and let the existing metric-alias machinery do the
rest, or alias explicitly if `30-metric-aliases.conf` does not already carry the pairing.

While here, two adjacent metric-compatible faces are cheap and free: `carlito` for Calibri
and `caladea` for Cambria. Both are common in documents that arrive from Office. Neither is
a browser concern, so they are optional.

Not recommended: `corefonts`. It gives the genuine Arial, Georgia, Verdana, Times New Roman
and Courier New with true metrics, which is strictly the most faithful answer, but it is
unfree and would mean flipping `allowUnfree` for fonts. The metric-compatible free set gets
the layout right, which is the part that actually matters.

## 4. The serif and monospace generics are still DejaVu

Item 0 deliberately overrode only `defaultFonts.sansSerif`, to keep the blast radius on the
reported problem and avoid quietly restyling documents and terminals. That was right for a
fix and is wrong as a permanent state: an unstyled `serif` page still gets DejaVu Serif and
an unstyled `monospace` block still gets DejaVu Sans Mono.

Proposed, once items 2 and 3 give these something better to point at:

```nix
defaultFonts = {
  sansSerif = [ "Inter" "Noto Sans" "DejaVu Sans" ];       # unchanged
  serif     = [ "Gelasio" "Noto Serif" "DejaVu Serif" ];
  monospace = [ "JetBrainsMono Nerd Font" "Noto Sans Mono" "DejaVu Sans Mono" ];
};
```

Check before shipping the monospace line: Ghostty sets its own family explicitly
(`dev/shell/ghostty.nix`), so the terminal is not affected, but anything reading the generic
is. Confirm that is wanted rather than assumed.

## 5. The browser's own defaults are unmanaged

**The Firefox half of this item is VOID as of 2026-08-23**, with the browser. What it
proposed — `programs.firefox.profiles.<name>.settings` holding
`font.name.sans-serif.x-western` and its siblings, so the browser's idea of the generics
matched fontconfig instead of being inferred — has no direct Chrome equivalent. Chrome's
font defaults are per-profile UI state, not policy, and `programs.google-chrome` exposes no
settings lever. Reopening this for Chrome means finding out whether the managed-policy
engine covers fonts at all, which has not been checked.

The observation that motivated it survives: nothing declares the browser's own font
preferences, so the fontconfig work above is doing all the lifting.

The GTK half is unaffected and still worth doing. `gtk.font` in `desktop/gtk.nix` is unset,
so GTK falls back to `Sans 10`, which now resolves to Inter — the result is already right,
but only by accident. Setting it explicitly makes GTK apps deliberate rather than
incidental.

## 6. Optional: stem darkening

If text still reads lighter than macOS after the above, the remaining difference is stem
darkening. macOS thickens stems as part of rasterisation; FreeType can do the same but ships
it off by default.

```
FREETYPE_PROPERTIES="cff:no-stem-darkening=0 autofitter:no-stem-darkening=0"
```

It is a session-wide environment variable, so it hits every app, not just the browser. At
163 DPI it is probably unnecessary, and it interacts badly with LCD filtering (not a concern
here, `rgba` is `none`). Treat it as a knob to try and revert, not a default. Measure before
and after on the same page rather than trusting an impression.

## Risks

- **Aliasing `Helvetica` reflows documents.** Already taken in item 0 and noted in
  `fonts.nix`. Inter has a larger x-height than Helvetica, so a LibreOffice document or PDF
  specifying Helvetica breaks lines differently than it would on macOS. Reversible by
  dropping one entry from `uiFamilies`.
- **Every fix here is a fallback ordering change, and ordering is global.** Item 1 is the
  proof: installing a font for coverage silently changed what unrelated families resolve to.
  After any change to `fonts.nix`, re-run the `fc-match` sweep across the full family list in
  the tables above, not just the family being fixed.
- **`fc-match` is not the browser.** It is a good proxy and it caught everything here, but
  webfonts bypass the whole question. Confirm changes in the browser on a real page. (The
  `system-ui`-through-GTK route this originally warned about was Firefox's; Chrome resolves
  the generic through fontconfig, so `fc-match` is a closer proxy now than it was.)
- **A browser caches the system font list at startup.** A rebuild alone proves nothing; the
  browser needs a restart before any of this is visible. Measured on Firefox, and there is
  no reason to assume Chrome differs, but it has not been re-measured.

## Decisions

- **Inter, not SF Pro.** SF Pro is what `-apple-system` resolves to on macOS and would be the
  exact answer, but Apple licenses it for designing Apple-platform interfaces, not as a
  system font on another OS. Inter is drawn on the same brief and is OFL.
- **Arial keeps Liberation Sans.** Metric compatibility is worth more than a nicer shape for
  a family that pages actively measure against. Same reasoning drives choosing Gelasio for
  Georgia in item 3 over simply pointing it at a serif that looks better.
- **Rendering settings stay as they are.** `hintslight`, grayscale, `rgba=none` is correct at
  this density and matches macOS. Item 6 is the only rendering-side item and it is optional.
- **Metric-compatible free fonts over `corefonts`.** Avoids `allowUnfree` for a fidelity
  difference that does not affect layout.

## Order

1. Item 1, the Cantarell regression, plus the wider sweep for others like it. It is a
   regression, it is one line in `uiFamilies`, and it should not sit.
2. Item 2, monospace aliases. Refactor `preferInter` to take a target while doing it, because
   item 4 depends on that shape.
3. Item 3, Gelasio, so item 4 has a serif worth defaulting to.
4. Item 4, the serif and monospace generics. After 2 and 3, not before.
5. Item 5, now the GTK preference alone (the Firefox half went with the browser).
   Independent of the rest; can land any time.
6. Item 6 only if the result still reads too light, and only as a deliberate experiment.
