# 2026-08-15_font-improvements.md: what the browser actually gets

_Snapshot: 2026-08-15. **Status as of 2026-08-27: every item is settled.** Items 0 through 6
shipped; item 7 is closed as decided against. The only thing still open anywhere in here is
the browser half of item 5, and the only unmeasured surface is Dolphin (GTK was measured
2026-08-27, below). Subject:
`modules/features/desktop/fonts.nix`, with a touch to `modules/features/desktop/gtk.nix`._

_**Resuming this? Read the "Pick it up here" section first.** It carries the current state
and the instrument that runs this document's `fc-match` sweep for you. Nothing is queued. The
rest of the file is the original investigation._

_Amended 2026-08-23, corrected 2026-08-27: Firefox was removed and there is one browser. That
browser is **Brave**, not Chrome — the decision in
`subsystems/browsers/2026-08-23_chrome-only.md` was reversed the same day and re-reached on
2026-08-25, and this document went on saying "Chrome" for four days. Nothing measured changes,
because Brave is the same Chromium build and every engine-level finding transfers. The
measurements below were taken in Firefox and stand as measurements; item 5's Firefox half is
VOID, its GTK half is not. The `system-ui`-through-GTK caveat no longer applies, because
Chromium resolves the generic through fontconfig._

_Amended 2026-08-26: a prior-art reference was added under "Pick it up here" — lucidglyph,
an existing project that chases the same goal this document does. It is a reference to read
before the A/B, not queued work._

_Amended 2026-08-26: item 6 is SHIPPED as an opt-in toggle that is OFF, and a second
rendering toggle for subpixel antialiasing ships beside it, also OFF. Both are declared in
`modules/features/desktop/fonts.nix` as `my.desktop.fontRendering.stemDarkening.enable` and
`my.desktop.fontRendering.subpixel.enable`, and both are set explicitly on the host in
`modules/hosts/nixos-scepter.nix`. The rendering this machine actually runs is unchanged: grayscale,
`hintslight`, `rgba=none`. What changed is that the two candidates are now one word apart
instead of an edit away, so they can be tried by eye and reverted. The rewritten item 6 and
the corrected decision below carry the detail._

_Amended 2026-08-27: **the stem-darkening A/B was run and stem darkening stays ON.** It was
judged side by side rather than a day apart, which is a change to the method this document
proposed and a better one: `subsystems/typography/tools/stem-darkening-ab.sh` opens two
Ghostty windows at the same instant carrying opposing `FREETYPE_PROPERTIES`, because FreeType
reads that variable once at library init and a running process can never be toggled. The
rewritten section below carries the result. Item 6 is settled, and so, later the same day,
were its curve, both generics, the GTK font, and item 7 -- see the status line at the top._

_Amended 2026-08-28: **this document is closed and has a successor.** The question it left
behind -- the terminal now renders the way it should and nothing else moved with it -- is
taken up by `2026-08-28_per-app-typography.md`, which surveys all five text engines on this
machine and plans the per-surface work. Three things carried forward from here: item 5's
Firefox proposal is NOT void, it moves to Thunderbird, which is the same Gecko prefs
mechanism under a different application; Dolphin is still the only unmeasured surface and is
scheduled there; and hinting, which this document never listed as a lever, turns out to be
the only one that reaches both Chromium and FreeType. Nothing settled here is reopened,
subpixel included._

## Pick it up here

Everything below this section is the original investigation and its plan, unchanged except
where an amendment says otherwise. This section is the current state and the next move.

**What this machine actually renders, right now:** grayscale antialiasing, `hintslight`,
`rgba=none`, **and stem darkening on** as of 2026-08-27. Item 0 changed which *family* gets
handed over; stem darkening is the first change this document has made to how a glyph is
drawn.

```nix
my.desktop.fontRendering.stemDarkening.enable = true;                              # settled
my.desktop.fontRendering.stemDarkening.curve  = "500,400,1000,375,2000,375,3000,0"; # settled
my.desktop.fontRendering.subpixel.enable      = false;   # CLOSED, decided against, see below
```

**All four rendering questions are now answered and none is queued work.** What remains in
this document is item 4's other half (the serif generic, decided: leave it), item 5 (done),
and the one thing nobody has measured: Dolphin (GTK was measured 2026-08-27, below).

