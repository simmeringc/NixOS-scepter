# 2026-08-25_brave-settings.md: which Brave settings Nix owns, and the ones you click

_Snapshot: 2026-08-25. Status: **the Nix half is built and live. The by-hand checklist was
applied to the pre-wipe profile (P3A off, daily stats ping off, Memory Saver on at Maximum,
extensions restored by Brave Sync); the 2026-09-03 root reinstall started a fresh profile and
none of that has been reapplied. Only the recommended policies hold there (startup on the
New Tab page, downloads to the ingest staging folder, the autofill and metrics switches). Outstanding: the
whole checklist, the sync chain, every extension, the password breach check, the Shields
level (amendment at the end).** Subject: `browsers/brave.nix`,
`/etc/brave/policies/recommended/`. Companion to `2026-08-23_chrome-only.md` (which browser
is default) and `2026-08-25_brave-memory-measured.md` (the memory stack, measured)._

A note on reading the live state: `Default/Preferences` is written on shutdown, so it lags a
running browser. A setting changed in the UI can still read as unset on disk for hours.
`brave://settings` is the truth while Brave is up. Separately, a value supplied by a policy
is never written into `Preferences` at all, so an unset pref there does not mean the setting
is unset — check `/etc/brave/policies/recommended/` before concluding anything is missing.

Read this when rebuilding the machine, resetting the profile, or wondering why a setting
that obviously ought to be in the flake is not. **The by-hand list below is longer than the
declared list, and that is a property of Brave rather than a gap in the config.**

## The one rule that decides everything here

Chromium policies come at two levels. `managed/` forces a setting: the control in
`brave://settings` greys out, grows a briefcase icon and cannot be touched. `recommended/`
supplies a default: Brave applies it to a profile with no value of its own and the control
stays live.

**Every policy is flagged in Chromium's source as accepting the recommended level or not
accepting it, and one that does not is silently IGNORED when placed in `recommended/`.** Not
applied as mandatory, not warned about, not logged. Dropped.

So for a large part of the policy list there is no soft option. The choice is force it or
leave it, and **on this machine it is left, every time.** The reason is that enterprise
policy exists so an administrator can constrain someone else's browser; here the
administrator and the user are the same person, so a forced setting is a locked door with
the key inside. It can only ever stop the person who wrote it, at the moment they change
their mind. `managed/` is empty and should stay empty.

The cost of that choice is this document. Settings that cannot be defaulted are not
declared, so they have to be written down instead.

## Which policies accept the recommended level

Verified 2026-08-25 by reading `can_be_recommended` out of the `policy_definitions` YAML in
`chromium/chromium` and `brave/brave-core`, because the published policy documentation does
not expose the flag. Re-check after a major Brave bump; the flag does change.

**Recommendable, and therefore declared in `brave.nix`:**

| Policy | Setting |
| --- | --- |
| `PasswordManagerEnabled` | Brave's own password manager, off |
| `AutofillAddressEnabled` | Save and fill addresses, off |
| `AutofillCreditCardEnabled` | Save and fill payment methods, off (covers the CVC toggle) |
| `DownloadDirectory` | `/var/lib/security-manager/ingest/downloads` (was `~/inbox` until 2026-10-25) |
| `RestoreOnStartup` | `5`, the New Tab page |
| `SearchSuggestEnabled` | Improve search suggestions, off |
| `MetricsReportingEnabled` | Chromium crash-and-usage reporting, off |

**Mandatory-only, and therefore deliberately absent:** `HighEfficiencyModeEnabled`,
`MemorySaverModeSavings`, `TabDiscardingExceptions`, `PromptForDownloadLocation`,
`PasswordLeakDetectionEnabled`, `PaymentMethodQueryEnabled`, `BraveP3AEnabled`,
`BraveStatsPingEnabled`, `BraveWebDiscoveryEnabled`, `DefaultBraveAdblockSetting`,
`DefaultBraveFingerprintingV2Setting`, `DefaultBraveHttpsUpgradeSetting`,
`DefaultBraveReferrersSetting`, `DefaultBraveRemember1PStorageSetting`,
`BraveGlobalPrivacyControlEnabled`.

**Every policy in Brave's own `BraveSoftware` group is mandatory-only, without exception.**
That is the single most useful fact in this file: nothing named `Brave*` can ever be a soft
default, so every Brave-specific feature is a by-hand setting by construction.

## The by-hand checklist

Apply on a fresh profile. Grouped by the page they live on.

### `brave://settings/privacy` — do these first

