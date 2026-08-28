# 2026-08-28_per-app-typography.md: five engines, five jobs, one ceiling

_Snapshot: 2026-08-28. Status: **plan, nothing built, nothing measured beyond the survey
below.** Subjects, prospective: `modules/features/desktop/fonts.nix`,
`modules/features/notes/obsidian.nix`, `modules/features/comms/thunderbird.nix`,
`modules/features/browsers/brave.nix`, `modules/features/desktop/qt.nix`._

_This document succeeds `2026-08-15_font-improvements.md`, which is closed. That one asked
"what does the browser actually get" and answered it by fixing family selection. This one
asks the question that came out of it: **the terminal now renders the way it should and
nothing else moved with it — why, and what is the per-surface fix.** Nothing here reopens a
decision that document settled; where it touches one, it says so and defers._

## The finding this whole plan rests on

macOS has one text engine. CoreText rasterises for Safari, Mail, Notes and Terminal alike:
one rasteriser, one fallback table, one gamma-corrected compositing path. A setting changes
every application at once because there is only one place a setting can be applied.

This machine has five, and each reads a different subset of the configuration:

| surface | engine | reads fontconfig families | reads fontconfig rasterisation | reads `FREETYPE_PROPERTIES` |
| --- | --- | --- | --- | --- |
| Ghostty | own FreeType calls | no, names its family | partly, own load flags | **yes** — the only surface the curve reaches |
| Brave, Obsidian, 4 other Electron apps | Blink / Skia / **Fontations** | yes | yes (`GetFontRenderParams`) | **no, permanently** |
| Thunderbird | Gecko / FreeType | yes | yes | **unmeasured, and the best open question here** |
| bar + 5 Quickshell apps | Qt Quick | yes | no (measured) | no (measured) |
| Dolphin, Ark, Filelight | Qt Widgets | yes | unmeasured | unmeasured |

Family selection is the one column that reaches everything, which is exactly why the
predecessor document succeeded: it worked entirely in that column. Everything left is in
the other three, and none of them is system-wide.

**Chromium is out of reach for stem darkening for good.** It moved from FreeType to
Fontations in 133, Skrifa has no stem-darkening support, and 139 removed the FreeType
fallback flag. This was recorded in the predecessor as a measured zero with no explanation
and then explained. It is a ceiling, not a misconfiguration, and it should stop anyone
going looking for the missing browser effect a third time.

## What is settled and is not reopened

- **Family aliasing** — the ten UI families and five monospace families point at Inter and
  JetBrainsMono. Verified against generated fontconfig, graded continuously by the Device
  Manager Typography page.
- **Stem darkening ON with `500,400,1000,375,2000,375,3000,0`** — +11.3% ink on Ghostty.
  The toggle without a curve is worth nothing and an assertion enforces the pair.
- **Subpixel CLOSED, decided against** — reaches only Chromium, puts real colour into edges
  the niri sRGB CTM then transforms, and the fringes survive into screenshots and the
  Sunshine stream. Reopen only if the panel changes. **Item 1 below is the one thing in
  this plan that could reopen it, and it does not propose to.**
- **`gtk.font = Inter 10`** — declared, and GTK honours neither rendering toggle.

## 1. Hinting is undeclared, and it is the only lever that reaches both the browser and the terminal

Measured today: `hintstyle: 1` (`hintslight`), `antialias: True`, `rgba: 5` (none),
`autohint: False`. **None of it is declared in this repo.** `fonts.nix` sets no hinting
option, so the machine is running the NixOS default and is right by accident — the same
shape as the `gtk.font` gap the predecessor's item 5 closed.

Hinting matters more than its absence from that document suggests, for one reason: **it is
read by Chromium.** Blink builds `gfx::FontRenderParams` from fontconfig, which is why
`FONTCONFIG_FILE` moved Chromium's rendering dramatically in the same harness where
`FREETYPE_PROPERTIES` moved it by zero pixels. Hinting is therefore the closest thing to a
system-wide rasterisation lever that exists on this machine, and it is the one lever the
predecessor never listed.

**macOS's own answer is no hinting at all.** Its rasteriser does no grid-fitting. `hintnone`
is the setting that matches it and it has never been tried here.

**But it cannot be tried alone, and this is the trap.** `hintslight` is what routes the
installed TrueType faces through FreeType's auto-hinter — measured, not assumed, and
recorded in `fonts.nix`. The auto-hinter is the module the shipped darkening curve is set
on. So `hintnone` takes the autofitter out of the path entirely and **silently disables the
one rasterisation setting this machine already has working**, with no error and no warning:
the curve stays declared, the assertion stays satisfied, `FREETYPE_PROPERTIES` stays in the
environment, and +11.3% of ink quietly leaves the terminal.

The two must be measured as a pair, four ways, not two:

| | darkening on | darkening off |
| --- | --- | --- |
| `hintslight` | shipped state | the 2026-08-27 A/B baseline |
| `hintnone` | expected: identical to hintnone/off | the macOS-shaped configuration |