**And an instrument.** There is a Typography page now, in the System Settings window since
2026-08-29 (`desktop/system-settings/app/devices/TypographyPage.qml`; it opened in Device
Manager's Video group, `subsystems/device-management/2026-08-26_typography-page.md`). The
`fc-match` sweep this
document's risk list tells you to re-run after any change to `fonts.nix` is that page: it
parses the alias list out of the generated fontconfig rules and grades each one, so a family
that stops resolving where it should goes amber without anyone remembering to check. It also
reports whether the running session still matches the configuration, which matters because
the stem-darkening toggle does not take effect until a relogin and nothing else says so.

### Stem darkening: settled ON, with a curve. The toggle alone does nothing.

_**Corrected 2026-08-27, later the same day.** Everything between the first version of this
section and this correction was measured with a broken method and the numbers in it were
wrong. What follows replaces them. The shipped configuration did not change; the reasoning
recorded for it did._

**Neither toggle is a desktop-wide setting**, which is the fact that shapes both decisions:

| toggle | what changes | what does not |
| --- | --- | --- |
| `subpixel` | the browser (Brave, Obsidian) | terminal, bar, every Quickshell app, GTK |
| `stemDarkening` | the terminal (Ghostty) | browser, bar, every Quickshell app, **GTK** |

GTK is no longer a question mark. Measured 2026-08-27 by rendering two Ghostty windows with
**identical titlebar text** and opposing settings, then diffing the GTK-drawn header bar: 38
of 96,084 pixels above threshold, mean luma 40.4967 against 40.4933. That is noise. GTK does
not honour stem darkening. Dolphin is now the only unmeasured surface. (The first attempt at
this gave the opposite answer because the two titlebars read "OFF" and "ON" and therefore
differed for the obvious reason. Identical content on both sides is not a nicety.)

**The measured result, and it is not what the first version of this section claimed:**

| setting | ink vs darkening off |
| --- | --- |
| darkening off | — |
| **darkening on, no curve set** | **−0.5%, i.e. nothing** |
| darkening on, curve `500,400,1000,275,1667,275,2333,0` | −0.1%, also nothing |
| **shipped: darkening on, curve `500,400,1000,375,2000,375,3000,0`** | **+11.3%** |
| darkening on, lucidglyph `500,0,1000,500,2500,500,4000,0` | +34% |

**`no-stem-darkening=0` on its own is a no-op here.** Whatever curve the autofitter falls
back on when none is supplied produces no darkening at this size, and neither does the curve
FreeType's documentation prints as the default — setting those published numbers explicitly
measures the same as having darkening switched off. All of the effect comes from supplying an
explicit curve. `fonts.nix` now carries an assertion that refuses the enable-without-curve
combination, because for one day that was the shipped state of this machine and it was doing
nothing.

Setting all four FreeType modules measures identically to setting `autofitter:` alone
(+0.00%), so the other three are harmless. They stay for a CFF or Type 1 face arriving later.

**Why the earlier numbers were wrong, because the failure is reusable.** The first version of
this tool compared two windows side by side and summed luma across the whole window above the
darkest pixel in frame. Both halves were broken:

- **Two windows cannot be diffed pixel for pixel.** They sit at different x, so their glyphs
  land on different subpixel phases and rasterise differently for reasons unrelated to the
  setting. Side by side, off-versus-on read as "no difference"; the same comparison done
  sequentially in one window reads cleanly.
- **Summing above the darkest pixel counts the background as ink.** A terminal is mostly
  background, so the figure moved with window size and diluted the real effect by roughly
  four. That is where "+2.10%" came from, and the claim that it agreed with the older
  freetype-py harness's "+2.9%" was two wrong numbers landing near each other.

The tool now captures **one** window repeatedly at a geometry locked across every capture,
alternating the two settings, and reports the run-to-run spread beside the difference. Spread
is 0.00% across three rounds, so the readings above are exact rather than approximate. It
refuses to report at all if the captured background is not a terminal background, or if the
window moved between captures. Two windows are still what `open` and `curve` show, because a
human judging weight is not counting pixels.

**Never turn both toggles on in one rebuild.** Stem darkening and LCD filtering interact.

### The curve is the whole setting

The curve is four (stem width, thickening) points with straight lines between them, both axes
in thousandths of a pixel. Which of those points a given glyph lands on is **not established
here** — earlier versions of this section asserted "the plateau where JetBrainsMono's stems
land, x=1200 to 1600" and that was never measured. The published-default row above is evidence
against it. What is established is the measured effect of each string, in the table above.

lucidglyph's was tried first and read **bold rather than darker**. The shipped curve is about
a third of the way from off to lucidglyph.

Three things this corrects in the lucidglyph notes above, all of which were wrong here until
they were measured:

- **The x axis is stem width, not ppem.** This document previously said the default curve is
  "weakest at 9 ppem and below" and that a curve is the knob for that. Those are two different
  FreeType mechanisms and the curve is not the one that addresses ppem.
- **lucidglyph's curve does not strengthen small text, it abandons it.** It sets hairline
  stems to zero thickening where the published default gives them the most, moving all the
  weight onto medium stems. That is why it needs its `embolden` rule below 14px — the rule is
  not an extra, it is the other half of the curve. The shipped curve keeps a hairline value
  instead, which is what makes skipping that rule safe. The rule stays unshipped because it is
  a fontconfig edit and would reach the browser, GTK and Qt rather than only the terminal.
- **FreeType documents that the y values "must be monotonically decreasing" and lucidglyph's
  rise.** Measured rather than trusted: FreeType honours it as written, which the +34% proves.
  The shipped curve is monotonic anyway and does not depend on that. A curve that starts being
  rejected after a FreeType bump fails silently, so re-measure rather than assume.

### Item 7, subpixel: CLOSED, decided against

Not tried, and deliberately not going to be. The reasoning below stands and nothing has
changed it: it reaches only the browser, it puts real colour into edges the niri sRGB CTM
then transforms so it cannot coexist with an active colour-measurement programme, and the
fringes survive into screenshots and the Sunshine stream. At 163 DPI effective, grayscale is
the same choice macOS made. Reopen only if the panel changes.

**Do not switch subpixel during a colour measurement run.** It puts real colour into edges
that are supposed to be neutral, the sRGB CTM then transforms that colour, and a run taken
with it on is not comparable to one taken with it off. That was the second reason stem
darkening went first: it changes coverage, not hue, and collides with nothing in
`subsystems/color-management/`. Subpixel has no such clearance, so it waits for a gap between
colour runs rather than being flipped whenever curiosity strikes.

### Prior art to read before the A/B: lucidglyph

`https://github.com/mikeldev0/macos-font-rendering` — the project is called **lucidglyph**,
formerly `freetype-envision`. It is the same goal as this document, packaged: make Linux text
read like macOS, by configuration only, with no patched libraries. Read it before running the
A/B above. It is a reference, not a dependency, and it is not queued work.

**Its recipe is three things, and this machine already runs two of them.** Grayscale
antialiasing, `hintslight`, and stem darkening on the `autofitter`, `cff`, `type1` and
`t1cid` drivers. The first two are the shipped state here. The third is exactly the toggle
item 6 ships off. So lucidglyph is not a different approach to try, it is an independent
confirmation that the three levers this document identified are the three that matter — and
its answer on the one open lever is "on", where this machine's is "off, untested".

**Three things in it we do not have:**

- **Custom darkening curve values for the autofitter**, not just `no-stem-darkening=0`.
  FreeType's property takes four `size,strength` breakpoints; item 6 only ever flips the
  boolean and accepts the default curve. That default is weakest at 9 ppem and below, which
  item 6 already names as the wrong place for it to be weak. A curve is the knob that fixes
  precisely that, and it is untried here.
- **A fontconfig `embolden` fallback for very small glyphs**, which lucidglyph adds for the
  same reason. Its own note is that some software ignores it.
- **A font shortlist**, which this machine happens to already satisfy: Inter, JetBrains Mono
  and MesloLG are all on its recommended list. Cantarell is on its *not* recommended list, for
  poor geometry at small sizes once darkened — which is a second, unrelated argument for the
  aliasing item 1 already shipped.

**It also explains the Chromium row in item 6.** That table records Chromium changing by
zero pixels under stem darkening and calls it measured but unexplained. Lucidglyph names the
cause: Chromium moved from FreeType to Fontations in 133 (February 2025), Skrifa has no
stem-darkening support, and 139 removed the FreeType fallback flag. That is a permanent
ceiling, not a misconfiguration, and it means the browser is out of reach for this lever for
good. It does not change the plan — judge stem darkening in Ghostty — it removes the
temptation to go looking for the missing browser effect.

**One thing to check that it raises and we have not:** it tells Sway users to set
`output * subpixel none`, because the compositor does not respect the global antialiasing
setting. niri has the same per-output notion. Whether niri needs the equivalent is unknown
here and worth a look when item 7 is tried, since it would be a second place `rgba` is
decided.

**Do not run its installer.** `sudo ./lucidglyph.sh install` writes into `/etc` and
`~/.config` and expects to own those files, which is the wrong shape for this machine. What is
portable is the values: read its fontconfig rules and its `FREETYPE_PROPERTIES` string, and
port anything worth having into `modules/features/desktop/fonts.nix` beside the two toggles.

### What is still open

**Items 1, 2 and 3 are done**, and each was verified before and after against the generated
fontconfig rather than assumed:

| asks for | was | is now |
| --- | --- | --- |
| `Cantarell` | Noto Sans Arabic UI | Inter |
| `Menlo`, `Monaco` | Inter, a proportional face | JetBrainsMono Nerd Font |
| `Consolas`, `SF Mono`, `SFMono-Regular` | DejaVu Sans Mono | JetBrainsMono Nerd Font |
| `Georgia` | DejaVu Serif | Gelasio |

Georgia needed no rule of ours: fontconfig's own `30-metric-aliases.conf` already pairs it
with Gelasio, so installing the package was the entire fix. `preferInter` became
`preferFamily target: family`, which is what item 2 asked for and what let the monospace
group reuse identical machinery with a different target.

**The audit item 1 also asked for is done and Cantarell was alone.** Twenty-seven common web
and UI family names were checked for the same signature, a name landing on a Noto `* UI`
face. Nothing else does. The same sweep confirmed no collateral movement: `Arial`,
`Segoe UI`, `sans-serif`, `serif`, `monospace` and twenty others resolve exactly as before.

**Item 4 is settled**: `monospace` points at JetBrainsMono Nerd Font, `serif` stays on the
NixOS default. It sat open for two weeks as "needs a decision, not work", which is exactly
what it was — the Typography page graded both generics GREEN the whole time and was right to,
because they resolved as declared. No instrument can flag a declaration nobody has decided
about. Item 4's own text did have the before-state wrong throughout: see the correction at
the section itself.

**Item 5 is settled**: `gtk.font` is declared as `Inter 10` in `desktop/gtk.nix`. It names
what GTK was already landing on through `Sans 10` and the sans-serif default, so nothing
moves; the point is that it is now a declaration. The GTK surface it governs is smaller than
it sounds — the Ghostty tab bar and titlebar, the blueman tray menus, the polkit password
dialog and the voxtype OSD. Dolphin is Qt Widgets and all five shell apps are Qt Quick.

**Items 6 and 7 are settled**: stem darkening on with a chosen curve, subpixel closed and
decided against. Both are above.

**Nothing in this document is queued work.** What is left is the one surface nobody has
measured, Dolphin, for either rendering toggle (GTK was measured 2026-08-27: it does not
honour stem darkening).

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

_**SHIPPED 2026-08-26.** `Cantarell` is in `uiFamilies` and resolves to Inter. The wider
audit this section asks for was run and it was alone. The diagnosis below is kept as written
because the mechanism it describes is what any future fallback regression will look like._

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

_**SHIPPED 2026-08-26.** `Menlo`, `Monaco`, `Consolas`, `SF Mono` and `SFMono-Regular` all
resolve to JetBrainsMono Nerd Font, through `preferFamily target: family`._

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

_**SHIPPED 2026-08-26.** `gelasio` is installed and `Georgia` resolves to Gelasio. No rule of
ours was needed: fontconfig's own metric aliases already carried the pairing, which is the
second half of what this section predicted. `carlito` and `caladea` were left out, as the
section says they are optional and not a browser concern._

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

## 4. The serif and monospace generics

_**SETTLED 2026-08-27.** `monospace` now points at JetBrainsMono Nerd Font; `serif` is left
on the NixOS default deliberately._

_**One correction to what this section said**, and one correction to the correction. It
claimed the generics were "still DejaVu". They were not: `52-nixos-default-fonts.conf`
declares **Noto Serif** and **Hack**, so the before-state below was wrong for two weeks._

_An earlier version of this amendment also claimed the Typography page could not see the
generics. **That was wrong and is withdrawn.** The collector parses both
`/etc/fonts/local.conf` and `/etc/fonts/conf.d/52-nixos-default-fonts.conf`, and grades
`sans-serif`, `serif`, `monospace` and `emoji` alongside the fifteen named families —
nineteen rows, the last four of which are the generics. The original text was right. The
mistake came from reading the first fifteen rows and concluding the list ended there._

_**What the change actually moves was measured, not assumed.** Not the terminal: Ghostty
names its family. It moves the 24 sites across nixos-manager, security-manager,
device-manager and disk-manager that ask for `"monospace"`, plus unstyled code on web pages.
Qt Quick does resolve the generic through fontconfig — `FontMetrics` at `pixelSize` 32 put
`"monospace"` on Hack exactly, 192.656 wide by 37.250 tall. The cost is vertical:
JetBrainsMono matches that width to within half a percent but sets a 13% taller line
(42.219), so those panes grow downward. Columns do not reflow; rows do._

_**`serif` stays on Noto Serif.** No QML in this desktop names it, so it reaches only
unstyled web pages, and Noto Serif is the better general screen serif. Gelasio is installed
to stand in for Georgia specifically, which is a substitution job rather than a default. The
proposal below to make Gelasio the serif default is declined for that reason._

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

_**GTK half SHIPPED 2026-08-27** as `gtk.font = { name = "Inter"; size = 10; }` in
`desktop/gtk.nix`. Nothing moved on screen, which was the point: it names the face GTK
already reached through `Sans 10`. The browser half below remains genuinely open and is the
only unanswered question left in this document._

**The Firefox half of this item is VOID as of 2026-08-23**, with the browser. What it
proposed — `programs.firefox.profiles.<name>.settings` holding
`font.name.sans-serif.x-western` and its siblings, so the browser's idea of the generics
matched fontconfig instead of being inferred — has no direct Chromium equivalent. The font
defaults are per-profile UI state rather than a Home Manager option, and `programs.brave`
exposes no settings lever for them.

**Corrected 2026-08-27:** this previously said the browser was Chrome and named
`programs.google-chrome`. It is Brave, and that matters here rather than being a naming
nit: Brave on this machine is *already* policy-managed through
`/etc/brave/policies/recommended/` (`subsystems/browsers/2026-08-25_brave-settings.md`). So
the open question is no longer "is there a policy lever at all" but the narrower "does
Chromium's policy list cover font families", which is answerable and has not been answered.

The observation that motivated it survives: nothing declares the browser's own font
preferences, so the fontconfig work above is doing all the lifting.

The GTK half is unaffected and still worth doing. `gtk.font` in `desktop/gtk.nix` is unset,
so GTK falls back to `Sans 10`, which now resolves to Inter — the result is already right,
but only by accident. Setting it explicitly makes GTK apps deliberate rather than
incidental.

## 6. Stem darkening, tried and kept ON

_**ON since 2026-08-27**, after the side-by-side A/B described under "Pick it up here". The
section below is the investigation that produced the toggle and the measurements behind it;
its "shipped off" framing is superseded by that verdict, and everything it says about what
the setting reaches and how much it moves still holds._

If text still reads lighter than macOS after the above, the remaining difference is stem
darkening. macOS thickens stems as part of rasterisation; FreeType can do the same but ships
it off by default.

```
my.desktop.fontRendering.stemDarkening.enable = true;
  -> FREETYPE_PROPERTIES="autofitter:no-stem-darkening=0 cff:no-stem-darkening=0
                          type1:no-stem-darkening=0 t1cid:no-stem-darkening=0"
```

It is a session-wide environment variable, so it hits every app, not just the browser, and
FreeType reads it once at library init: an app that was already running does not change, and
neither does one restarted from a shell that predates the rebuild. Log out and back in to
judge it fairly.

Three things about that property string were verified rather than assumed, by rendering
`nHomeReading` through freetype-py at `FT_LOAD_TARGET_LIGHT` and summing bitmap coverage:

- **It reaches the terminal and, as far as could be measured, nothing else.** This overturns
  what this document said in its first version, which was that stem darkening reaches
  everything because everything rasterises through FreeType. Everything does rasterise
  through FreeType; most things do not read FreeType's environment. Rendered under a nested
  headless compositor, off then on:

  | surface | result | honours it |
  | --- | --- | --- |
  | Ghostty | +2.9% ink across the window | **yes** |
  | Chromium (Brave, Obsidian) | 0 pixels changed | no |
  | Qt Quick (the bar, all five shell apps) | 307 px vs a 102 px noise floor, 0.00% ink | no |
  | GTK | not measured | unknown |
  | Dolphin (Qt Widgets) | not measured | unknown |

  The Chromium row was tested against two different FreeType properties, with the sandbox on
  and off, in the same harness where `FONTCONFIG_FILE` changed its rendering dramatically. So
  the environment reaches it and it declines to use it: Chromium and Qt set these properties
  programmatically at library init. The consequence for the A/B is above and it is the whole
  shape of the decision.

- **Where it does land, the size of the effect is per face, not global.** Summed bitmap
  coverage over `nHomeReading`, off then on:

  | face | 11 px | 16 px | change |
  | --- | --- | --- | --- |
  | Inter (the UI and browser face) | 49534 → 54047 | 108630 → 118464 | +9.1% |
  | MesloLG (installed, not selected) | 49049 → 53507 | 107833 → 117464 | +9.1% |
  | **JetBrainsMono (the terminal's face)** | **47786 → 57120** | **104446 → 124653** | **+19.4%** |

  JetBrainsMono is Ghostty's face, so the strongest number is the one that applies to the
  only surface that changes. The first version of this measurement stopped at Inter and
  MesloLG and reported "about 9%" as if it were a property of the toggle. It is a property of
  the face, and the face that matters here is the 19% one.
- **The `autofitter` module is the one that acts here; the other three are inert.** Both
  Inter and MesloLG are TrueType with `fpgm`/`prep`/`cvt` present, so there was a real
  question whether `hintslight` would route them through the native TrueType interpreter (no
  stem darkening available) or the auto-hinter (where it is). Setting `autofitter:` alone
  reproduced the full 9%; setting `cff:` alone changed nothing.
- **`no-stem-darkening` is per module and the modules do not share it.** FreeType exposes it
  on four: `autofitter`, `cff`, `type1` and `t1cid`. `cff` covers CFF outlines, which is what
  an OTF carries; Type 1 and CID fonts are the other two and are *not* covered by `cff`, so
  all four are set. The three inert ones exist so that a CFF or Type 1 face arriving later is
  not silently exempt from a setting the machine believes is on. Setting all four measured
  identically to setting `autofitter:` alone, which is the expected result and confirms the
  longer string parses.

Two caveats come from FreeType's own documentation and are easy to miss:

- **The auto-hinter half is upstream-experimental**, which is precisely why it ships off.
  Consistency with the CFF driver is explicitly not achieved, and the emboldening is weakest
  at the smallest sizes (9 ppem and below), which is the opposite of where it is wanted.
- **It assumes the consumer composites in linear space with gamma correction.** Without that,
  upstream says glyphs "appear heavy and fuzzy". Ghostty does composite that way on Linux
  (`alpha-blending` defaults to `linear-corrected`). That reads as luck rather than a caveat
  now: the one surface this setting reaches is also the one rendering it under the conditions
  it was designed for.

The old warning that it interacts badly with LCD filtering was written when `rgba=none` was
the only possibility. It is now conditional: it applies exactly when the subpixel toggle
below is also on, which is the argument for never turning both on in the same rebuild.

## 7. Subpixel antialiasing, shipped as a toggle that is off

Not part of the original set, and it contradicts nothing above: the finding that grayscale is
correct at this density stands, and this exists to let that finding be checked by eye instead
of trusted.

```
my.desktop.fontRendering.subpixel.enable = true;   ->  fontconfig rgba = "rgb"
```

`lcdfilter` is deliberately not tied to it and stays at `default`. That option's own
documentation names `none` as the choice above 200 DPI; this panel is about 163 DPI
effective, below the line.

Three reasons to expect this one to lose, all of which the A/B should confirm or overturn:

- **It reaches almost nothing, and this was measured rather than argued.** Rendering the
  same content under `rgba=none` and `rgba=rgb` in a nested headless compositor:

  | surface | coloured glyph-edge pixels, none → rgb | honours it |
  | --- | --- | --- |
  | Chromium (Brave, Obsidian) | 4.8% → 30.7% | **yes** |
  | Qt Quick (this app, the bar, all five shell apps) | 345 changed px, noise floor 102 | no |
  | GTK | not applicable, reads `gtk-xft-rgba`, and GTK4 forces the order to default | no |
  | Ghostty | no subpixel setting exists | no |
  | Dolphin (Qt Widgets) | not measured | unknown |

  The Qt Quick row is the one that overturned an earlier assumption here. "Qt honours
  fontconfig" is true of the widget stack and false of Qt Quick, and Qt Quick is what this
  entire desktop shell is written in. Control for that measurement: swapping the font family
  outright moved 32955 pixels in the same region, so the harness was demonstrably reaching
  the app.

  The GTK reasoning is source-read rather than measured: `gsk_reload_font` resets cairo to
  `CAIRO_SUBPIXEL_ORDER_DEFAULT` before rasterising into the glyph atlas (GTK 4.22.4), and
  the antialias settings come from `gtksettings.c`, fed on Wayland by the settings portal
  key `org.gnome.desktop.interface font-rgba-order`.
- **It puts real colour into edges that are meant to be neutral,** and the niri sRGB CTM then
  transforms that colour along with everything else. It must not be switched during a colour
  measurement run, and a run taken with it on is not comparable to one taken with it off.
- **Fringing follows the pixels off the panel.** Anything that resamples the framebuffer
  carries the fringes: the Sunshine stream and screenshots both.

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
  `system-ui`-through-GTK route this originally warned about was Firefox's; Chromium resolves
  the generic through fontconfig, so `fc-match` is a closer proxy now than it was.)
- **A browser caches the system font list at startup.** A rebuild alone proves nothing; the
  browser needs a restart before any of this is visible. Measured on Firefox, and there is
  no reason to assume Brave differs, but it has not been re-measured.

## Decisions

- **Inter, not SF Pro.** SF Pro is what `-apple-system` resolves to on macOS and would be the
  exact answer, but Apple licenses it for designing Apple-platform interfaces, not as a
  system font on another OS. Inter is drawn on the same brief and is OFL.
- **Arial keeps Liberation Sans.** Metric compatibility is worth more than a nicer shape for
  a family that pages actively measure against. Same reasoning drives choosing Gelasio for
  Georgia in item 3 over simply pointing it at a serif that looks better.
- **`hintslight` and grayscale stay; stem darkening was added on top.** The density argument
  holds and still matches macOS, and item 7's `rgba=none` is still the shipped state and
  still the recommendation. What changed on 2026-08-27 is item 6: tried side by side, judged
  better on JetBrainsMono, kept. That was a decision taken from a comparison rather than
  from the default, which is the only reason it overrides the "leave rendering alone"
  position the rest of this document argues. Turning both on at once remains the one thing
  to avoid, because stem darkening and LCD filtering interact and the result says nothing
  about either — which now means item 7 must be judged against stem darkening being on.
- **Metric-compatible free fonts over `corefonts`.** Avoids `allowUnfree` for a fidelity
  difference that does not affect layout.

## Order

1. ~~Item 1, the Cantarell regression, plus the wider sweep for others like it.~~ DONE, and
   the sweep found it was alone.
2. ~~Item 2, monospace aliases, refactoring `preferInter` to take a target.~~ DONE, and item
   4 now has the two-argument shape it depends on.
3. ~~Item 3, Gelasio.~~ DONE, so item 4 has a serif worth defaulting to.
4. ~~Item 4, the serif and monospace generics.~~ DONE 2026-08-27: `monospace` to
   JetBrainsMono, `serif` left alone on purpose.
5. ~~Item 5, the GTK preference.~~ DONE 2026-08-27 as `Inter 10`. The browser half of that
   section is the one thing in this document still genuinely open.
6. ~~Item 6, stem darkening.~~ DONE 2026-08-27: kept ON, with a chosen curve rather than
   FreeType's, both decided side by side with `tools/stem-darkening-ab.sh`.
7. ~~Item 7, subpixel.~~ CLOSED 2026-08-27, decided against rather than tried.

**This list is finished.** The two things left anywhere in this document are the browser half
of item 5 and the fact that Dolphin has never been measured for either rendering setting
(GTK was, 2026-08-27). Neither is queued.
