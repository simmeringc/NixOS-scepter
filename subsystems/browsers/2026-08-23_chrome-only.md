# 2026-08-23_chrome-only.md: one browser, and which layer decides that

_Snapshot: 2026-08-23. Status: **ONE BROWSER AGAIN, and it is Brave. The decision recorded
here was reversed the same day, then re-reached on 2026-08-25 from the other side: Brave took
the default, and Chrome was uninstalled and `browsers/chrome.nix` deleted once the memory
comparison it was being kept for was finally run.** Firefox is still gone and everything
recorded here about its removal is still accurate. Subject: `browsers/brave.nix`,
`desktop/mime.nix`, `desktop/niri/config.kdl`._

## Chrome is gone, 2026-08-25

It was kept for exactly one reason — the memory comparison Brave was adopted to run. That
comparison happened (`2026-08-25_brave-memory-measured.md`) and nothing in it needed a second
browser: Brave is the same Chromium build, so every engine-level finding transferred without
re-testing, and the useful measurements were all of the live 105-tab session rather than of
one browser against the other.

So the *Why one browser* argument below is live again, and this time it was reached by
subtraction rather than by decision. The 941 MB Chrome profile at `~/.config/google-chrome`
is orphaned data, not config — nothing in the repo names it and removing it is a `rm`
whenever it is wanted.

## Reversed, same day

The conclusion below — that this machine should run exactly one browser — lasted a matter
of hours. On the evening of 2026-08-23 Brave was taken up as a second browser, deliberately,
with the daily cost described in *Why one browser* accepted rather than disputed.

What that does and does not invalidate:

- **Dead:** the *Why one browser* argument, and only that.
- **Live, and now more so:** *The three layers that answer "what is the default browser"*.
  With one browser the question barely arises; with two it is the mechanism that decides
  which of them opens a link, and it records the trap that editing `mime.nix` does not
  change the default on an account whose user file already names one.
- **Live:** everything about where Firefox's data lived, what its removal touched, and the
  policies that removal dropped on the floor. Those are a record of what happened and three
  of them are still open items.

Adding Brave does not reopen the WebHID question. Brave is Chromium — 1.93.129 is
Chromium 151.0.7922.71 against Chrome's 151.0.7922.75 — so it implements WebHID too, and
the argument that picked Chrome over Firefox does not distinguish the two.

Chrome's memory behaviour, which is the reason Brave is being tried at all, is recorded in
`2026-08-23_chrome-memory-management.md`. Its findings apply to Brave unchanged, for the
same reason: same engine build.

## Brave took the default

2026-08-25. Brave holds the twelve web types at both layers and `Mod+Shift+Return`. The pin
in `mime.nix` was rewritten and the live user file was set with `xdg-settings set
default-web-browser brave-browser.desktop` plus `xdg-mime default` over the twelve, because
the user file wins and the Nix half only decides where a fresh account lands — the trap this
file records in *The three layers*.

Two matchers travel with the browser rather than with the pin, and both were missed until
this switch made them visible. `input/mac-keys.nix` scoped its Cmd+[ / Cmd+] job to app-id
`google-chrome` alone, so in Brave the chord would have fallen through to niri as
consume-or-expel. `base/earlyoom.nix` had no `brave` in its prefer regex, so the largest
process on the machine would have been one earlyoom spared. Anything that matches a browser
by name or app-id is this same class of thing, and the remaining ones are listed below.

## The app windows moved the same day

Also 2026-08-25. Both `--app` windows are Brave's now: Fastmail (`comms/fastmail.nix`) and
the WebHID configurator pages (`input/web-configurators.nix`). WebHID is why Chrome was
installed in the first place and it stops being a reason here — Brave is the same Chromium
151 build, and the binary carries `DefaultWebHidGuardSetting` and
`WebHidAllowAllDevicesForUrls` like any Chromium. The hidraw `uaccess` rules in
`web-configurators.nix` never named a browser, so they needed no change.

**The browser's own name is inside the app-id**, which is the part worth remembering.
Measured on a live Brave `--app` window, 2026-08-25:

```
brave-app.fastmail.com__-Default        # Brave
chrome-app.fastmail.com__-Default       # Chrome, same URL, same profile dir
```

So `<browser>-` + host + `__` + path + `-` + profile dir, and moving one window between two
Chromium browsers is a string edit in three places, not one: the `StartupWMClass` in
`fastmail.nix`, the `focus-app` argument in `config.kdl`, and the example in
`notification-jump/`. `--class=fastmail` is in the argv of both and names neither; it sets
the X11 `WM_CLASS` and nothing else. The configurator pages need none of this, because
nothing matches those windows by app-id.

~~**Chrome stays installed**, now for nothing in this repo — no module names it. Two things
outside the config hold it: the browser-side extensions still live in Chrome's profile
(Brave's has one, Bitwarden, force-installed by policy; Chrome's has nine, including the
Claude Code browser extension whose native-messaging host is already registered for Brave),
and the memory comparison Brave was added for has never been run. Uninstalling is a decision
waiting on those two, not on a port.~~ Struck: both closed later the same day and Chrome was
uninstalled (*Chrome is gone*, above).