`subsystems/typography/tools/stem-darkening-ab.sh` already opens two Ghostty windows at one
instant under opposing `FREETYPE_PROPERTIES`, and already captures one window twice at a
locked geometry for a number. It needs a second axis to drive `FONTCONFIG_FILE` alongside.
Chromium must be in this measurement too — it is the surface that stands to gain, and it is
the surface the existing harness has never had a reason to drive.

Whatever the result, **declare the outcome** rather than leaving the default in place.

## 2. Inter Display is installed and nothing on this machine asks for it

`pkgs.inter` 4.1 ships an optical-size split: `Inter.ttc` carries the families **`Inter`**
and **`Inter Display`**, and `InterVariable.ttf` carries `Inter Variable` (which this
fontconfig reports as `variable: False`, unexplained and worth a look). All ten UI aliases
point at plain `Inter`, the cut drawn for text sizes. `fc-match Inter` lands on `Inter.ttc`
and confirms it.

That split is the same one macOS runs as **SF Pro Text and SF Pro Display**, switching at
20pt. It is a real and specific part of the look this subsystem is chasing, and this
machine is currently drawing every heading, every title and every large number in the cut
optimised for body text.

Two possible shapes, and which is right is the thing to determine:

- **A size-conditional fontconfig rule** (`<test name="size" compare="more">`) so the split
  happens once, below every surface. Whether Chromium and Qt Quick pass a size into family
  matching — or resolve the family once and scale it — is unmeasured, and this rule is
  worthless on any surface that does not.
- **Per-surface CSS**, which certainly works in Obsidian and Thunderbird and reaches
  nothing else.

Measure the first before writing the second. If fontconfig-level optical sizing works, it
is the rare change in this subsystem that lands everywhere at once.

## 3. Thunderbird: two levers already wired, neither used for text, and the plan's best open question

The module has more reach here than any other and spends none of it on type.

- **`programs.thunderbird.settings`** reaches Gecko prefs: `font.name.sans-serif.x-western`,
  `font.size.variable.x-western`, the `font.name-list.*` fallback chains. This is precisely
  what the predecessor's item 5 proposed for Firefox and marked VOID when Firefox was
  removed. **The proposal was not void, the application was.** It transfers to Thunderbird
  unchanged and should be picked up rather than rewritten.
- **CSS injection into the 3pane document**, already built and already load-bearing for the
  pane-width policy. The same injection carries type with no new mechanism.

And the question worth answering first: **Gecko still rasterises through system FreeType.**
Unlike Chromium it has not moved to Fontations. If it honours `FREETYPE_PROPERTIES`, it is
the first surface besides Ghostty that the shipped darkening curve already reaches — the
setting would be doing work nobody has noticed for as long as it has been on. If it does
not, that is worth knowing before any effort is spent on the assumption.

This is cheap, it is a yes/no, and it changes what the rest of this item is for. Do it
first. The measurement is the existing harness pointed at Thunderbird with identical
content on both sides — *identical content* being the correction the predecessor had to
make when a titlebar reading "OFF" versus "ON" produced a confident wrong answer.

## 4. Obsidian is unmanaged, and it is the most controllable surface on the machine

`modules/features/notes/obsidian.nix` installs the package and does nothing else. Its
comment states the policy deliberately: *vault config stays user-managed*. Changing that is
a policy decision to take on purpose, not a drive-by, and this item should not proceed
until it is taken.

If it is taken, Obsidian is Electron and the entire interface is CSS this machine owns:
`.obsidian/appearance.json` (`interfaceFontFamily`, `textFontFamily`,
`monospaceFontFamily`, `baseFontSize`) and `.obsidian/snippets/*.css`. Levers that are real
in Blink on Linux: family — including `Inter Display` from item 2 for headings — size,
line-height, letter-spacing, `font-feature-settings`, `font-variant-numeric`.

**One lever expected to be a no-op: `-webkit-font-smoothing`.** Blink implements it on macOS
only; on Linux the rendering parameters come from fontconfig. Every Linux Obsidian
theme on the internet sets it anyway. **Measure it rather than believing this paragraph** —
the predecessor got the reach of a rendering setting wrong twice by reasoning about it, and
recorded that as its lesson.

## 5. Qt: one family undeclared, one surface still unmeasured

`qt.nix` sets `QT_QPA_PLATFORMTHEME=kde` and writes `font=Inter,11,...` into kdeglobals
`[General]`, which is documented as reaching Dolphin, Ark and Filelight. The bar and the
five Quickshell apps take `Qt.application.font.family`, and **whether that resolves through
kdeglobals or through the sans-serif generic is unmeasured.** Both currently land on Inter,
so this is a declaration gap rather than a visible defect — again the `gtk.font` shape. One
`FontMetrics` readout in one app closes it.

The monospace generic already resolves to JetBrainsMono in Qt Quick, measured. Neither
rendering toggle reaches Qt Quick, measured (345px against a 102px noise floor).

**Dolphin remains the only surface unmeasured for either toggle**, carried over untouched.
Qt Widgets is a different text path from Qt Quick and the Qt Quick result does not transfer
to it. Cheap to close with the existing harness; worth closing so the engine table above
has no blank cells.

