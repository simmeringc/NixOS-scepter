# 2026-08-26_typography-page.md: text as a device surface

_Snapshot: 2026-08-26. Status: SHIPPED. Subject: `modules/features/desktop/device-manager/`
(the `typography` collector, `TypographyPage.qml`, the Store section and its health case),
with a field added to the `outputs` collector. The rendering settings it reports on are
declared in `modules/features/desktop/fonts.nix` and reasoned about in
`subsystems/typography/2026-08-15_font-improvements.md`. Amended 2026-09-04: the QML is
`system-settings/app/devices/TypographyPage.qml` and `DeviceStore.qml`, the Devices section
of System Settings since 2026-08-29; `device-manager/` holds the CLI only._

## Why text belongs in a device manager at all

Every other surface in this app answers "what is this peripheral doing, and is it what the
configuration says". Text turned out to be the same question with no place to ask it.

Two failures motivated the page, and the thing they share is that neither announces itself.

**Substitution moves under you.** Fontconfig resolves a requested family through a global
ordering, and installing one font for coverage silently changes what *unrelated* names fall
back to. That is not hypothetical here: installing `noto-fonts` for codepoint coverage is
what moved `Cantarell` onto an Arabic UI face, and nothing reported it. The typography
record's own risk list says to re-run an `fc-match` sweep after any change to `fonts.nix`.
That sweep was a thing a person had to remember to type. Now it is a card.

**Rasterisation lags the configuration.** Fontconfig is read by each app at start, and
`FREETYPE_PROPERTIES` is read by FreeType once at library init from the environment the app
was launched with. So a rebuild changes what the machine is configured to do while the
running session keeps drawing text the old way, with no error anywhere. The state is
"correct configuration, stale session", and the repair is a logout, which is exactly the
kind of thing a person does not guess.

## What the page reports

Four cards, in the Video group between Color and Streaming (how it is arranged, how bright,
how correct, how text is drawn, who else is watching), plus a rollup card on the Overview.

The Overview card is not optional. That page states one rule for itself, that a card appears
where its page appears in the nav and carries the same dot, with exactly one documented
exception: Brightness, whose read is real I2C that must not fire on the page that opens by
default. Typography has no such excuse, because its section is read once at app start and is
already in the snapshot. Leaving it off would also have broken the promise the health help
makes about the wordmark dot: typography is in the rollup, so it can turn that dot amber, and
the Overview is where you go to find out why. It carries the rendering summary, the
substitution count, and a "log out and back in" row that appears only on drift.

- **Rasterisation** — antialiasing and its subpixel order, hinting style, LCD filter, stem
  darkening, and the primary's pixel density. Everything is read from the live system, never
  from the Nix source, because the two disagreeing is the whole point.
- **Substitution** — everything this configuration places, checked against what `fc-match`
  hands over now. Graded: green when the rule wins, amber when a name this machine claims
  to place lands somewhere else.
- **Undeclared families** — the names this configuration says nothing about, whose
  resolution is still worth seeing. Deliberately ungraded (see the decision below).
- **About** — why there are no switches here.

_Amended 2026-08-27: `stemDarkening.curve` was added to `fonts.nix` and this page needed no
change to cover it. The drift check compares the whole declared `FREETYPE_PROPERTIES` string
against the session's, so a curve added to that string is compared for free — and it earned
its keep the same day, reporting drift for a session that started before the curve existed
while every other check stayed green. Also settled elsewhere and worth knowing when reading
the rendering card: the stem-darkening toggle on its own measures as no change at all, the
curve carries the whole effect, and the only surface that honours either is Ghostty (Chromium,
Qt Quick and GTK were each measured and none does)._

## Decisions

- **D1. Read-only, and no disabled controls.** Both rasterisation toggles are NixOS options
  applied by a rebuild, and stem darkening needs a relogin on top. A switch on the page
  could only lie about that, and a greyed-out switch is furniture. The page reports whether
  the machine is doing what it was told, which is the part a config file cannot answer.
- **D2. The checked list is parsed from the generated fontconfig files, not written out
  again.** A family added to `fonts.nix` is checked here with no edit, and there is no second
  copy of the list to fall out of date. If the shape ever changes, the parse yields nothing
  and the card grades grey, not green.

  **Both placing artifacts are read, not just one.** `local.conf` carries the per-family
  aliases; `52-nixos-default-fonts.conf` carries the generics. The first version read only
  the first, which left `sans-serif`, `serif`, `monospace` and `emoji` sitting in the
  *ungraded* card — the four families most exposed to the exact failure this page exists to
  catch. A generic is nothing but a fallback, and Cantarell moved precisely because
  installing a font for coverage reordered a fallback. They differ in spelling: `local.conf`
  puts a whole `<prefer>` on one line, the generics file spreads it over several with more
  than one candidate. The parser tracks whether it is inside `<prefer>` rather than matching
  a one-line shape, and its rule order is load-bearing — `<prefer>` must open before
  `<family>` reads it and close after, or the one-line form loses its target.