| Setting | Value | Why it leads |
| --- | --- | --- |
| Product analytics (P3A) | **off** | ON by default, and on this profile it is on and running |
| Daily usage ping | **off** | ON by default; last fired 2026-08-25 |
| Web Discovery Project | off | Already off; opt-in, so a fresh profile starts correct |
| Password breach check | off | ON by default. Moot with no stored passwords, but it is still a network call |

P3A is "Privacy-Preserving Product Analytics". Privacy-preserving describes the
aggregation, not the absence of a transmission. Evidence it is live rather than merely
defaulted-on: `brave.p3a.enabled` is unset in `Local State` (so it sits at its ON default)
while `brave.p3a.randomness_meta` carries a current STAR epoch and public key, which is
state only maintained while it is running. The profile had accumulated roughly forty
`p3a_*` counters across new tabs, Leo, News and ad blocking.

The daily ping is separately evidenced by `brave.stats.last_check_ymd`, and
`brave.stats.reporting_enabled` is likewise unset and therefore on.

### `brave://settings/search` — the search engine

| Window | Engine |
| --- | --- |
| Normal | by hand; Google was carried over from Chrome |
| Private | Brave Search, which is Brave's own default |

**Deliberately not declared, 2026-08-25, and this one is a choice rather than a limit.** All
four `DefaultSearchProvider*` policies are recommendable, so the normal window's engine
*could* be a soft default. It is left out because the private window's engine cannot be —
Brave keeps that in `brave.default_private_search_provider_guid` with no policy behind it —
so declaring half of the pair would put the flake in charge of one window and not the other,
which is worse than owning neither. Both are set in one place instead.

The two differ today as an artifact of the Chrome import, not a decision. `!g` in the
address bar reaches Google for one search from any engine.

### `brave://settings/appearance` and the new tab page

| Setting | Value |
| --- | --- |
| Theme | **Use GTK** (`extensions.theme.system_theme = 1`). On Classic the browser UI (tab strip, toolbar, bookmarks bar) ignores GTK, so `brave.nix`'s `GTK_THEME=Adwaita:light` wrapper moves the page and leaves the toolbar dark; both halves are needed. Set by hand 2026-08-27 |
| Show background images | on |
| **Show new tab page ads** | **off** — sponsored images; the only way to remove it declaratively is `BraveRewardsDisabled`, which kills Rewards entirely |
| Clock, Top Sites, Cards, Brave News layout | taste; `brave.new_tab_page.show_*` |

### `brave://settings/system` — Memory

| Setting | Value |
| --- | --- |
| Memory Saver | **on** |
| Savings level | **Maximum** |

**Nothing holds this but the click.** `performance_tuning` is `{}` in the profile, so while
the policy was doing the work the pref was never written; removing the policy left it
genuinely unset rather than falling back to a stored value.

Maximum because this machine runs hundreds of tabs against 30 GiB and the browser is the
largest consumer on it by a wide margin. Two hours is the floor before a background tab is
discarded and it is compiled in, so Maximum is as short as the timer goes. If one site must
never be discarded, "Always keep these sites active" on that page is the per-site exemption;
the policy form of it, `TabDiscardingExceptions`, is mandatory-only like the rest.

### `brave://settings/shields`

Not yet decided, and worth deciding deliberately — **Shields is the reason Brave is on trial
here.** The bet recorded in `2026-08-23_chrome-memory-management.md` is not that Brave
reclaims more memory than Chrome (same engine build, same findings apply unchanged) but that
it *allocates less*, because Shields stops ad and tracker payloads being loaded at all. The
per-tab cost is where the memory on this machine sits: median renderer 126 MiB across ~130
tabs. Aggressive blocking is therefore the setting under test, not a preference.

### `brave://settings/content` — Containers

On, with four containers. Both the feature and the names are profile state
(`brave.containers.enabled`, `brave.containers.list`); there is no policy for either.

### `brave://settings/accessibility`

All four are `settings.a11y.*` prefs with no policy in this build. Current state is the
stock default — focus highlight, caret browsing and swipe-between-pages off, clipboard
confirmations on — so a fresh profile needs nothing here unless taste changes.

### Sync

Manual, permanently. The 24-word chain code is generated per chain and stored
OSCrypt-encrypted in the profile; there is no policy for it. `BraveSyncUrl` only points the
browser at a different sync server. **The code belongs in Bitwarden.** No chain is joined as
of this snapshot.

## Extensions: the profile owns them, Nix does not

**Settled 2026-08-25 after three mechanisms were tried and all three cost something.** Nix
declares no extensions. Install them from the Web Store like anyone else; the browser keeps
them and Brave Sync replicates them.

The list, for rebuilding by hand: Bitwarden, Claude, Grammarly, Enhancer for YouTube,
Goodreads ratings for Amazon. Picture-in-Picture is also installed but is redundant —
Chromium implements both video and document PiP natively, and the extension only adds a
toolbar button and a hotkey over the built-in feature. It came across from Chrome without
anyone checking whether it was needed.

