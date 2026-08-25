# 2026-08-25_brave-settings.md: which Brave settings Nix owns, and the ones you click

_Snapshot: 2026-08-25. Status: **the Nix half is built and live, and most of the by-hand
checklist has been applied — P3A off, daily stats ping off, startup on the New Tab page,
Memory Saver on at Maximum. Outstanding: the password breach check, the Shields level, and
a browser restart to reinstall the extensions.** Subject: `browsers/brave.nix`,
`/etc/brave/policies/recommended/`. Companion to `2026-08-23_chrome-only.md` (which browser
is default) and `2026-08-23_chrome-memory-management.md` (why Brave was installed at all)._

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
| `DownloadDirectory` | `~/inbox` |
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

## Extensions, and why they are not policy

Five: Bitwarden, Claude, Grammarly, Enhancer for YouTube, Goodreads ratings for Amazon. They
are placed by a `postInstall` on an overridden `brave` package, and the path matters more
than anything else in this section.

### `programs.brave.extensions` DOES NOT WORK. Do not use it.

The option is accepted, it writes plausible files, and **Brave never reads them.** It cost
this profile all six extensions before the cause was found, and nothing anywhere reports an
error — the files simply sit there being ignored.

It writes `~/.config/BraveSoftware/Brave-Browser/External Extensions/<id>.json`, which is
Chromium's `DIR_USER_EXTERNAL_EXTENSIONS`. That provider is compiled in behind

```
#if BUILDFLAG(IS_MAC) || ((BUILDFLAG(IS_LINUX) || BUILDFLAG(IS_CHROMEOS)) && \
                          BUILDFLAG(CHROMIUM_BRANDING))
```

in `chrome/browser/extensions/external_provider_impl.cc`. **`CHROMIUM_BRANDING` means the
unbranded open-source build.** Brave is branded, so on Linux that per-user directory does not
exist as far as the browser is concerned. The option is silently correct for `chromium` and
silently useless for `brave`; Home Manager's only guard is an assertion against
`google-chrome`, which does not fire here.

This also corrects an assumption recorded earlier in this file — that Home Manager could do
for Brave what it refuses for Chrome. It cannot. Chrome's assertion is honest about a
limitation Brave shares and does not declare.

### The two providers Linux actually has

| Constant | Path | Usable here |
| --- | --- | --- |
| `DIR_STANDALONE_EXTERNAL_EXTENSIONS` | `/usr/share/chromium/extensions` | no — fixed absolute path outside the store |
| `DIR_EXTERNAL_EXTENSIONS` | *module dir* + `extensions` | **yes** |

The module directory is where the running binary sits, `$out/opt/brave.com/brave`, so the
target is `$out/opt/brave.com/brave/extensions/<id>.json`. That is inside the package, which
makes it a `postInstall` on an `overrideAttrs`; brave's `installPhase` ends in `runHook
postInstall`, so the hook fires.

Two things were verified before relying on this, both worth re-checking after a nixpkgs bump:
`.override` survives `overrideAttrs` (Home Manager calls `.override { commandLineArgs = ...; }`
on whatever package it is handed, and a naive chain would have thrown the `postInstall`
away), and the final package in the profile carries **both** the extension manifests and the
`--enable-features` switches. The cost is that brave is no longer a straight binary-cache
hit; there is no compilation, since brave unpacks a `.deb`, so it is an unpack and a patchelf.

The manifest itself is one line, `{"external_update_url": ...}` pointing at the Web Store, and
the install it produces is ordinary: Brave fetches at startup on a profile that has not seen
the extension, and it is then yours to enable, disable or remove. A removal sticks — Chromium
records it in `extensions.external_uninstalls` and does not reinstall next launch.

### Why not a policy, having been through two

Both `ExtensionSettings` installing modes hand the extension to the browser rather than to
the person: `force_installed` cannot be disabled or removed, and `normal_installed` — the
mode that reads like the gentle one — can be disabled but still cannot be removed, still
hides the Remove button, and still labels the row "Installed by your administrator". There is
no mode meaning "put it there and then get out of the way". An external install is that mode.

**Picture-in-Picture was dropped 2026-08-25.** Chromium implements both video and document
picture-in-picture natively and always has; the extension only added a toolbar button and a
hotkey over the built-in feature, and it came across from Chrome without anyone checking
whether it was needed. There is no PiP policy because it is a capability, not a setting.

### Removing the policy uninstalled all six extensions

The cost of that migration, and the reason to never take this route again. **Chromium treats
a policy-installed extension as owned by the policy: when the policy goes away, the extension
is uninstalled.** All six had originally been installed by hand, but the `ExtensionSettings`
policy took ownership of them while it existed, so deleting it removed all six —
`Default/Extensions/` was left holding nothing but `Temp`.

**Recovery was NOT the restart it looked like.** `extensions.external_uninstalls` was absent,
so nothing was blocklisted and the replacement mechanism was free to reinstall — but the
replacement was `programs.brave.extensions`, which Brave does not read, so the first restart
brought nothing back and the profile stayed empty. That second failure is what exposed the
`CHROMIUM_BRANDING` gate above. Real recovery needed the package-override route and a restart
after it.

**Two distinct lessons, and the second is the expensive one.** The policy removal destroyed
the installs because a policy owns what it installs. The silence afterwards was a separate
bug in the replacement, and it looked exactly like the first problem still failing, which is
what made it slow to spot.

If extensions are ever moved between mechanisms again: check `Default/Extensions/` and
`extensions.external_uninstalls` before and after, expect a restart, and **prove the new
mechanism is one Brave reads before trusting an empty result** — an ignored external
extension directory and a blocked reinstall look identical from the profile.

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

- **The extensions need a browser restart to come back**, on the package-override mechanism
  this time. The five manifests are confirmed present in the live package at
  `opt/brave.com/brave/extensions/`; whether Brave installs from them has NOT been observed
  yet, and that observation is the one thing still outstanding. Until then there is no
  password manager in the browser.
- **The password breach check is still on** (`profile.password_manager_leak_detection` unset,
  so at its ON default). One toggle in `brave://settings/privacy`.
- **Shields level never chosen**, and it is the measurement the browser switch was for.
- **The memory comparison Brave was installed to run has not been run.** Until it is,
  `chrome.nix` stays as it is; see `2026-08-23_chrome-only.md`.
- **Sync chain not joined**, so none of this is replicated anywhere.