## 6. Nobody has audited which surfaces actually render at 1.5

DP-3 runs `scale 1.5`. A Wayland client that does not implement `wp_fractional_scale_v1`
renders at an integer scale and is resampled by the compositor. That is a blur no font
setting can fix, it is invisible unless specifically looked for, and it would be mistaken
for exactly the rasterisation problem this subsystem keeps chasing.

X11 clients are covered by a separate mechanism already recorded in
`subsystems/device-management/2026-08-19_display-scaling.md`: xwayland-satellite publishes
one global `Xft/DPI` derived from the smallest scale across all outputs, and clients scale
their fonts as vectors from it. That path is fine and is not in question.

Obsidian was checked on 2026-08-27 and **is a native Wayland client** — `libwayland-egl`
mapped, `wayland-cursor` memfds present — despite being launched with no ozone flags at all.
Four other Electron wrappers in this repo (`_claude-desktop-package.nix`, `grok-bot.nix`,
`bitwarden.nix`, `tradingview.nix`) each force `--ozone-platform=wayland` and each carries a
comment saying `auto` picked X11 when tested. Either Electron 41 changed its default or
those comments are stale. **Resolve it in one direction**: the inconsistency is the defect,
not either setting.

Audit is per surface, and the answer per surface is a fact, not a preference.

## The ceiling: pixels per millimetre, which configuration cannot buy

DP-3 is 3840x2160 across a 600mm-wide panel: **163 PPI**. A Retina panel is 218–254.

**Output scale does not change this and is not a fidelity control.** Scale sets how many
device pixels one logical point occupies. Raising DP-3 to 2.0 draws text 33% physically
larger using 33% more device pixels, at unchanged pixels-per-millimetre; drop the point size
to restore the physical size and every glyph lands on exactly the pixels it had at 1.5.
Bigger text rendered with more pixels is a legitimate thing to want, and it costs desktop
area — 1920x1080 logical on a 27" panel. It is not "matching the Mac".

Every item above is worth doing on its own terms. **None of them closes a 55-to-90 PPI gap,
and the gap is a panel purchase.** This section exists so that this document does not
quietly become a search for the setting that substitutes for one.

## Risks

- **R1. `hintnone` disabling stem darkening in silence** — the whole of item 1's trap. The
  configuration stays valid and the effect leaves. Never measure the two independently.
- **R2. Reasoning about reach instead of measuring it** — this subsystem's recorded failure
  mode, three times over: subpixel's reach was got wrong twice, and GTK's stem-darkening
  answer was got wrong once by an A/B whose two sides had different text. Every claim in
  items 1–6 marked *unmeasured* is a hypothesis and must be labelled as one until it is not.
- **R3. Colour measurement collision** — anything that puts colour into glyph edges is
  transformed by the niri sRGB CTM and cannot be switched during a run in
  `subsystems/color-management/`. This applies to subpixel, which stays closed. It does not
  apply to hinting or family selection, which change coverage and shape rather than hue.
- **R4. Vault config policy** — item 4 reverses a stated decision in `obsidian.nix`. Take
  that decision explicitly or leave the item unstarted; do not let it happen as a side
  effect of wanting nicer headings.
- **R5. Per-surface configuration goes stale silently.** The Device Manager Typography page
  grades fontconfig aliases and nothing else. Every per-app setting added by items 3, 4 and
  5 lands outside anything that watches it. Either extend the page or accept the drift
  knowingly.

## Decisions

- **D1. Per-surface is the shape of the work.** There is no system-wide lever to find and
  the search for one is closed. Item 1 is the single partial exception and reaches two
  surfaces, not five.
- **D2. Item 1 and item 3's first question come before everything else** — both are
  yes/no measurements that change what the remaining items are for.
- **D3. Subpixel stays closed.** Item 1 measures hinting, not `rgba`. If the hinting result
  makes subpixel worth reopening, that is a separate decision against the reasons already
  recorded, and it needs a gap in the colour programme.
- **D4. Undeclared-but-correct is a defect.** Hinting (item 1) and the Qt Quick UI family
  (item 5) are both right by accident. Declare them whatever the measurement says.
- **D5. The PPI ceiling is stated once, here, and not chased.**

## Order

1. **Item 3's first question** — does Gecko honour `FREETYPE_PROPERTIES`? One measurement,
   changes the size of item 3.
2. **Item 1** — extend the A/B harness to a second axis, run the four-way, include Chromium.
   The largest possible result in this document.
3. **Item 5's two closures** — the Qt Quick family readout and the Dolphin measurement.
   Cheap, and they finish the engine table.
4. **Item 2** — does size-conditional fontconfig reach Chromium and Qt Quick? Determines
   whether optical sizing is one rule or several.
5. **Item 6** — the fractional-scale audit, and resolve the Electron ozone-flag
   inconsistency in one direction.
6. **Item 3's remainder and item 4** — the two per-app surfaces, once the shared questions
   above have answers to spend.
