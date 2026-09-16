# 2026-08-22_thunderbird-client.md: the declarative mail and calendar client

_Snapshot: 2026-08-22. Status: **BUILT, SWITCHED, LIVE, VERIFIED.** Both wrapper cfg
blocks are in the running Thunderbird 153.0.1, the startup log carries the receipt for
the pane geometry and the calendar keys, and the layout is confirmed on screen at the
tiled width and at full screen on the LG. Subject: `comms/thunderbird.nix`,
`comms/fastmail.nix`._

## Why this is one subsystem, and why it is called `communications`

Mail, calendars, and contacts for six identities, consolidated into one FOSS client.
Thunderbird was chosen as the consolidation point over per-provider web apps and over
Morgen (closed, subscription); agentic access to the same mailboxes rides Claude's
connectors and Fastmail's MCP rather than anything in the client, so nothing here
depends on it. The code lives in `modules/features/comms/`; the record uses the full
word, like `device-management` and `window-management` beside it.

The subsystem is currently two modules. `thunderbird.nix` is the client: account
structure, pane geometry, calendar surface. `fastmail.nix` is a Brave `--app` window
(Chrome's until Chrome was removed on 2026-08-25) for the Fastmail web app, kept because
alias-heavy send-from is the one thing the native surface does better than Thunderbird
identities, and chosen over
`pkgs.fastmail-desktop` because Fastmail's CDN serves only the current release, which
made every rebuild hostage to their release cadence. Thunderbird owns `mailto:`.

## What Nix owns and what the profile owns

| Piece | Owner | Consequence |
|---|---|---|
| Account structure: 6 mail accounts, the calendars, the address books, folder-pane order, inbox labels | Nix, via HM `accounts.*` | a reinstall reproduces all of it |
| Secrets: OAuth tokens, app passwords (iCloud, Fastmail DAV) | profile only, prompted in-app | a reinstall means re-authing every account once |
| Pane geometry (the 3pane grid) | wrapper cfg stylesheet | splitter drags do nothing, deliberately; change the two dials |
| Declared xulstore keys (calendar toolbar, Find Events pane, filter range) | wrapper cfg, asserted every start | in-app changes to these exact keys revert next start |
| Everything else in `xulstore.json`, plus `prefs.js` | app-managed, persists | window geometry, tree columns, message-header layout all stick |

`profiles.ini` and `user.js` are store symlinks; `prefs.js` and `xulstore.json` are
live files Thunderbird rewrites. Renaming an account attribute in Nix mints a whole new
account (HM derives the id as sha256 of the name): fresh OAuth, full re-download. That
is why the attribute names stay as slugs forever and display labels go through the
`mail.server.server_<id>.name` pref instead.

## The pane war: five attempts to one working lever

The goal from the start (62ae5b9): the message list is the grid's `1fr` track, so on a
wide window it absorbs every spare pixel while the folder pane truncates. Five attempts,
each closing one wrong door:

1. **userChrome.css variable override** (62ae5b9) — silently dead: user profile
   stylesheets never reach the `about:3pane` document.
2. **Seed pixel widths through the XUL store** (99400f7) — the right owner
   (`PaneLayout` restores `folderPaneBox` / `messagepaneboxwrapper` widths from there)
   but Thunderbird rewrites `xulstore.json` on exit, so Nix can only seed keys while
   Thunderbird is closed, never own the file.
3. **Re-tune the pixels for the tiled width** (01959f9) — exposed the real limit:
   the store accepts only pixels, correct at exactly one window width. A 1100px reading
   pane saved on the LG crushed the list in a 1256px niri column. This was the
   small-to-big swing.
4. **userContent.css percentages** (3cc4ddf) — dead like userChrome, verified.
5. **AutoConfig stylesheet injection** (1d19081, 9b09478) — the working channel.
   `extraAutoConfig` turns the AutoConfig sandbox off, `extraPrefs` appends startup JS
   to the wrapper's `mozilla.cfg` that registers one rule through `nsIStyleSheetService`
   as agent and user sheet. In the cascade its `!important` outranks the inline widths
   PaneLayout restores. The instrumentation added here proved the mechanism live.

With the mechanism proven, the last bug was policy (aeedfbb): the injected clamps
capped the folder and reading panes, which sent the entire surplus to the `1fr` list,
about 1900px at full screen. Facts from the installed `omni.ja` (`about3Pane.xhtml`,
`about3Pane.css`, `pane-splitter.js`, `pane-layout.mjs`), not guessed: `<body>` itself
is the grid (`is="pane-layout"`), the splitters write their widths as inline CSS
variables on `<body>`, and collapsing a pane sets that variable to `0px` plus a
`.collapsed-by-splitter` class. So the sheet now re-plumbs the vertical-layout grid
template itself:

| Track | Dial | Value |
|---|---|---|
| folder pane (account tray) | `folderPaneWidth` | `clamp(14rem, 16%, 19rem)` |
| message list (inbox column) | `messageListWidth` | `clamp(24rem, 30%, 38rem)` |
| reading pane | none | the remainder, like every mail client |

Two guards keep stock behavior reachable: each rule skips itself via `:has()` while its
pane carries `.collapsed-by-splitter`, so hiding panes (F8, View > Layout) still works,
and the template excludes `body.account-central`, which swaps in its own grid. One
calibration note: `about:3pane` resolves `rem` against its UI font, not 16px (measured:
at a 1212px body both percentage legs were active, so `14rem` is under 194px there).
The rem floors bite later than a browser-tab mental model suggests.

## The asserted xulstore keys (the calendar surface)

A second, independent cfg block (18134d3) re-asserts declared `xulstore.json` entries at
`final-ui-startup`, the last topic before the main window builds its document and
applies persisted attributes. It is idempotent (`hasValue` + equality guard, so a
matching profile logs `already declared` and writes nothing) and covers:

- the unified toolbar's calendar space: search bar and Find Events toggle centred
  between spacers, other spaces untouched;
- the Find Events (unifinder) pane visible, four keys that Thunderbird's own toggle
  writes together;
- the search range dropdown at `all` instead of the stock P7D, which is why a search
  past next week used to come back empty.

`"-moz-missing\n"` is Thunderbird's own sentinel for "attribute absent", and since XUL
booleans are absent-means-off, that is how a pane is declared visible. The trade-off is
stated in the module and repeated here: in-app changes to these exact keys revert on
the next start; change them in Nix. Every other xulstore key persists normally.

## Ops

- **Change a dial or key:** edit `comms/thunderbird.nix`, `sudo nixos-rebuild switch
  --flake ~/nixos#nixos-scepter`, restart Thunderbird. The cfg is read once at startup.
- **Verify:** `cat $(dirname $(mktemp -u))/thunderbird-pane-autoconfig.log`, normally
  `/tmp`. _Amended 2026-09-04: Thunderbird runs through the application door since
  2026-08-29 (`my.apps.thunderbird`), which gives it a private `/tmp` at
  `$XDG_RUNTIME_DIR/confined-tmp-thunderbird`, so look there from outside the sandbox. On
  2026-09-04 neither location held the log while Thunderbird was running; whether the
  receipt still lands under the door is unverified._ Three line kinds: `cfg ran` (both
  sheets registered), `xulstore:` (wrote which keys, or already declared), and `diag:`
  with `gridCols=` giving the five real track widths (folder, splitter, list, splitter,
  reading). Script errors surface in
  the Error Console (Ctrl+Shift+J).
- **iCloud shard rot:** the calendar and contacts URLs carry per-shard hosts
  (`p42-caldav`, `p127-contacts`) tied to the numeric account id. Apple can move the
  account; when those 404, re-read the URLs from a freshly connected profile.
- **New-mail notifications are off** at the only two prefs Linux reads
  (`mail.biff.show_alert`, `mail.biff.play_sound`); the desktop notification path
  belongs to `subsystems/notifications/`.
- **Calendar reminders are on**: `calendar.notifications.times = "-PT15M"` in
  `thunderbird.nix`, one alert fifteen minutes before an event, delivered through the
  same notification path.

## Verified

Checked live on 2026-08-22, after the switch and a Thunderbird restart:

- The wrapper on PATH is `thunderbird-153.0.1` with both cfg blocks present in its
  `mozilla.cfg` (seven `xulSet` calls, one sheet registration).
- The log shows `cfg ran: agent=true user=true`, `xulstore: wrote` the four unifinder
  keys on first run, and `diag: ... gridCols=193.917px 1px 363.6px 1px 652.483px
  bodyWidth=1212`, which is exactly 16% and 30%: the dials applied, the percentage legs
  were active at the tiled width, and the reading pane took the remainder.
- On screen: the list no longer swings between a strip in a niri column and most of the
  LG at full screen.

## Open

**Reading-pane width at full screen.** The reading pane absorbs the window by design,
about 2000px on the LG. If wide message rendering starts to grate, the next dial is a
max-width on the message content, a different lever from the grid and not built.

**Only the vertical layout is re-plumbed.** Classic and wide keep their stock templates;
the folder dial applies everywhere, the list dial only where the list is a column.

**Fastmail as an eighth account.** The module header sketches it: one more
`accounts.email.accounts` entry with `flavor = "fastmail.com"`. The Brave app window
covers alias-heavy sending today, so this waits until it earns its keep.

**The startup log is unconditional.** Two appends per start into the temp dir. Harmless
and currently the only receipt; gate it behind a debug pref if it ever bothers.

**Theming.** Catppuccin was tried and reverted; stock look is a decision. The policy
`force_installed` pattern in git history is the working door if an add-on is ever
wanted again.