### The three that were tried, and what each cost

**1. `ExtensionInstallForcelist`, then `ExtensionSettings`.** A policy OWNS what it installs:
removing the policy uninstalls the extension, **even one the user installed by hand before
the policy existed**. That is what emptied `Default/Extensions/` here — all six gone at once.
Neither installing mode is gentle either: `force_installed` cannot be disabled or removed,
and `normal_installed` can be disabled but still cannot be removed, still hides the Remove
button, and still labels the row "Installed by your administrator".

**2. `programs.brave.extensions`. THIS OPTION DOES NOT WORK FOR BRAVE ON LINUX.** It is
accepted, it writes plausible files, and Brave never reads them. It writes
`~/.config/BraveSoftware/Brave-Browser/External Extensions/<id>.json`, Chromium's
`DIR_USER_EXTERNAL_EXTENSIONS`, and that provider is compiled in behind

```
#if BUILDFLAG(IS_MAC) || ((BUILDFLAG(IS_LINUX) || BUILDFLAG(IS_CHROMEOS)) && \
                          BUILDFLAG(CHROMIUM_BRANDING))
```

in `chrome/browser/extensions/external_provider_impl.cc`. `CHROMIUM_BRANDING` means the
unbranded open-source build; Brave is branded, so on Linux that directory does not exist as
far as the browser is concerned. Home Manager's only guard is an assertion against
`google-chrome`, which does not fire. **The option is silently correct for `chromium` and
silently useless for `brave`.**

This also corrects an assumption recorded earlier in this file — that Home Manager could do
for Brave what it refuses for Chrome. It cannot. Chrome's assertion is honest about a
limitation Brave shares and does not declare.

**3. A `postInstall` into the package's own `extensions/` directory.** Linux leaves two
providers and this is the only writable one:

| Constant | Path | Usable |
| --- | --- | --- |
| `DIR_STANDALONE_EXTERNAL_EXTENSIONS` | `/usr/share/chromium/extensions` | no — fixed path outside the store |
| `DIR_EXTERNAL_EXTENSIONS` | *module dir* + `extensions`, i.e. `$out/opt/brave.com/brave/extensions` | yes |

It builds, the manifests land, and `.override` survives `overrideAttrs` (which matters,
since Home Manager calls `.override { commandLineArgs = ...; }` on whatever package it is
handed). But it costs the binary-cache hit on a 318 MB package for every nixpkgs bump, and
**it was never observed actually installing an extension** — the browser was still running
the old store path when the extensions were restored by hand, so the mechanism was removed
unproven rather than left in on faith.

### Why the profile is the right layer anyway

Brave Sync carries `extensions` and `extension_settings` as sync types, so the browser
already replicates this state. A Nix mechanism on top would be a second source of truth for
something the browser is keeping regardless, and every incident above came from Nix and the
profile disagreeing about who owned the list.

**Sync is not theoretical here — it is what restored the extensions, and an earlier draft of
this file wrongly credited a human.** `sync.extensions` and `keep_everything_synced` are both
true, and four extensions landed within one second of each other (16:18:52–53) immediately
after the last Nix mechanism was removed. Four installs in the same second is a sync restore,
not somebody in the Web Store.

That also explains the symptom that made this look like an unfixed bug: **every restart
replayed the fight.** A Nix mechanism would be removed, Chromium would uninstall the
extensions that mechanism owned at the next startup, and sync would notice and put them back.
Two systems disagreeing about the list, once per restart, indefinitely.

**The hazard that makes this a rule rather than a preference: sync propagates uninstalls.**
When Chromium removes an extension locally, that deletion is eligible to travel to every
device on the sync chain. A Nix mechanism that uninstalls something is not merely a local
annoyance — it can push the removal outward to machines that were never touched. Nothing in
Nix may install extensions, and it is now impossible by construction: no policy, no external
provider, verified absent at all three paths.

**Bitwarden was the one real casualty, for an instructive reason.** It was `force_installed`
by policy, and **policy-managed extensions are excluded from sync** — so unlike the other five
it had no synced copy to be restored from, and when the policy went it was simply gone. One
manual Web Store install fixes it permanently, after which sync carries it like the rest.
The lesson generalises: the strongest-looking provisioning mechanism was the only one that
left its extension unrecoverable.

The general lesson, which outlives the extension question: **an ignored mechanism and a
blocked one look identical from the profile.** Both leave an empty directory and no error.
Prove a mechanism is one Brave reads before trusting an empty result, and never remove a
working thing until the replacement has been observed working.