## Why one browser

Two browsers were here for one reason: WebHID. Firefox does not implement the API and has
no plan to, and the peripherals on this machine are configured through vendor web pages
that need it (`input/web-configurators.nix`; the NuPhy keyboard configurator at nuphy.io is
the case that forced the second browser to exist at all). Chrome was installed as the
WebHID sidecar and Firefox stayed the daily driver.

The cost of that arrangement is paid every day and the benefit is collected about twice a
year. Two profiles, two extension stores, two sets of permissions, two places a password
autofills, two things to configure whenever a default changes. On 2026-08-23 the sidecar
became the browser and Firefox was removed.

Nothing about the WebHID argument changed. It simply stopped being an argument for keeping
a second browser and became the argument for which one survives.

## The three layers that answer "what is the default browser"

This is worth writing down because only one of the three is what people mean, and it is not
the one that is declarative.

| Layer | File | Who writes it | Wins? |
|---|---|---|---|
| User | `~/.config/mimeapps.list` | browsers, on "make default"; `xdg-settings` | **yes, always** |
| System policy | `/etc/xdg/mimeapps.list` (`desktop/mime.nix`) | Nix | only for types the user file does not mention |
| Claim | each app's `.desktop` `MimeType=` line | the package | only when nothing above pins the type |

The XDG mime-apps spec searches `$XDG_CONFIG_HOME` first and `$XDG_CONFIG_DIRS` second, so
the user file shadows the policy file per type. `desktop/mime.nix` deliberately does not own
`~/.config/mimeapps.list`: owning it would make it a read-only store symlink and break the
live writes that Thunderbird and Chrome both perform.

Consequence, and the thing to remember: **editing `mime.nix` does not change the default
browser on a machine whose user file already names one.** It sets where a fresh account
lands. Changing it here and now takes `xdg-settings set default-web-browser`.

Before this change nothing pinned the web types at any layer. Firefox was the default
because it had written itself into the user file, which is luck rather than policy.

## What was done, in order

1. **Live switch.** `xdg-settings set default-web-browser google-chrome.desktop`, plus
   `xdg-mime default` over the full type list. Verified by `xdg-mime query default` for each
   of the twelve types.
2. **Chrome profile wiped.** `~/.config/google-chrome` (316M) and `~/.cache/google-chrome`
   (157M) deleted, no backup, so the browser inheriting the daily job starts clean rather
   than carrying two years of sidecar state.
3. **Declarative pin.** Twelve web types added to `mime.nix` (commit `47e6ada`).
4. **Firefox removed.** `browsers/firefox.nix` deleted, cross-references cleaned, profile
   data deleted.

The type list is wider than Chrome's own `MimeType=` line. `x-scheme-handler/chrome` is
Chrome's internal scheme but Firefox is what had registered the association here, and the
`application/x-extension-*` spellings are Firefox registrations kept because a page saved by
the old browser still resolves to them.

## What Firefox's module carried, and where each piece went

`browsers/firefox.nix` was not just a package line. It set five things through Firefox's
enterprise policy engine, and deleting the file deleted all five. Three of them have no
Chrome equivalent declared yet.

| What it did | Status now |
|---|---|
| Bitwarden extension, `force_installed` from AMO | **gone.** `chrome.nix` force-installed it via `ExtensionInstallForcelist`; that file went with Chrome on 2026-08-25 and `brave.nix` declares no extensions, by decision (`2026-08-25_brave-settings.md`: a policy-owned extension is excluded from sync, so it is a manual Web Store install) |
| Picture-in-picture opens itself on a tab switch | **gone.** A Firefox pref with no equivalent; Chrome's model is a per-site Auto Picture-in-Picture permission, not a global default |
| `browser.tabs.unloadOnLowMemory`, the PSI-driven tab dropper | **gone.** Chrome's Memory Saver is a different mechanism, on by default, not the same thing and not measured here |
| TradingView web alerts pre-granted `Notifications` | **gone.** See below |
| Downloads to `~/inbox` rather than `~/Downloads` | **covered** since 2026-08-25. See below |

The last two are real regressions in daily behaviour rather than tuning, and both look
one-policy-shaped:

- **TradingView notifications.** `trading/tradingview.nix` documents a long hunt that ended
  in the desktop app's wrapper missing libnotify, with Firefox as the working comparison.
  The *web* app's half was consent, pre-seeded for `https://www.tradingview.com`. Chrome's
  `NotificationsAllowedForUrls` managed policy is the shape that would restore it.
  **Unverified — not written, not tested.**
- **Download directory.** `media/yt-dlp.nix` writes to `~/inbox` and the browser was pointed
  at the same tray. Chrome's `DownloadDirectory` policy is the candidate.
  **Covered 2026-08-25:** `brave.nix` declares `DownloadDirectory = "/home/simmeringc/inbox"`
  at the recommended level (`/etc/brave/policies/recommended/defaults.json`).

These were left undone deliberately: removing Firefox is not the same request as porting its
policy set to Chrome, and each is a behaviour change worth deciding on its own.

## Where Firefox's data actually lived

