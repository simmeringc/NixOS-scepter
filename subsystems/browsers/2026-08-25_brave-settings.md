# 2026-08-25_brave-settings.md: which Brave settings Nix owns, and the ones you click

_Snapshot: 2026-08-25. Status: **the Nix half is built and live; the by-hand checklist is
NOT all applied — P3A and the daily stats ping are ON right now, and Memory Saver is
unset.** Subject: `browsers/brave.nix`, `/etc/brave/policies/recommended/`. Companion to
`2026-08-23_chrome-only.md` (which browser is default) and
`2026-08-23_chrome-memory-management.md` (why Brave was installed at all)._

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

Five, declared in the Home Manager half as `programs.brave.extensions`: Bitwarden, Claude,
Grammarly, Enhancer for YouTube, Goodreads ratings for Amazon.

That option writes one file per id into the profile's `External Extensions/` directory,
which is Chromium's ordinary external-install mechanism: on a profile that has never seen
the extension, Brave installs it from the Web Store at startup as though you had clicked
Add. It is then a normal extension — disable it, remove it, and the removal sticks, because
Chromium records the uninstall and does not reinstall next launch.

**This replaced an `ExtensionSettings` managed policy the same day it was written, and the
reason generalises.** Both of that policy's installing modes hand the extension to the
browser rather than to the person: `force_installed` cannot be disabled or removed, and
`normal_installed` — the mode that reads like the gentle one — can be disabled but still
cannot be removed, still hides the Remove button, and still labels the row "Installed by
your administrator". There was no mode that meant "put it there and then get out of the
way". The external-install mechanism is that mode.

Note the asymmetry with Chrome, which is real rather than an oversight: Home Manager asserts
against `extensions` on Linux when the browser is `google-chrome`, because proprietary Chrome
loads external extensions only from a system directory. Brave is Chromium and reads the
profile's own directory, so the whole thing stays in the user layer. This is one more thing
that got easier by moving off Chrome.

**Picture-in-Picture was dropped 2026-08-25.** Chromium implements both video and document
picture-in-picture natively and always has; the extension only added a toolbar button and a
hotkey over the built-in feature, and it came across from Chrome without anyone checking
whether it was needed. There is no PiP policy because it is a capability, not a setting.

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

## Open

- **P3A and the daily stats ping are on.** Two clicks in `brave://settings/privacy`. This is
  the only item here with a live consequence rather than a fresh-profile one.
- **Memory Saver is unset** and needs setting to on/Maximum.
- **Startup still holds "continue where you left off"** (`session.restore_on_startup` is 1).
  The `RestoreOnStartup` recommendation does not overwrite a value the profile already
  holds, so this needs the radio clicked once; a fresh profile lands on the New Tab page
  without it.
- **Shields level never chosen**, and it is the measurement the browser switch was for.
- **The memory comparison Brave was installed to run has not been run.** Until it is,
  `chrome.nix` stays as it is; see `2026-08-23_chrome-only.md`.
