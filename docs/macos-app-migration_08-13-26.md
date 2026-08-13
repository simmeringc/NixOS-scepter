# macos-app-migration_08-13-26.md: application gap map for full-time Linux

_Snapshot: 2026-08-13._

> The working map for finishing the macOS to NixOS migration. One section per application
> or capability that was raised, each with a verdict, the Linux answer, the alternatives
> that were considered and rejected, and the Nix wiring needed.
>
> This is **advice, not committed work**, in the same spirit as
> `recommendations_06-21-26.md`. The committed roadmap is still `README.md` §7.
> Structural/convention questions live in `future-considerations.md`.
>
> **Every package attribute and option path in this file was verified against the pinned
> nixpkgs** in `flake.lock` on the snapshot date, and every "already installed" claim was
> checked against the running system, not against the module tree. Where something is
> reported broken, the command that proves it is quoted.

## Legend

| Mark | Meaning |
|---|---|
| ✅ HAVE | Already installed and working on this machine |
| ⚠️ BROKEN | Installed but non-functional as configured |
| ➕ GAP | Nothing installed, clear recommendation follows |
| 🔀 CHOICE | Needs a preference call before wiring |
| ❌ NONE | No Linux equivalent exists, honest workaround given |

---

## 0. Fix these two first

Both were found by checking the live system, and both are small.

### 0.1 ⚠️ PDFs open in Calibre's ebook reader

```
$ xdg-mime query default application/pdf
calibre-ebook-viewer.desktop
```

There is no PDF viewer installed anywhere on the machine. Calibre is the only claimant for
`application/pdf`, so it wins by default. `desktop/mime.nix` carefully pins images, markdown,
audio, video and directories, and never mentions PDF.

Fix: install a viewer and pin the type in `mime.nix` beside the existing hand-pinned block.
See §11 for the viewer choice.

### 0.2 ⚠️ Thunar's archive plugin has no backend, and no archive tools exist

`desktop/thunar.nix` installs `thunar-archive-plugin`, which is a front end only. Nothing
implements it, and the system has no archive tooling at all:

```
xarchiver MISSING   file-roller MISSING   ark MISSING
unzip MISSING       zip MISSING           7z MISSING      unrar MISSING
```

Right-click "Extract Here" silently does nothing, and a downloaded `.zip` cannot be opened
from the GUI or from the shell. `tar` and `zstd` are the only archive tools present.

Fix: see §22.

---

## 1. Samsung Magician

**Verdict: not applicable. There is no Samsung drive in this machine.**

```
nvme0n1  T-FORCE TM8FPZ002T       1.8T   (TeamGroup)
nvme1n1  WDC WDS100T2B0C-00PXH0   931.5G (WD Blue SN550, this is the NixOS root)
sda      WDC WD40EZAZ-19SF3B0     3.6T   (WD Blue HDD)
```

TeamGroup and Western Digital are in the same position Samsung is: their consumer SSD
utilities (WD Dashboard, Samsung Magician) are Windows-only. Samsung ships a Linux CLI only
for its datacenter drives. So the vendor-tool answer is the same regardless of brand, and
the standard tools are better than any of them.

| Magician function | Linux answer | Nix |
|---|---|---|
| Health, wear level, temperature, SMART | `smartctl -a /dev/nvme1n1`, `nvme smart-log` | `smartmontools`, `nvme-cli` |
| GUI for the above | GSmartControl | `gsmartcontrol` |
| Scheduled self-tests and alerts | smartd | `services.smartd.enable` |
| TRIM | already running weekly | ✅ `base/fstrim.nix` |
| Secure erase, sanitize, format | `nvme format`, `nvme sanitize` | `nvme-cli` |
| Over-provisioning | `nvme create-ns` / namespace resize | `nvme-cli` |
| Firmware update | see below | |
| Drive cloning | `dd`, or Clonezilla from USB | in base |