Worth recording because the obvious guess is wrong, and the security protocol under
`subsystems/security/` had to learn it the same way. The profile was at
**`~/.config/mozilla/firefox/p8nq5i2k.default`**, not `~/.mozilla/firefox` — a
`MOZ_LEGACY_PROFILES` relocation. `~/.mozilla` existed and held no profiles at all.

Deleted on removal: `~/.config/mozilla` (236M, including `places.sqlite` and `logins.json`),
`~/.cache/mozilla` (1.1G), `~/.mozilla` (2.4M). No export was taken, by decision.

`~/.pki/nssdb` was left alone. It is shared NSS client-certificate storage rather than
browser profile data, and Chrome reads it too.

## What the removal touched outside `browsers/`

Firefox had reached into more of the config than a browser sounds like it should. Every one
of these was a live reference, not a comment:

| File | What it said |
|---|---|
| `desktop/mime.nix` | the web-type pins, and the header's example of an app that rewrites the user file |
| `desktop/niri/config.kdl` | the PiP window-rule's Firefox match node; the Open Web Browser keybind |
| `desktop/niri/sticky-windows/` | Firefox's player as a default match, in both the option and the daemon |
| `desktop/niri/keybinds-below-niri.kdl` | "Firefox and Chrome only" on the back/forward cheatsheet rows |
| `input/mac-keys.nix` | `firefox` in the `application.only` list for Cmd+[ / Cmd+] |
| `base/earlyoom.nix` | `firefox` in the prefer-to-kill regex |
| `security/security-manager/` | `~/.config/mozilla/firefox` in the jewels list the surface report tracks |
| `storage/file-manager/dolphin/` | `~/.mozilla/` in the baloo exclude list |
| `desktop/gtk.nix`, `desktop/fonts.nix` | Firefox as the GTK-app and `system-ui`-resolution example |
| `trading/tradingview.nix` | pointed at `browsers/firefox.nix` for the other half of the alert path |

The PiP rules are the interesting case. Both the niri window-rule and the sticky-windows
daemon matched two players, and the two browsers identify theirs differently: Firefox's
window is app-id `firefox` with title `Picture-in-Picture`, while **Chrome's carries no
app-id at all** (it arrives through Xwayland with no `WM_CLASS`) and titles itself
`Picture in picture` — different punctuation, different capitalisation, a genuinely
different string. Removing the Firefox half leaves a title-only match, which is what Chrome
always needed. The measurement is kept in `sticky-windows.py` as provenance.

## Verification

| Claim | How |
|---|---|
| Chrome answers for the web types | `xdg-mime query default` over all twelve, plus `xdg-settings get default-web-browser` |
| Chrome binary intact after the profile wipe | `nix-store --verify-path` on the store path; `google-chrome-stable --version` reports 151.0.7922.75 |
| Bitwarden policy present | `/etc/opt/chrome/policies/managed/bitwarden.json` reads back the forcelist |
| Firefox gone from the config | `nix eval ...programs.firefox.enable` → `false` |
| Config still builds | `nix eval ...system.build.toplevel.drvPath` succeeds |
| niri config still parses | `niri validate` on the edited `config.kdl` |

## Open

- ~~**Not switched.**~~ Closed the same day: the system has been switched several times
  since, so the MIME pin is in place and the removed browser is out of the profile.
- ~~**Which browser answers a link, now that there are two.**~~ Closed 2026-08-25: Brave, at
  both layers. See *Brave took the default*.
- ~~**The Brave `--app` app-id is unmeasured.**~~ Measured and moved 2026-08-25. See *The app
  windows moved the same day*.
- ~~**The Fastmail and configurator windows have not been opened under Brave.**~~ Fastmail
  and the Teevolution page confirmed working 2026-08-25. Shields did not get in the way of
  either.
- **The NuPhy page has never been reached at all**, under any browser. The entry pointed at
  `nuphy.io`, the marketing site, which does not touch the keyboard; the configurator is
  `drive.nuphy.io/v1/#/mode` and the entry now says so. So the WebHID path on this machine —
  the API that decided which browser gets installed — is still unproven end to end, and the
  hidraw `uaccess` rule for `19f5:1028` has never actually been exercised by a page. Replug
  the board after a rebuild if it enumerates nothing; udev applies rules on appearance.
- ~~**The extensions have never run in Brave.**~~ Closed 2026-08-25: they live in Brave's
  profile, carried by Brave Sync, and Nix declares none (`2026-08-25_brave-settings.md`).
- ~~**The memory comparison Brave was added for has not been run.**~~ Run 2026-08-25
  (`2026-08-25_brave-memory-measured.md`), and Chrome went with it.
- **The TradingView notification policy above**, if the behaviour is wanted back. The
  download directory is covered.
- **Brave's hardening is partly declared.** Firefox's module set five policies; `brave.nix`
  sets seven at the recommended level (password manager, address and card autofill,
  download directory, startup page, search suggestions, metrics reporting) in
  `/etc/brave/policies/recommended/`. Everything mandatory-only (P3A, the stats ping,
  Memory Saver, Shields) is a by-hand click; `2026-08-25_brave-settings.md` carries the
  list and the reason nothing goes in `managed/`.