## What is not settable at all, at either level

No policy exists, so these are profile state whatever you do: the new tab page's appearance,
Containers and their names, every Accessibility toggle, and the sync code. They live in
`Default/Preferences`, which Brave rewrites on every shutdown — so a declarative copy would
be a value losing a race, not a setting. Set once, they persist; only a wiped profile loses
them, which is what this document exists for.

## The managed/ episode, so it is not repeated

For a few hours on 2026-08-25 the extension list, telemetry, the autofill switches and
Memory Saver were all in `managed/`. It worked, in that the settings held. What it also did
was grey out the whole Memory section of `brave://settings` — on/off switch and all three
savings radios, briefcase icons beside them — and take the Remove button off every
extension.

The argument for it had been that a telemetry channel which can drift back on is not really
off. That argument does not survive asking who is on each side of the lock. Nothing can flip
these but the one person here, and if that person wants P3A on they should be able to click
it rather than rebuild.

The trade was accepted with its cost open: telemetry-off is no longer reproducible from the
flake, so a wiped profile starts with P3A on until the checklist above is applied. That is
why the privacy section leads it.

## Applied 2026-08-25

- **P3A off** (`brave.p3a.enabled` false) and **daily stats ping off**
  (`brave.stats.reporting_enabled` false). Both had been running.
- **Startup on the New Tab page** (`session.restore_on_startup` 5). The recommendation could
  not do this on its own: the profile already held 1, and a recommendation never overwrites
  an existing value. A fresh profile lands there without the click.
- **Memory Saver on at Maximum**, set in the UI.
- Downloads to `~/inbox` and the download prompt off, both already in effect.

## Open

- **The password breach check is still on** (`profile.password_manager_leak_detection` unset,
  so at its ON default). One toggle in `brave://settings/privacy`.
- **Shields level never chosen**, and it is the measurement the browser switch was for.
- ~~The memory comparison Brave was installed to run has not been run.~~ **Done 2026-08-25**
  (`2026-08-25_brave-memory-measured.md`). Chrome is uninstalled and `chrome.nix` deleted.
- **Startup is on the New Tab page, so a restart does not restore the tab set.** That was
  chosen deliberately, but it interacts with a ~130-tab session: Ctrl+Shift+T and
  History → Recently closed are the recovery path, and neither is automatic. Worth revisiting
  if a restart ever loses something that mattered.
- **Bitwarden needs one manual Web Store install.** It is the only extension not present;
  see the extensions section for why sync could not restore it. Until then there is no
  password manager in the browser.
- **Sync is set up and actively restoring** (`sync.has_setup_completed` true, polling, and
  observed reinstalling four extensions on 2026-08-25). Not audited: whether the chain has a
  second device, and where the 24-word code is kept. A single-device chain is a server-side
  backup, not redundancy — and given sync now owns the extension list, losing that code
  matters more than it did.

## Amendment 2026-09-04

The 2026-09-03 root reinstall started a fresh profile, so *Applied 2026-08-25* and *Open*
above describe the pre-wipe one. Read live 2026-09-04:

- **Telemetry:** `Local State` has no `brave.p3a.enabled`, so P3A is at its ON default
  again, and the daily ping with it. The privacy rows of the checklist are owed.
- **Memory Saver:** unset. The `brave://settings/system` click is owed.
- **Sync:** no chain (`Preferences` has no `sync.has_setup_completed`). Joining the old
  chain from its 24-word code, if that code was kept, is what restores the five synced
  extensions; otherwise it is a new chain and Web Store installs.
- **Extensions:** none (`Default/Extensions` does not exist). Bitwarden is no longer the
  only gap; all six are owed, all from the Web Store.
- **Startup and downloads hold without a click:** `restore_on_startup` is unset in
  `Preferences`, which on a fresh profile means the recommended `RestoreOnStartup = 5`
  supplies the New Tab page, and `DownloadDirectory` supplies `~/inbox` the same way.
- The password breach check and the Shields level are open as before.

_Amended 2026-10-25: `DownloadDirectory` moved from `~/inbox` to
`/var/lib/security-manager/ingest/downloads`, the ingest staging tree outside `$HOME`, so
a download is scanned in the ingest sandbox before it is copied anywhere it gets indexed or
synced. The profile holds no download directory, so the change takes effect without a click.
`~/inbox` is the fallback when the ingest toolchain is off. Two
things the policy does not cover. Right-click "Save image as" always opens a dialog, and
that dialog starts in `savefile.default_directory`, a separate profile pref that still held
`~/inbox`; pick the staging folder in it once and Brave remembers it. "Ask where to save each
file" was on in this fresh profile and was switched off by hand the same day._