**Firmware is the one real gap.** Consumer NVMe drives from TeamGroup and WD are generally
not published to LVFS, so `fwupd` (already live via Airlock's firmware door) will not see
them. `nvme fw-download` plus `nvme fw-commit` can flash an extracted image, but that is
unsupported by both vendors and a bricking risk. The supported path is the vendor's bootable
ISO, written to a stick with `impression` or `ventoy`. Check `fwupdmgr get-devices` first;
if a drive does appear there, use `airlock firmware-apply` and stop reading.

**Recommend:** `nvme-cli` + `smartmontools` + `services.smartd`, as a `monitoring/` or
`hardware/` feature. `gsmartcontrol` if a GUI is wanted.

---

## 1b. Storage finding (not asked about, but it changes several answers below)

Roughly **5.4 TB of storage is unmounted and unused**, and the OS is on the smaller, slower
of the two NVMe drives:

```
nvme1n1  931G  ext4  /        <- NixOS lives here, on the 1TB WD
nvme0n1  1.8T  ntfs  (none)   <- the faster 2TB T-Force: a full Windows install, unmounted
sda      3.6T  ntfs  (none)   <- 4TB HDD, unmounted
```

Three consequences worth deciding on before the §7 step 3 disko reinstall:

1. **There is already a Windows install on the 2TB drive.** That is either a dual boot to
   preserve, a VM to convert (`virt-v2v`, or just point a libvirt guest at the partition),
   or 1.8 TB to reclaim. It also changes the answer to §17 and §20: you may not need to
   build a Windows VM from scratch.
2. **The 4TB HDD is the obvious home for the media tier.** `services.rcloneMedia` is
   scaffolded against `~/media`, and Immich's library will grow. Mounting the HDD is a
   prerequisite for both being useful.
3. **`README.md` §2 says "single NVMe, ext4 root and vfat /boot".** That is now wrong on
   both counts and should be corrected.

Also worth raising at step 3: ext4 cannot snapshot. btrfs or ZFS would give local
point-in-time rollback, which pairs directly with impermanence at step 6 and covers a class
of mistake restic cannot (instant, local, pre-`rm` recovery). That is a disko-time decision,
not a today decision.

---

## 2. iMessage, FaceTime, and phone integration

**Verdict: iMessage requires a Mac in the loop. FaceTime partially does not. Everything
else depends on whether the phone is an iPhone.**

### FaceTime: partially possible today

Since iOS 15, a FaceTime **link** can be joined from Chrome or Edge on Linux. You can join a
call someone else starts. You cannot initiate one. Firefox is not supported. Chrome is
already installed ✅, so this works right now with nothing to add.

### iMessage: ranked honestly

| Option | Nix | Requires | Verdict |
|---|---|---|---|
| BlueBubbles | `bluebubbles` ✅ available | An always-on Mac running the BlueBubbles server | The only option that actually works. A used Mac mini is the price of entry |
| AirMessage | not packaged | Same Mac server | Android-first, no advantage here |
| Beeper | `beeper` ✅ available | Account, proprietary | Its iMessage bridge has been repeatedly broken by Apple. Do not depend on it |
| Migrate the conversation | none | Nothing | Move people to Signal, WhatsApp or Telegram |

**Recommend:** migrate. Apple has actively broken every bridge that did not involve real
Apple hardware, and will keep doing so. If iMessage is socially load-bearing, BlueBubbles
plus a cheap Mac mini is the only durable answer, and it is a real answer, not a hack.

### SMS, calls, and general phone integration

| Phone | What is possible |
|---|---|
| Android | `kdePackages.kdeconnect-kde` ✅ available: notification mirroring, clipboard sync, send/receive SMS, call notifications, file transfer, phone as a remote, find-my-phone. This is close to Continuity. Also `scrcpy` ✅ to mirror and control the screen from the desktop |
| iPhone | ❌ No SMS, no calls, no notification mirroring. Apple exposes none of it. File access is possible: `libimobiledevice` + `ifuse` + `services.usbmuxd.enable` ✅ lets the device mount so photos and files are reachable from Thunar (gvfs ✅ is already there to carry it) |

### iCloud data that does reach Linux

- **Contacts and Calendar:** iCloud exposes CardDAV and CalDAV. Thunderbird ✅ subscribes to
  both with an app-specific password. This works well and is the highest-value item in this
  section.
- **Photos:** export, or run Immich ✅ as the replacement, which is already installed.
- **Find My:** icloud.com/find works in any browser on Linux. See §10.
- **iCloud Drive:** no Linux client. Web only. `rclone` ✅ has no working iCloud Drive
  backend. Move the files to Syncthing ✅ or B2.

---

## 3. Email, contacts, and calendar

**Verdict: Thunderbird is the right call and covers all three. One caveat.**

✅ Already installed (`comms/thunderbird.nix`). Mail, calendar (built in since 102), and
contacts over CardDAV. It is the correct choice: one app, actively developed, and it handles
the iCloud CalDAV/CardDAV case in §2.

**The caveat is Microsoft Exchange.** Thunderbird gained native EWS support in recent
versions and it is still maturing. If work mail is Microsoft 365 and EWS misbehaves,
`evolution` ✅ plus `evolution-ews` ✅ is the reliable path and has been for a decade. Do not
fight Thunderbird on Exchange; switch that one account to Evolution and keep Thunderbird for
everything else, or move that account entirely.

Alternatives considered:

- `geary` ✅ light and pretty, no calendar, not a replacement.
- `kdePackages.kontact` / KMail, full PIM suite, heavy, drags in KDE.
- CLI stack: `vdirsyncer` ✅ + `khal` ✅ + `khard` ✅ for sync, `aerc` ✅ / `neomutt` ✅ /
  `himalaya` ✅ for mail. Genuinely good, and a large time investment. Only worth it if you
  want to script against your mail.

**Recommend:** stay on Thunderbird. Add Evolution only if Exchange forces it.

---

## 4. Bitwarden to a FOSS, local, full-featured alternative

**Verdict: Vaultwarden. It answers the question exactly as asked, and you already own both
halves of the setup.**

`vaultwarden` ✅ available, with a first-class NixOS module at `services.vaultwarden` ✅.

It is an AGPL Rust reimplementation of the Bitwarden **server** API. Every official
Bitwarden client keeps working: browser extensions, desktop app, iOS and Android apps, CLI.
The data lives on your machine. And because it is a reimplementation, **every paid Bitwarden
feature is unlocked for free**: TOTP generation, file attachments, emergency access,
organizations and sharing, hardware key 2FA, detailed audit logs.

So the answer to "FOSS, free, local, all of Bitwarden's features" is not a different
password manager. It is the same client software talking to your own server.

**Deployment shape here:**

- Run it via `services.vaultwarden`, or in rootless Podman ✅ which is already enabled.
- **Bind it to the tailnet only** ✅ (Tailscale is already installed). Never expose it to the
  public internet. This is the single most important operational rule for it.
- Back up the SQLite database and the attachments directory through restic (scaffolded, §7).
  A password server with no backup is worse than a hosted account.
- The Bitwarden mobile apps point at a custom server URL, so the phone works over Tailscale
  too.

**Keep KeePassXC ✅ as the offline vault, do not retire it.** It is already installed and
already Syncthing-synced to the phone. Its job changes: it becomes the break-glass copy,
holding the credentials you need when the network, the tailnet, or Vaultwarden itself is
down. That includes the Vaultwarden admin token, the B2 keys, and the sops age key. A vault
with a server dependency needs a vault without one behind it.

**This supersedes the current plan.** `README.md` §4 describes `passwords/` as
"bitwarden.nix (current) + keepassxc.nix (migration target)". The better end state is
Vaultwarden as the daily driver with the Bitwarden clients you already know, KeePassXC as
the cold copy, and the hosted Bitwarden account closed.

Also considered:

- `pass` ✅ / `gopass` ✅: GPG-based, CLI-native, excellent for secrets in scripts, weak
  mobile and browser story. Not a Bitwarden replacement for a human.
- Padloc, Passbolt: team-oriented, heavier, no advantage for one person.
- KeePassXC alone: fully FOSS and local, but sync is your problem (Syncthing solves it), and
  browser integration and mobile are a step down from Bitwarden's.

---

## 5. Adobe Creative Cloud

**Verdict: no Adobe application runs supported on Linux. The FOSS stack covers most of it,
and you already have most of the FOSS stack.**

| Adobe | Replacement | Status |
|---|---|---|
| Photoshop | GIMP, Krita, Pinta. Photopea (web) for quick PSD work | ✅ all three installed |
| Illustrator | Inkscape | ✅ installed |
| Premiere Pro | DaVinci Resolve. `kdePackages.kdenlive` as the lighter FOSS option, `shotcut` | ✅ Resolve installed |
| Dimension, 3D | Blender | ✅ installed |
| Audition (editing) | Audacity | ✅ installed |
| **Lightroom** | `darktable` (catalog plus RAW, the closest match) or `rawtherapee` | ➕ **GAP** |
| **InDesign** | `scribus` | ➕ **GAP** |
| **Bridge** | `digikam` | ➕ **GAP** |
| **Audition (multitrack)** | `ardour`, or `reaper` (proprietary, cheap, native, what pros use) | ➕ **GAP** |
| Acrobat | `papers` or `kdePackages.okular` + `pdfarranger` + `ocrmypdf` + `qpdf` | ➕ GAP, see §11 |
| After Effects | Blender's compositor and VSE. `natron` ✅ exists but is not a real replacement | ❌ no true equivalent |
| XD | Penpot (web or self-hosted, not packaged), Figma (web) | ❌ no native |
| Animate | `synfigstudio` ✅ | partial |
| Substance | Blender's shader nodes | ❌ no equivalent |

**Photography is the biggest real hole.** You have Immich ✅ for photo *storage* and no RAW
editor at all. `darktable` is the recommendation: non-destructive, catalog-based, handles
the RTX 5080 through OpenCL, and is the genuine Lightroom analogue rather than an
approximation.

**Running actual Adobe software:** Photoshop CC versions up to roughly 2021 can be coaxed to
run under Wine via `bottles` ✅, and it breaks on updates, has no GPU acceleration, and the
Creative Cloud installer itself does not work. Everything else in the suite fails. Do not
build a workflow on it. If an Adobe application is genuinely required, that is the strongest
argument in this document for the Windows path in §20, and you already have a Windows
install sitting on the 2TB drive (§1b).

---

## 6. Amphetamine (keep awake)

**Verdict: you already have it. Noctalia ships it and it is not in your bar.**

Verified in the installed shell:

```
Modules/Bar/Widgets/KeepAwake.qml
Services/Power/IdleInhibitorService.qml
```

Adding `"KeepAwake"` to the widget list in `desktop/niri/niri-bar-order.nix` puts an
Amphetamine-style toggle in the bar. Zero new packages.

**But it is currently moot,** because `my.power.preventIdle.enable = true` keeps the machine
awake unconditionally. Worth reconsidering the policy: an explicit toggle is a better
default than a blanket one, and it matters the moment this config lands on a laptop where
"never sleep" is a battery bug rather than a preference.

Standalone alternatives if Noctalia is ever dropped: `wlinhibit` ✅, `caffeine-ng` ✅, or
`systemd-inhibit <command>` which is built in and needs nothing installed.

---

## 7. WhatsApp and Telegram

**Telegram: solved.** `telegram-desktop` ✅. Official, FOSS, first-class Linux client, native
Wayland. Install it and move on.

**WhatsApp: there has never been an official Linux client.** Ranked:

| Option | Nix | Notes |
|---|---|---|
| ZapZap | `zapzap` ✅ | **Recommended.** Qt wrapper around WhatsApp Web, actively maintained, native notifications, tray icon, spellcheck |
| whatsapp-for-linux | `whatsapp-for-linux` ✅ | Electron/GTK wrapper, older, heavier |
| Chrome PWA | none needed | Zero packaging, works, no tray, no native notifications |
| Waydroid | `waydroid` ✅ + `virtualisation.waydroid` ✅ | Runs the real Android APK in a container. Heavy, but it is the actual app, and it also solves every other Android-only app |

All wrapper options depend on WhatsApp Web staying linked to a phone. Only Waydroid does
not.

**Recommend:** `zapzap` and `telegram-desktop`. Consider Waydroid separately as a general
Android-app escape hatch, not just for WhatsApp.

---

## 8. Display management (BetterDisplay)

**Verdict: mostly solved already. One package unlocks the missing piece.**

| BetterDisplay job | Status here |
|---|---|
| **Hardware brightness on an external monitor over DDC/CI** | ➕ **the gap. See below** |
| HiDPI and scaling override | ✅ niri does this natively, documented in `README.md` §6.4 |
| Virtual displays | ✅ already doing it with vkms in `niri-desktops` |
| Per-display colour | The sRGB clamp work, currently off by choice. Real fix is color-management-v1 in niri |
| Night shift | ✅ `desktop/niri/niri-nightlight.nix` |
| Monitor input switching | Comes free with the fix below (`ddcutil setvcp 60`) |

**The fix: install `ddcutil` ✅ and set `hardware.i2c.enable = true` ✅.**

This is the highest value-per-line item in this document. Noctalia's `BrightnessService.qml`
**already probes for `ddcutil`** and uses it when present:

```
Services/Hardware/BrightnessService.qml:26:      methods.push("ddcutil");
```

So the Brightness bar widget, the brightness OSD, and the Display settings tab are all
already written and waiting. Installing `ddcutil` and enabling i2c (which loads `i2c-dev` and
adds the user to the `i2c` group) makes DP-3's hardware backlight controllable from the bar
you already have. Nothing else to write.

`ddcui` ✅ adds a full control-panel GUI over the same protocol if you want contrast, colour
temperature and input-source switching rather than just brightness.

---

## 9. Screenshots: CleanShot X parity

**Verdict: roughly 80 percent there. Three concrete gaps, all small.**

Current stack ✅ in `desktop/niri/niri-screencapture.nix`: grim, slurp, satty, tesseract,
gpu-screen-recorder (NVENC), kooha.

| CleanShot X feature | Status | Answer |
|---|---|---|
| Region, window, fullscreen capture | ✅ | grim + slurp |
| Annotate | ✅ | satty |
| OCR text out of a capture | ✅ | tesseract |
| Screen recording | ✅ | gpu-screen-recorder, kooha |
| **Pin capture on top of everything** | ➕ | No packaged tool. Pipe the capture to `imv` ✅ or `swayimg` ✅ and add a niri window rule to float it and keep it above. Roughly 15 lines, and it matches how the rest of this repo solves things |
| **Self-timer / delayed capture** | ➕ | `sleep N && grim ...` behind a keybind. Trivial |
| **GIF export** | ➕ | `gifski` ✅ (plus `wf-recorder` ✅ for the source clip). gpu-screen-recorder does not do GIF |
| Scrolling capture | ❌ | No Wayland equivalent exists. Firefox and Chrome both have a built-in full-page screenshot, which covers the actual use case |
| Cloud upload and share link | ❌ | Skip, or a small script to your own bucket |
| Recent-captures overlay | ➕ | Would be a Noctalia widget. Real work, not a package |

All-in-one alternatives, for completeness: `flameshot` ✅ (Wayland support under niri is
still poor), `ksnip` ✅ (Qt, has delay and annotation in one UI). Neither beats what is
already wired; the three gaps above are cheaper than a rewrite.

**Keymap:** the bindings live in `desktop/niri/config.kdl` and there is already a
`niri-keybind-cheatsheet.nix` ✅ module to surface them. Any new capture bindings should land
in both.

---

## 10. Find My, and managing devices from Linux

**Verdict: no single pane of glass exists. Three separate answers, and one of them you
already run.**

| Goal | Answer |
|---|---|
| Find my Apple devices | icloud.com/find in a browser. Works on Linux today, nothing to install |
| Find AirTags without a Mac | `macless-haystack`. Not in nixpkgs, runs as a container (Podman ✅). Genuinely works |
| Find **this** machine if stolen | ✅ Tailscale, already installed. A stolen machine that reaches a network appears in the tailnet with its exit IP, which is most of what Find My provides. A `systemd` timer reporting geoip to a private endpoint would close the rest |
| Manage a personal fleet | ✅ Tailscale's admin console: device list, ACLs, key expiry, SSH, per-device tagging. `headscale` if you want the control plane self-hosted too. `trayscale` ✅ for a desktop UI |

`prey`, the usual open-source anti-theft agent, is **not in nixpkgs**. Real MDM (Fleet,
Tactical RMM) targets fleets of fifty and up and is not worth the operational weight here.

**Recommend:** accept the split. Browser for Apple devices, Tailscale for everything with a
Linux or Windows userland, and if device recovery genuinely matters, the higher-leverage
move is finishing LUKS at §7 step 5 so a stolen drive is worthless, rather than tracking a
machine you will not get back.

---

## 11. PDF and Font Book

### PDF (see also §0.1, this is currently broken)

🔀 **Choice.** macOS Preview did several jobs and the right answer depends on which ones you
actually did.

| Option | Nix | Best for |
|---|---|---|
| **Papers + PDF Arranger** | `papers` ✅ + `pdfarranger` ✅ | **Recommended default.** Papers is GNOME's Evince successor: GTK4, Wayland-native, matches Loupe and Thunar which are already installed. Views, highlights, annotates, fills forms. PDF Arranger does the merge, split, rotate and reorder that Preview did by dragging page thumbnails |
| Okular | `kdePackages.okular` ✅ | The most complete Preview replacement: full annotation, forms, digital signing, stamps, review workflow. Costs a chunk of KDE Frameworks in the closure and looks foreign next to the GTK apps |
| Zathura | `zathura` ✅ | Keyboard-driven, vim keys, no annotation. For reading papers, not for working on documents |
| Xournal++ | `xournalpp` ✅ | Handwriting and freehand markup, best with a tablet |
| Sioyek | `sioyek` ✅ | Research reading: strong cross-reference and table-of-contents navigation |

CLI companions worth having regardless: `ocrmypdf` ✅ (add a text layer to a scan, which is
Preview's OCR), `qpdf` ✅ (split, merge, encrypt, repair), `poppler_utils` ✅ (`pdftotext`,
`pdfimages`).

**Whichever is chosen, pin it** in `desktop/mime.nix` beside the existing hand-pinned block,
or Calibre keeps winning.

### Font Book

**Verdict: `font-manager` ✅ is the direct equivalent. Understand the split first, because
it is a NixOS-specific wrinkle.**

Fonts here come from two places and only one of them is GUI-manageable:

| Source | Mutable | Managed by |
|---|---|---|
| `fonts.packages` in `desktop/fonts.nix` | No, store-owned | Nix. font-manager can view but never disable these |
| `~/.local/share/fonts` | Yes | font-manager, fully: install, preview, enable/disable, collections, compare, Google Fonts browser |

That is the §6.3 authored-versus-app-managed rule applied to fonts. A font the *config*
depends on (the Nerd Font that renders the Powerlevel10k prompt) stays declared. A font you
downloaded for one project goes in `~/.local/share/fonts` and is app-managed. `font-manager`
is the tool for the second bucket, which is the bucket Font Book actually operated on.

`gnome-font-viewer` ✅ is the lighter option if you only want preview and install.
`fontforge` ✅ if you ever need to edit one.

**One real gap found while checking this:** Calibri and Cambria have no metric-compatible
substitute installed.

```
$ fc-match Calibri   ->  DejaVuSans.ttf
$ fc-match Cambria   ->  DejaVuSerif.ttf
```

DejaVu has different metrics, so every Word document using the modern Office defaults
reflows in LibreOffice: wrong line breaks, wrong page counts. `carlito` ✅ (Calibri) and
`caladea` ✅ (Cambria) are the metric-compatible free substitutes and are a two-line addition
to `fonts.nix`. Arial and Times already resolve correctly to Liberation ✅.

`corefonts` ✅ ships the genuine Arial, Times New Roman, Georgia and Verdana if exact
rendering matters more than the Liberation substitutes. macOS fonts (SF Pro, Menlo,
Helvetica Neue) are licensed to macOS and are not redistributable.

---

## 12. Grammarly

**Verdict: LanguageTool self-hosted, plus Harper in Zed. Both are better than Grammarly on
privacy and neither costs anything.**

| Tool | Nix | What it is |
|---|---|---|
| **LanguageTool** | `languagetool` ✅, NixOS module `services.languagetool` ✅ | The real Grammarly replacement. Runs an HTTP server locally; point the Firefox or Chrome extension at `http://localhost:8081` and **nothing leaves the machine**. Grammar, style, false friends, 25+ languages. Also integrates with LibreOffice and Thunderbird |
| **Harper** | `harper` ✅ | Rust, fast, privacy-first, LSP-based, and it has a **Zed extension**. That matters because Zed is your editor: grammar checking lands where you actually write markdown and commit messages |
| Vale | `vale` ✅ | Prose linter for *style rules* rather than grammar. Could enforce this repo's own writing conventions (the no-em-dashes rule, for one) in CI |

**Do you need it?** For README prose, trading notes and commit messages, LanguageTool catches
real errors for the cost of one local service, and Harper in Zed is the higher-frequency win
because it runs where you type. The part nothing FOSS replicates is Grammarly's tone and
clarity rewriting, and Claude does that job better anyway. So: yes to Harper, yes to
LanguageTool if you write outside the editor, no to paying Grammarly.

---

## 13. Shell operations (Ghostty and what comes next)

**Verdict: keep zsh, keep Ghostty, add the two things you are actually missing.**

Current ✅: zsh, Powerlevel10k, Ghostty, fzf, zoxide, eza, bat, fd, ripgrep, direnv.
That is a strong stack. Two things are missing and one is a surprise.

- ➕ **No terminal multiplexer at all.** This is the surprise, and a real gap for a dev box.
  Ghostty's own splits and tabs do not survive a disconnect or a compositor restart. Mosh ✅
  helps with the network half but is not a multiplexer.
  - `zellij` ✅ (HM module ✅): modern, discoverable keybindings shown on screen, sane
    defaults, session resurrection. **Recommended for local use.**
  - `tmux` ✅ (HM module ✅): universal, present on every machine you will ever SSH into.
    Learn this one if you administer boxes you do not control.
- ➕ **`atuin` ✅ (HM module ✅).** Replaces Ctrl-R with a searchable, context-aware history
  database: filter by directory, host, exit status, and time. Optional end-to-end encrypted
  sync across machines. Highest-ROI single shell addition available, and it composes with
  the existing fzf binding rather than fighting it.

On changing shells:

- **Nushell** ✅ (HM module ✅) is genuinely different and genuinely good: structured data
  through the pipeline instead of text. Install it as a **secondary** shell you invoke with
  `nu`, not as the login shell. Every direnv hook, script, and Powerlevel10k assumption in
  this repo is POSIX-shaped; switching the login shell is a migration, not an install.
- **Fish** ✅: same tradeoff, less upside, because zsh already has the plugin ecosystem.
- **Starship** ✅ versus Powerlevel10k: p10k is faster and already configured. Starship's only
  real advantage is working identically across zsh, fish and nushell. Switch prompts only if
  you switch shells.
- `carapace` ✅ multi-shell completions, worth it if nushell sticks.

Also worth adding: `just` ✅ (task runner, pairs with direnv, was already flagged in the
06-21 recommendations doc and is still unwired).

---

## 14. Calculator

**Verdict: `qalculate-gtk` ✅. Better than macOS Calculator and better than Spotlight math.**

Units with automatic conversion, live currency rates, symbolic algebra, plotting, number
bases, date arithmetic, and it parses natural input like `15% of 240 USD in EUR`. The `qalc`
CLI ships in `libqalculate` ✅, so the same engine is available in the terminal.

Lighter alternatives: `gnome-calculator` ✅, `kalker` ✅ (CLI, fast).

Worth checking while wiring this: whether Noctalia's Launcher supports a calculator provider.
If it does, typing math into the launcher answers it inline, which is the actual Spotlight
behaviour and better than opening an app.

---

## 15. AirDrop

**Verdict: `localsend` ✅. Nothing else is close.**

Cross-platform (Linux, macOS, Windows, **iOS**, Android), LAN-only, no account, encrypted,
open source. The iOS client is the part that matters: KDE Connect has no iOS app, so
LocalSend is the only option that talks to an iPhone.

Wiring: it needs TCP and UDP **53317** opened in `networking.firewall`, and multicast
discovery on the LAN. Worth noting that OpenSnitch ✅ is in log-only mode so it will not block
it, but it will show up in the review.

Complements rather than replaces:

- `kdePackages.kdeconnect-kde` ✅ for Android: notifications, clipboard sync, SMS, remote
  input, find-my-phone. Pointless for an iPhone.
- `croc` ✅ or `magic-wormhole` ✅: send a file to any machine anywhere over the internet with
  a short code. Better than AirDrop for the remote case, and both are excellent.
- Syncthing ✅ already covers the "these files should always exist everywhere" half of what
  AirDrop got used for.

---

## 16. Maps

**Verdict: use Google Maps in the browser, and be honest that FOSS does not win here.**

Google wins decisively on point-of-interest data, business hours, live traffic and transit
routing. No FOSS option is best-in-class for navigation, and pretending otherwise wastes
time. Install it as a Chrome PWA so it gets a launcher entry and its own window.

FOSS options and what each is genuinely good at:

| Tool | Nix | Good at |
|---|---|---|
| Organic Maps | `organicmaps` ✅ | **Best FOSS option.** OSM-based, fully offline vector maps, excellent for hiking, trails and driving without signal |
| GNOME Maps | `gnome-maps` ✅ | Light OSM viewer, thin routing |
| Marble | `kdePackages.marble` ✅ | Globe and atlas, more educational than navigational |
| QGIS | `qgis` ✅ | Real GIS, for analysing rather than navigating |

OpenStreetMap genuinely beats Google on footpaths, trails and building-level detail in
well-mapped areas. Google beats it on everything commercial.

**Recommend:** Google Maps PWA daily, `organicmaps` for offline and trails.

---

## 17. Microsoft and Adobe applications

### Microsoft: yes, mostly

**Teams.** Microsoft killed the native Linux client in 2023. Two working paths:

1. **Teams PWA in Chrome or Edge.** This is what Microsoft officially tells Linux users to
   do. Notifications work, and screen sharing works through the xdg portals already wired by
   `programs.niri` ✅ (gnome and gtk portals confirmed live on this machine).
2. `teams-for-linux` ✅, an Electron wrapper with a tray icon and better desktop integration.
   Unofficial but well maintained.

**Office**, ranked by fidelity:

| Rank | Option | Nix | Notes |
|---|---|---|---|
| 1 | Office on the web | none | Free, actual Microsoft rendering engine, fine for review and light edits |
| 2 | **OnlyOffice** | `onlyoffice-desktopeditors` ✅ | **The recommendation.** By far the best OOXML fidelity of any Linux desktop suite, and its UI is a Ribbon clone so muscle memory transfers. Round-trips .docx/.xlsx/.pptx that LibreOffice mangles |
| 3 | LibreOffice | ✅ installed | Better for ODF and deeper in its own features. Worse at round-tripping complex Office files |
| 4 | Windows VM or the existing Windows install (§1b) | | The last mile |

**What genuinely does not work outside Windows:** Excel VBA macros of any complexity, Power
Query and Power Pivot, Access, Publisher, and Visio (use `drawio` ✅ or `dia` ✅). PowerPoint
files with exotic transitions will render but not animate faithfully.

**OneDrive:** `rclone` ✅ (already installed, has a OneDrive backend) for scripted sync, or
`onedriver` ✅ for a FUSE mount with on-demand download that feels like the real client.

### Adobe: no

See §5. No Adobe application runs supported on Linux, Wine is not a workflow, and the
answer is either the FOSS stack or Windows. You have a Windows install already sitting
unmounted on the 2TB drive (§1b), which makes this cheaper to solve than it looks.

---

## 18. Screen brush and on-screen annotation

**Verdict: `gromit-mpx` ✅, with a Wayland caveat you must test before relying on it.**

`gromit-mpx` is the canonical Linux screen-annotation tool: a hotkey toggles draw mode, you
draw over anything, undo and clear are bound. Built exactly for presentations and
screencasts.

**The caveat:** it is an X11 application. Under niri it runs through xwayland-satellite ✅ and
can only draw over the XWayland layer, not over native Wayland surfaces. Test it against the
actual applications you present from before depending on it live.

Alternatives depending on the real goal:

- Annotating a **still** after the fact: satty ✅, already installed.
- Annotating a **recording**: OBS ✅ has annotation sources.
- Mirroring an output to draw on a copy: `wl-mirror` ✅.

Related, different problem, mentioning because they are the other "overlay everything" tools:
`stretchly` ✅ and `safeeyes` ✅ for break reminders.

---

## 19. Native system management: sound, and a Noctalia audit

### Sound (SoundSource equivalent)

**Verdict: Noctalia is up to snuff for volume and device switching, and is not a mixer.
Do not try to make it one.**

Audited against the installed shell:

| Capability | Noctalia |
|---|---|
| Master volume, OSD, media keys | ✅ yes |
| Output and input device selection | ✅ yes |
| Microphone toggle | ✅ yes |
| **Per-application volume** | ❌ no. `VolumesSubTab.qml` operates on the master sink only |
| **Per-application output routing** | ❌ no |
| **EQ or any DSP** | ❌ no |

The gap is exactly SoundSource's core feature set. Fill it:

- ➕ **`pwvucontrol` ✅** PipeWire-native mixer. Per-app volume and per-app output device.
  This is the direct SoundSource replacement and the one to install. (`pavucontrol` ✅ also
  works and is the older PulseAudio-era equivalent; pwvucontrol is the native one.)
- ➕ **`easyeffects` ✅** (HM module `services.easyeffects` ✅). EQ, compressor, limiter,
  autogain, per-app effect chains. This is SoundSource's Pro tier plus most of Rogue Amoeba's
  other products. Pairs with the RNNoise mic denoise ✅ already configured.
- ➕ `qpwgraph` ✅ or `helvum` ✅: a patchbay. Drag a virtual cable from any application to any
  device or any other application. There is no macOS equivalent short of Loopback, and it is
  the right tool for streaming setups and for routing a DAW.
- `playerctl` ✅ for media-key control outside Noctalia.

### Other findings from the Noctalia audit

Worth knowing, since the shell ships more than the bar currently uses:

- `KeepAwake` widget exists and is not in your bar order. See §6.
- `BrightnessService` already supports ddcutil. See §8.
- Bar widgets available and currently unused: `PowerProfile`, `SystemMonitor`, `DarkMode`,
  `KeyboardLayout`, `LockKeys`, `VPN`, `Taskbar`, `WallpaperSelector`, `NightLight` (you run
  a separate module for that one).

---

## 20. Dev tools, SFTP, containers, and Windows in a VM

### Transmit (SFTP)

**Verdict: you already have the best answer installed and may not have noticed.**

gvfs ✅ means Thunar opens `sftp://host/path` and browses it like a local folder, with the
same drag and drop. That is Transmit's core loop, already working.

- Persistent mounts: `sshfs` ✅, or `rclone mount` ✅. rclone also does S3, B2, Drive, OneDrive
  and Dropbox from one tool, which Transmit cannot.
- Two-pane GUI, if you want one: `filezilla` ✅.
- CLI power user: `lftp` ✅ (mirroring, queues, segmented transfers).

**Recommend:** gvfs in Thunar for ad hoc, rclone for anything scripted. Skip a dedicated app.

### Containers and VMs

Have ✅: libvirt/QEMU/KVM, rootless Podman.

- ➕ **`virt-manager` ✅** (`programs.virt-manager.enable` ✅). The GUI for libvirt. Without it
  you are driving VMs by `virsh`. This is the obvious missing piece given libvirt is already
  enabled.
- ➕ **`distrobox` ✅** on top of the existing Podman: a full Ubuntu, Arch or Fedora userland
  integrated with your home directory. The escape hatch for when a project's install script
  assumes a normal distro. `boxbuddy` ✅ is its GUI.
- ➕ **`quickemu` ✅** builds a working Windows 11 VM in one command (`quickget windows 11`,
  then `quickemu`), including virtio drivers and a TPM. Fastest path to the stated
  Windows-in-a-VM goal.
- ➕ Container management: `lazydocker` ✅, `podman-tui` ✅, `dive` ✅ for image layers, `k9s` ✅
  if Kubernetes ever appears.

**GPU passthrough** deserves a note because you have unusually good hardware for it: an RTX
5080 plus an idle AMD iGPU. Passing the 5080 to a Windows guest and driving the Linux desktop
from the iGPU gives near-native Windows performance for Adobe or games. `looking-glass-client`
✅ removes the need for a second monitor. This is a project, not an afternoon: VFIO binding,
IOMMU group checks, and a rebuild to switch back. Worth it only if Adobe or Windows gaming
becomes a regular need.

`winapps` (runs individual Windows applications in seamless windows from a background VM, the
Parallels Coherence equivalent) is **not in nixpkgs**. It exists as a third-party flake.
Worth watching if Office or Adobe becomes a daily requirement.

**Explicitly not doing:** Parallels, VMware, Termius. Agreed and unnecessary; libvirt plus
Podman covers the ground with better tooling.

### Other dev gaps found

- ➕ **Database GUI: nothing installed.** Given the client and Supabase work this is a real
  gap. `beekeeper-studio` ✅ (lighter, nicer) or `dbeaver-bin` ✅ (universal, heavy, JDBC).
  CLI: `pgcli` ✅, `usql` ✅, `lazysql` ✅.
- ➕ **API client: nothing installed.** `bruno` ✅ (FOSS Postman, collections are files in git),
  `posting` ✅ (TUI), `xh` ✅ or `httpie` ✅ (CLI).
- ➕ **Terminal editor: nothing installed.** Matters the first time you SSH somewhere or edit
  a root-owned file. `helix` ✅ (batteries included, no config needed) or `neovim` ✅.
- ➕ **Git diffs:** `dev/git.nix` has neither `delta` ✅ nor `difftastic` ✅. Also `gh` ✅ for
  GitHub from the CLI, `gitui` ✅ beside lazygit ✅.
- ➕ **Nix workflow, all still unwired from the 06-21 doc:** `nh` ✅ (`programs.nh` ✅, better
  rebuild UX plus an integrated GC), `nix-output-monitor` ✅, `comma` ✅ + `nix-index` ✅ (run
  any binary once without installing it), `nix-tree` ✅ and `nix-du` ✅ (what is actually
  filling the store).
- ➕ **Data wrangling:** `jq` ✅, `yq-go` ✅, `miller` ✅, `duckdb` ✅, `csvlens` ✅, and
  `visidata` ✅ which is a full spreadsheet in the terminal and excellent for CSV work.
- ➕ **Documents:** `pandoc` ✅ (convert anything to anything), `typst` ✅ (LaTeX-quality
  output without LaTeX), `marp-cli` ✅ (markdown to slides), `presenterm` ✅ (slides in the
  terminal).
- ➕ **Misc:** `hyperfine` ✅ benchmarking, `watchexec` ✅ or `entr` ✅ file-watch triggers,
  `tokei` ✅ code stats, `asciinema` ✅ terminal recording.

---

## 21. Zoom and video calling

- **`zoom-us` ✅** native Linux client. Wayland screen sharing works through the xdg portals
  already wired by `programs.niri` ✅ (gnome and gtk portals confirmed live).
- Google Meet and Teams work in the browser, sharing through the same portals.
- FOSS: `jitsi-meet-electron` ✅, or meet.jit.si in a browser.
- Signal ✅ (if installed) does encrypted 1:1 and small group video. Discord ✅ already covers
  voice and screen share for its own use case.
- `element-desktop` ✅ if Matrix is ever of interest.

Note on behaviour, so it does not read as a bug: screen sharing on Wayland is
portal-mediated, so the first share in each session shows a source picker. That is the
security design, not a misconfiguration.

---

## 22. Unarchiving, and the CleanMyMac question

### Unarchiving (currently broken, see §0.2)

Fix, in one commit:

| Package | Nix | Why |
|---|---|---|
| xarchiver | `xarchiver` ✅ | The XFCE-native backend `thunar-archive-plugin` expects. Restores right-click Extract and Create in Thunar |
| p7zip | `p7zip` ✅ | 7z, and the widest format coverage of any single CLI tool |
| unzip, zip | `unzip` ✅, `zip` ✅ | The baseline that is currently absent entirely |
| unrar | `unrar` ✅ | RAR, unfree, and there is no free alternative that handles RAR5 |
| **unar** | `unar` ✅ | **Worth calling out.** This is The Unarchiver's engine. It handles Mac-created archives, non-UTF8 filename encodings, and formats the others choke on. Coming from macOS, this is the one you actually want |

`file-roller` ✅ or `kdePackages.ark` ✅ if you prefer a GNOME or KDE archive manager to
xarchiver. Either works with the Thunar plugin.

### CleanMyMac

**Verdict: it has no legitimate NixOS equivalent, and that is a feature rather than a gap.**

What CleanMyMac actually sold, mapped:

| CleanMyMac feature | On NixOS |
|---|---|
| Uninstall leftovers | **Cannot exist.** Remove a package from a module, rebuild, and nothing is left behind by construction |
| Cache and junk cleaning | ✅ `nix-collect-garbage` already runs weekly and generation-preserving. `nh clean` ✅ is a nicer front end |
| Disk visualisation | ✅ `gdu` and `filelight` installed. Add `nix-tree` ✅ and `nix-du` ✅ for the store specifically |
| Startup item management | `systemctl list-unit-files --state=enabled` and `systemd-analyze blame`. No third-party tool needed |
| Malware scan | ✅ The security suite you already built (osquery, auditd + LAUREL, store-verify, persistence, usbguard, opensnitch) is a far better answer than a consumer scanner. Add `vulnix` ✅ to scan the closure against CVEs and `lynis` ✅ for a hardening score |

Tools marketed as CleanMyMac-for-Linux (`stacer`, `bleachbit` ✅) are at best redundant here
and at worst delete files Nix owns. BleachBit is legitimate software; its job on this system
is close to empty.

**Genuine performance and utility additions:**

- `ananicy-cpp` ✅ (`services.ananicy` ✅): auto-nices foreground applications so a heavy build
  does not stutter the desktop. The most real of the "make it feel faster" options.
- `mission-center` ✅ or `resources` ✅: a modern Task Manager GUI beside btop ✅.
- `powertop` ✅, `s-tui` ✅: thermal and power behaviour. `stress-ng` ✅ for burn-in.
- `hotspot` ✅ and `bpftrace` ✅ when something is slow and you need to know why.

---

## 23. Filesystem tools and organisation

Current ✅: Thunar (with volman, archive plugin, tumbler thumbnails, gvfs), Filelight, gdu.

- ➕ **Duplicate finder: `czkawka` ✅.** The standout, GUI and CLI. Finds duplicate files,
  *similar* images, similar videos, similar music, broken files, empty directories, bad
  extensions. Nothing on macOS or Windows is this good and free. `rmlint` ✅ and `fclones` ✅
  are the CLI-first alternatives.
- ➕ **Instant filename search: `fsearch` ✅.** An explicit clone of the Windows "Everything"
  tool: indexed, instant, regex-capable. This is the honest answer to "Spotlight for
  filenames". `plocate` ✅ (`services.locate` with `package = pkgs.plocate` ✅) is the CLI
  version with a weekly index.
- ✅ **Bulk rename: you already have it.** Thunar ships `thunar-bulk-rename`: select files,
  press F2. `krename` ✅ if you want more power.
- ➕ **Compare and merge: `meld` ✅** for directory and file diffs.
- ➕ **`trash-cli` ✅** so `rm` mistakes are recoverable from the CLI and land in the same
  trash Thunar uses.
- Alternative file managers, if Thunar ever grates: `kdePackages.dolphin` ✅ is the most
  capable file manager on any platform (split panes, tabs, embedded terminal, real search).
  `nautilus` ✅ for GNOME-native. TUI: `yazi` ✅ (removed here in the 08-26 pass),
  `superfile` ✅. `spacedrive` ✅ is the new cross-platform Rust one and is still early.

**Filesystem-level:** you are on ext4, so `duperemove` ✅ and `compsize` ✅ do not apply (they
are btrfs tools). See §1b: btrfs or ZFS at the disko step would give local snapshots, which
is the one recovery mode ext4 cannot offer and which pairs directly with impermanence at §7
step 6.

---

## 24. Other tools worth knowing

Not asked about, all verified present in the pinned nixpkgs. Grouped by what they replace.

### Hardware and peripherals

| Tool | Nix | Replaces |
|---|---|---|
| OpenRGB | `openrgb` ✅ (`services.hardware.openrgb` ✅) | iCUE, Synapse, Aura. Vendor-agnostic RGB |
| CoolerControl | `coolercontrol` ✅ (`programs.coolercontrol` ✅) | Macs Fan Control. Fan curves and pump control, relevant with a 5080 |
| Ventoy / Impression | `ventoy` ✅, `impression` ✅ | balenaEtcher. Bootable USB writing |
| Deskflow | `deskflow` ✅ | One keyboard and mouse across machines (successor to Barrier and Synergy) |
| Piper | `piper` ✅ | Gaming mouse config, though yours are WebHID-configured already |
| Vial / VIA / QMK | `vial` ✅, `via` ✅, `qmk` ✅ | If the NuPhy ever runs QMK firmware |

### Security and privacy

`yubikey-manager` ✅ and `yubioath-flutter` ✅ if a hardware key is added (`security.pam.u2f`
for login and sudo 2FA). `veracrypt` ✅ for encrypted containers until LUKS lands at §7 step 5.
`wireshark` ✅, `nmap` ✅, `termshark` ✅, `mtr` ✅, `iperf3` ✅ for network work. `vulnix` ✅ and
`lynis` ✅ were both in the 06-21 doc and neither is wired. `firejail` ✅ for sandboxing
individual risky applications.

### Media

- `mpv` ✅ beside VLC. Better playback engine, fully scriptable. `celluloid` ✅ or `haruna` ✅
  for a GUI over it.
- `handbrake` ✅ transcoding GUI, `mkvtoolnix` ✅ container editing.
- `jellyfin` ✅ media server beside Immich ✅ (which is photos only). `navidrome` ✅ for music.
- `foliate` ✅ is a far nicer ebook reader than Calibre's viewer; Calibre stays for library
  management. Note it would also want a mime pin so it does not repeat the PDF problem.
- `freetube` ✅ YouTube without an account. `newsflash` ✅ RSS, the NetNewsWire equivalent.
- `upscayl` ✅ AI image upscaling.
- 🔀 Music streaming, none installed: `spotify` ✅, `tidal-hifi` ✅, `feishin` ✅ (Navidrome and
  Subsonic client), `nuclear` ✅.

### Audio production, beyond what is installed

- `reaper` ✅ is the serious recommendation if music becomes real work: a native Linux build
  (no Wine), a cheap personal licence, and the DAW most Linux audio people actually use.
- `bitwig-studio` ✅ native Linux, the closest thing to Ableton Live on this platform.
- `ardour` ✅ FOSS multitrack, the Pro Tools and Audition-multitrack answer.
- **`yabridge` ✅** runs Windows VST plugins natively inside Linux DAWs. This is the single
  thing that makes Linux audio production viable rather than theoretical.
- `carla` ✅ plugin host, `musescore` ✅ notation.

### Knowledge and writing

`zotero` ✅ reference manager. `anki` ✅ spaced repetition. `logseq` ✅ or `anytype` ✅ beside
Obsidian ✅ if the graph model appeals. **`espanso` ✅** (HM module `services.espanso` ✅) is a
text expander and the TextExpander replacement: genuinely useful for commit prefixes, trading
note templates and addresses.

### Local AI on the idle 5080

`ollama` ✅ (`services.ollama` ✅ with `acceleration = "cuda"`), `open-webui` ✅ front end,
`lmstudio` ✅, `aichat` ✅ CLI. Flagged in the 06-21 recommendations doc and still unwired. The
GPU is sitting there doing nothing between Resolve exports.

### Gaming beyond Steam

`heroic` ✅ (Epic and GOG), `lutris` ✅ (everything else), `bottles` ✅ (Wine prefix
management). `mangohud` ✅ + `goverlay` ✅ for overlay and FPS, `gamemode` ✅
(`programs.gamemode` ✅), `protonup-qt` ✅ for Proton-GE management. `sunshine` ✅ + `moonlight-qt`
✅ stream games from this machine to anything including an iPad, which is the Steam Link
replacement.

---

## 25. Suggested order

Nothing here is committed. This is the order that gets the most back per unit of risk.

**Batch 1, fixes (small, no preference calls):**
`xarchiver` + `p7zip` + `unzip` + `zip` + `unrar` + `unar` (§0.2), a PDF viewer plus the
`application/pdf` mime pin (§0.1, §11), `carlito` + `caladea` (§11), `ddcutil` +
`hardware.i2c.enable` (§8), `"KeepAwake"` added to the bar order (§6).

**Batch 2, high value, no preference calls:**
`pwvucontrol` + `easyeffects` (§19), `qalculate-gtk` (§14), `localsend` (§15), `virt-manager`
(§20), `atuin` + `zellij` (§13), `nvme-cli` + `smartmontools` + `services.smartd` (§1),
`czkawka` + `trash-cli` (§23), a terminal editor and a database GUI (§20).

**Batch 3, needs a decision first:**
Vaultwarden and what happens to the hosted Bitwarden account (§4). Which chat applications
(§7, §21). Phone ecosystem, which decides KDE Connect versus libimobiledevice (§2). Whether
Adobe or Office genuinely require the Windows path (§17, §20). Music streaming (§24).

**Batch 4, projects rather than installs:**
The screenshot pin-to-screen tool (§9). The storage layout decision, which belongs with §7
step 3 (§1b). Ollama on the 5080 (§24). GPU passthrough (§20).