- **D3. Known-poor resolutions are shown but not graded.** `Cantarell`, `Menlo`, `Monaco`
  and `Georgia` all land somewhere worse than they should, and those are open items in the
  typography record rather than breakage. Grading them would pin the sidebar amber for work
  that is queued, and a dot that is always amber teaches you to stop reading it.

  The card is headed "Undeclared families" rather than "Unplaced", because `Arial` is in the
  list and its resolution to Liberation Sans is a deliberate decision, not a gap: the two are
  metric-compatible, so a page measuring against Arial's metrics still lays out right. It has
  an alias, just fontconfig's own rather than this configuration's. The earlier headings read
  as an accusation about a row that is correct. The help text carries the distinction.
- **D4. Live is read from the compositor's environment, not from the CLI's own.** The CLI
  inherits whatever launched it, which could be a stale terminal and would then report drift
  that no GUI app has. niri is started by the login session and every app spawned from the
  session inherits its environment, so the compositor's `environ` is the honest answer to
  "what would a program started right now get".

  **Finding the compositor needs more than `pgrep -x niri`, and this is a bug rather than a
  tolerable race.** Every `niri msg` invocation is the same binary under the same process
  name, and this desktop keeps *long-lived* ones: two `niri msg --json event-stream`
  followers were up for over an hour when this was checked. Taking the first pgrep line
  happens to land on the compositor today only because it has the lowest pid, and a follower's
  environment is whatever spawned it, not the session's. The collector therefore skips any
  process whose `argv[1]` is `msg`.
- **D4a. A probe that comes back empty reports null, not false.** `fc-match` failing after
  the presence check would otherwise map an empty antialias value to `false` and the page
  would state "antialiasing: off" as a fact when the truth is that nothing answered. The
  collector sends `rendering: null` instead and the page says "unknown", which is the same
  never-a-false-green rule every other surface here follows. Note that the CLI is a
  `writeShellApplication` with fontconfig pinned into its PATH, so this branch is close to
  unreachable in practice and was verified by exercising the jq directly rather than in situ.
- **D5. Read once at app start, then on page open.** About twenty `fc-match` execs, ~140 ms.
  Off the poll path not because it is slow but because nothing it reads can move inside a
  session: both sources are `/etc` and a process environment, and changing either needs a
  rebuild plus a relogin, which ends the app. Reading at start is what lets the sidebar dot
  mean something before the page has ever been opened.
- **D6. `physical` joined the outputs collector.** Density needs millimetres alongside the
  mode, and niri already reports `physical_size` in the JSON that collector parses. Null for
  a sink that declares none (a dummy plug, a forced connector), in which case the row is
  absent rather than showing a fabricated number.

## Verification

- `device-manager typography --json` against the live machine reproduces the typography
  record's tables exactly: nine aliases all resolving to Inter, `Cantarell` on Noto Sans
  Arabic UI, `Menlo` and `Monaco` on Inter, `Georgia` and `serif` on DejaVu Serif.
- The `--` guard on `fc-match` was added after `-apple-system` was found to be parsed as an
  option, which silently dropped the first row of the sweep.
- The trailing newline in the `fc-match -f` format is required: without it `read` returns
  non-zero at EOF and `set -e` takes the collector down.
- `overview --json` does not carry the section; `--typography` and `--only typography` both
  do. `shellcheck` clean, which the `writeShellApplication` build enforces anyway.
- `qmllint` clean on `TypographyPage.qml` with the `qs` module resolvable. `Store.qml` (now `DeviceStore.qml`) carries
  the same nine unqualified-access warnings before and after, so nothing was added to it.
- **The app was rendered and looked at, which is the only check that found anything.** Run in
  a nested headless compositor so nothing touches the real session:

  ```sh
  WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 cage -- sh -c \
    'PATH=<built device-manager>/bin:$PATH qs -p <app dir> & sleep 12; grim out.png; kill %1'
  ```

  _Amended 2026-09-04: `<app dir>` is the System Settings app directory
  (`system-settings/app/`) now, which hosts the Devices pages._

  `qs -p` runs a config by path, so it registers under no config name and cannot collide with
  a running Device Manager. Copying the app dir first and editing `Nav.qml`'s default lets a
  specific page be rendered without any input device.

  This caught three runtime faults that `qmllint`, `qmlformat` and `nix flake check` all pass
  clean. Two were `visible:` bound to a value that is `undefined` until the first read lands,
  which QML refuses to assign to a bool, so the row silently never appears. The third was
  subtler and is worth remembering: `rasterKnown` and `raster` were two bindings derived from
  one source, and a row combining them could be evaluated in the frame where one had updated
  and the other had not, handing QML an `undefined` where it wanted a string. Every value row
  now reads one property. **A QML page that passes every static check has not been checked.**
- The compositor-selection loop was run against the live process table: it picks the
  `--session` process and rejects both live `niri msg` followers.
- The `rendering: null` branch and the `DEFAULT`/`OVERRIDE` parse were exercised directly.
  Attempting to test them through the CLI does not work and is worth knowing: a
  `writeShellApplication` prepends its `runtimeInputs` to PATH, so neither a shadowing fake
  binary nor an emptied PATH reaches the script.

## Known rough edge

The QML is a live out-of-store symlink and the CLI is store-built. Between a `git pull` and
a `nixos-rebuild switch` the page therefore exists against a CLI that has no `typography`
section to give it. It says so rather than saying "Reading" forever, which is why the Store
tracks that the read happened separately from what it returned.
