# 2026-08-13_macos-app-migration.md: application and capability gap map for full-time Linux

_Snapshot: 2026-08-13._

> _2026-09-04: the storage premises below are settled. The root is btrfs on LUKS2, opened
> by the TPM, under Secure Boot since the 2026-09-03 reinstall, which closes "raise btrfs
> at the disko reinstall" (2.2), "finishing LUKS at step 5" (20.1) and "`veracrypt` until
> LUKS lands" (20.3). Impermanence, "the structural fix" in 19.4, was declined on
> 2026-09-04 (`2026-09-04_impermanence.md`)._

> The working map for finishing the macOS to NixOS migration. One section per application
> or capability, each with a verdict, the Linux answer, the alternatives considered and
> rejected, and the Nix wiring needed.
>
> This is **advice, not committed work**, in the same spirit as
> `2026-06-21_recommendations.md`. The committed roadmap is still `2026-08-19_staged-rollout.md`.
> Structural and convention questions live in `future-considerations.md`.
>
> **What "verified" means here.** Every package attribute and NixOS/Home Manager option
> path was resolved against the pinned nixpkgs in `flake.lock`. Every "already installed"
> claim was checked against the running system rather than the module tree. Behavioral
> claims about Noctalia were checked by reading the installed shell's QML. Where something
> is reported broken, the command that proves it is quoted. Claims that could not be
> verified locally are marked as such.

## Legend

| Mark | Meaning |
|---|---|
| ✅ HAVE | Installed and working on this machine |
| ⚠️ BROKEN | Installed but non-functional as configured |
| ➕ GAP | Nothing installed, recommendation follows |
| 🔀 CHOICE | Needs a preference call before wiring |
| ❌ NONE | No Linux equivalent, honest workaround given |

## Contents

1. [Fix these first](#1-fix-these-first)
2. [Hardware and storage](#2-hardware-and-storage)
3. [Phone, sync, and the end of iCloud](#3-phone-sync-and-the-end-of-icloud)
4. [Continuity: clipboard, OTP autofill, and what is actually gone](#4-continuity-clipboard-otp-autofill-and-what-is-actually-gone)
5. [Email, contacts, calendar](#5-email-contacts-calendar)
6. [Passwords](#6-passwords)
7. [Creative work (Adobe)](#7-creative-work-adobe)
8. [Microsoft, Office, and Teams](#8-microsoft-office-and-teams)
9. [PDF](#9-pdf)
10. [Fonts](#10-fonts)
11. [Sound](#11-sound)
12. [Display management](#12-display-management)
13. [Screenshots and screen annotation](#13-screenshots-and-screen-annotation)
14. [Desktop shell audit: Noctalia, keybinds, clipboard](#14-desktop-shell-audit-noctalia-keybinds-clipboard)
15. [The System Settings walkthrough](#15-the-system-settings-walkthrough)
16. [Browsers, extensions, and using the browser less](#16-browsers-extensions-and-using-the-browser-less)
17. [Shell and terminal](#17-shell-and-terminal)
18. [Dev tools, SFTP, containers, Windows](#18-dev-tools-sftp-containers-windows)
19. [Files, archives, and system utilities](#19-files-archives-and-system-utilities)
20. [Security, device tracking, and remote access](#20-security-device-tracking-and-remote-access)
21. [This repo's own toolchain](#21-this-repos-own-toolchain)
22. [Other tools worth knowing](#22-other-tools-worth-knowing)
23. [Messaging](#23-messaging)
24. [Suggested order](#24-suggested-order)

---

## 1. Fix these first

Both found by checking the live system. Both small.

### 1.1 ⚠️ PDFs open in Calibre's ebook reader

```
$ xdg-mime query default application/pdf
calibre-ebook-viewer.desktop
```

`desktop/mime.nix` pins images, markdown, audio, video and directories, and never mentions
PDF. Calibre is the only claimant, so it wins.

To be precise about the scope: the browser renders PDFs perfectly well, so you are not
without a viewer. What you lack is a sane default handler and any annotation, form-filling
or page-manipulation tooling. Fix both in §9. (Written when two browsers were installed;
since 2026-08-23 it is Chrome alone, which changes nothing here.)

### 1.2 ⚠️ ~~Thunar's archive plugin has no backend, and no archive tooling exists~~

**Superseded:** Dolphin is the GUI file manager (`desktop/dolphin.nix`). Ark is the archive
manager. Thunar is gone.

~~`desktop/thunar.nix` installs `thunar-archive-plugin`, which is a front end only. Nothing
implements it, and the system has no archive tooling at all:~~

```
xarchiver MISSING   file-roller MISSING   ark MISSING
unzip MISSING       zip MISSING          7z MISSING     unrar MISSING
bsdtar MISSING      python3 MISSING      gio MISSING
```

~~Right-click "Extract Here" silently does nothing, and a downloaded `.zip` cannot be opened
from the GUI or the shell by any means. `tar` and `zstd` are the only archive tools present.
Fix in §19.~~

---

## 2. Hardware and storage

### 2.1 Samsung Magician: not applicable, there is no Samsung drive

```
nvme0n1  T-FORCE TM8FPZ002T       1.8T    (TeamGroup)
nvme1n1  WDC WDS100T2B0C-00PXH0   931.5G  (WD Blue SN550, the NixOS root)
sda      WDC WD40EZAZ-19SF3B0     3.6T    (WD Blue HDD)
```

TeamGroup and WD are in Samsung's position: consumer SSD utilities are Windows-only, and
Samsung ships a Linux CLI only for datacenter drives. The vendor-tool question collapses
into the standard tools, which are better than any of them.

| Magician function | Linux answer | Nix |
|---|---|---|
| Health, wear, temperature, SMART | `smartctl -a`, `nvme smart-log` | `smartmontools`, `nvme-cli` |
| GUI for the above | GSmartControl | `gsmartcontrol` |
| Scheduled self-tests and alerts | smartd | `services.smartd.enable` |
| TRIM | already weekly | ✅ `base/fstrim.nix` |
| Secure erase, sanitize | `nvme format`, `nvme sanitize` | `nvme-cli` |
| Over-provisioning | namespace resize | `nvme-cli` |
| Drive cloning | `dd`, or Clonezilla from USB | in base |

**Firmware is the real gap.** Consumer TeamGroup and WD drives are generally not on LVFS, so
`fwupd` (live via Airlock's firmware door) will not see them. `nvme fw-download` plus
`nvme fw-commit` can flash an extracted image, but that is unsupported by both vendors and a
bricking risk. The supported path is the vendor's bootable ISO written with `impression` or
`ventoy`. Check `fwupdmgr get-devices` first; if a drive appears there, use
`airlock firmware-apply` instead.

### 2.2 Storage layout, and 5.4 TB doing nothing

```
nvme1n1p2  930G  ext4  /        <- NixOS, on the 1TB WD
nvme0n1p3  1.8T  ntfs  (none)   <- labelled "Windows", unmounted
nvme0n1p4  18.8G ntfs  (none)   <- labelled "Recovery"
nvme0n1p2  500M  vfat  (none)   <- labelled "SYSTEM", an EFI System partition
sda2       3.6T  ntfs  (none)   <- labelled "WD Blue", unmounted
```

The partition labels confirm it: **there is a complete Windows installation on the larger,
faster NVMe**, and the OS is running from the smaller one. Three decisions follow.

1. **The Windows install is an asset.** It is either a dual boot to preserve, a guest to
   convert (`virt-v2v`, or point a libvirt guest at the partition), or 1.8 TB to reclaim.
   It changes the answers in §7, §8 and §18: you may not need to build a Windows VM at all.
2. **The 4TB HDD is the obvious media tier**, and this is no longer speculative: it is the
   media vault, planned in `subsystems/storage/2026-08-16_media-vault-plan.md`. Setting it
   up (LUKS + btrfs, then `my.services.restic.hdd1Path`) is a prerequisite for landing
   the migrated bulk anywhere permanent, and Immich's library will grow into it too.
3. ~~**The README ground-truth table said "single NVMe, ext4 root and vfat /boot".** Wrong on both counts.~~
   Fixed 2026-08-16: §2 now lists all four disks and marks the root NVMe unencrypted.

Worth raising at the `2026-08-19_staged-rollout.md` step 3 disko reinstall: ext4 cannot snapshot. btrfs or ZFS would give
local point-in-time rollback, which is the one recovery mode restic cannot provide (instant,
local, pre-`rm`) and which pairs directly with impermanence at step 6.

---

## 3. Phone, sync, and the end of iCloud

**Verdict: switch to Android, specifically a Pixel running GrapheneOS. You have already
built most of the server side, and the iPhone is the only component that cannot
participate.**

### 3.1 What already exists

| iCloud service | Replacement | Status |
|---|---|---|
| iCloud Photos | **Immich** | ✅ running, has an Android app with background backup |
| iCloud Drive | **Syncthing** | ✅ running, already paired to the phone |
| iCloud Keychain | **Vaultwarden** + Bitwarden clients | §6. Extension already force-installed in both browsers |
| Notes | **Obsidian + Syncthing** | ✅ running |
| Find My | **Tailscale** | ✅ running. See §20 |
| Device backup | SeedVault into a Syncthing folder | Built into GrapheneOS |
| Music | `navidrome` + Feishin or Symfonium | Optional |
| **Contacts and Calendar** | **Radicale** + DAVx5 + Thunderbird ✅ | ➕ **the one missing server** |

### 3.2 The one gap: a CardDAV/CalDAV server

`radicale` ✅ has a NixOS module at `services/networking/radicale.nix`. It is small, it does
contacts and calendars, and it fits how this config already builds: one discrete service per
concern. Bind it to the tailnet like Vaultwarden, and back its collection directory up with
restic.

Alternatives: `davis` ✅ (a Baikal-style web UI over sabre/dav, NixOS module exists),
`baikal` ✅.

**Do not use Nextcloud here.** It would duplicate Immich and Syncthing badly and leave three
services each half-owning your files. The one-box appeal is real and the overlap cost is
worse.

### 3.3 The phone

GrapheneOS on a Pixel is the answer to "I want to control my devices". Concretely, versus an
iPhone:

- **Real background services**, so KDE Connect works continuously instead of foreground-only.
- **Real filesystem access**, so Syncthing runs as a proper sync client rather than a
  manual export.
- **Sandboxed Google Play** as an ordinary unprivileged app, or no Google services at all.
- **Verified boot with your own signing keys**, which no other Android distribution offers.
- Every workaround in §4 stops being a workaround.

Alternatives: CalyxOS (friendlier, less hardened), LineageOS (widest device support, weakest
security posture), /e/OS (most turnkey, most opinionated).

Desktop-side tooling: `android-tools` ✅ (adb, fastboot), `scrcpy` ✅ (mirror and control the
phone from the desktop), `universal-android-debloater` ✅.

If the iPhone stays for a while: `libimobiledevice` ✅ + `ifuse` ✅ +
`services.usbmuxd.enable` ✅ lets it mount so photos and files are reachable through gvfs ✅
in Dolphin. iCloud exposes CalDAV and CardDAV, so Thunderbird can subscribe with an
app-specific password even before the switch.

---

## 4. Continuity: clipboard, OTP autofill, and what is actually gone

The small integrations are Apple's real moat. They split into three buckets, and being clear
about which is which saves chasing the unfixable.

### 4.1 Universal Clipboard

**Android: solved.** `kdePackages.kdeconnect-kde` ✅ or `valent` ✅ (the GTK reimplementation,
a better fit beside a GTK desktop than pulling KDE Frameworks) do bidirectional clipboard
sync automatically, plus notification mirroring, SMS, and file transfer.

**iPhone: partially.** KDE Connect does have an iOS client and lists shared clipboard as a
feature, but iOS forbids background services so it is foreground-only and unreliable. The
pattern that actually works on iOS is **an iOS Shortcut plus a small local daemon**, bound to
Back Tap or the Action Button: you tap, the clipboard lands on the desktop. Deterministic
rather than automatic. Clipperd and UniClipboard both work this way and **neither is in
nixpkgs**, so that route means packaging it yourself.

The pragmatic version most people settle on is Telegram Saved Messages, and Telegram is
already recommended in §22.

### 4.2 OTP autofill: replace the mechanism, do not replicate it

macOS autofilled codes out of Messages and Mail. With an iPhone on Linux there is no SMS
access at all, so that specific trick is dead and unfixable.

It is also the wrong target. **Move 2FA off SMS and email onto TOTP and passkeys in the
password manager**, and the browser extension fills them. One action fills username, password
and code together, which macOS never did.

- **This already half-works here.** `chrome.nix` force-installs the Bitwarden extension
  through enterprise policy. Put TOTP seeds in the vault and autofill starts working.
  Vaultwarden (§6) unlocks TOTP for free. (`firefox.nix` did the same until 2026-08-23; with
  one browser left there is one policy file to maintain instead of two.)
- KeePassXC route: KeePassXC-Browser has had automatic TOTP fill since 1.8.12 and passkey
  support since 1.9.0.2. But `keepassxc.nix` is package-only, so unlike Bitwarden its
  extension is not force-installed. That is the wiring gap if you switch.
- **Passkeys are the endgame.** No code to fill at all.
- Email-only codes stay manual. Thunderbird receives them, you copy them.

### 4.3 The three buckets

**Solved, sometimes better than macOS.** Clipboard history (cliphist ✅), OTP via TOTP and
passkeys, file transfer (LocalSend, which beats AirDrop for cross-platform), notification
mirroring on Android.

**Blocked by Apple, not by Linux.** iPhone clipboard automation, SMS access, iMessage. These
fail identically on Windows. No Linux tool fixes a client-side restriction on the phone.

**Genuinely gone.** Handoff, Continuity Camera, AirPods auto-switching, Sidecar. Nothing
replicates these.

### 4.4 iMessage and FaceTime specifically

**FaceTime works partially today.** Since iOS 15 a FaceTime *link* can be joined from Chrome
or Edge on Linux. You can join, not initiate. Chrome is already installed ✅.

**iMessage requires a Mac in the loop.** `bluebubbles` ✅ is packaged and works, and requires
an always-on Mac running its server. Beeper's bridge has been repeatedly broken by Apple.
The recommendation is to migrate the conversation to Signal, WhatsApp or Telegram, because
Apple has broken every bridge that did not involve real Apple hardware and will keep doing
so.

### 4.5 One Wayland papercut in the same category

`wl-clip-persist` ✅. On Wayland the clipboard lives in the source application, so copying
something and closing the app leaves the clipboard empty. macOS never did this and it will
bite weekly. One package, belongs in `niri-clipboard.nix` beside cliphist.

---

## 5. Email, contacts, calendar

**Verdict: Thunderbird is correct and covers all three. One caveat.**

✅ Installed. Mail, calendar (built in since 102), contacts over CardDAV. It handles the
iCloud CalDAV/CardDAV case in §3 and will handle Radicale afterwards.

**The caveat is Microsoft Exchange.** Thunderbird's native EWS support is recent and still
maturing. If work mail is Microsoft 365 and EWS misbehaves, `evolution` ✅ plus
`evolution-ews` ✅ is the reliable path and has been for a decade. Move that one account
rather than fighting Thunderbird.

Alternatives: `geary` ✅ (light, no calendar), `kdePackages.kontact` (full PIM, heavy). CLI
stack: `vdirsyncer` ✅ + `khal` ✅ + `khard` ✅, with `aerc` ✅, `neomutt` ✅ or `himalaya` ✅.
Genuinely good and a large time investment; only worth it to script against your mail.

---

## 6. Passwords

**Verdict: Vaultwarden. It answers "FOSS, free, local, all of Bitwarden's features" exactly,
and you already own both halves of the setup.**

`vaultwarden` ✅ with a NixOS module at `services.vaultwarden` ✅.

It is an AGPL Rust reimplementation of the Bitwarden **server** API. Every official Bitwarden
client keeps working: browser extensions, desktop, mobile, CLI. The data lives on your
machine. Because it is a reimplementation, **every paid Bitwarden feature is free**: TOTP,
attachments, emergency access, organizations, hardware key 2FA, audit logs.

So the answer is not a different password manager. It is the same client software talking to
your own server.

**Operational shape:**

- `services.vaultwarden`, or rootless Podman ✅.
- **Bind it to the tailnet only** ✅. Never public. This is the one non-negotiable rule.
- Back up the SQLite database and attachments through restic. A password server without a
  backup is worse than a hosted account.
- Mobile clients accept a custom server URL, so the phone works over Tailscale.

**Keep KeePassXC ✅ as the offline vault.** It is installed and already Syncthing-synced. Its
job changes to break-glass: the credentials you need when the network, the tailnet or
Vaultwarden itself is down. That means the Vaultwarden admin token, the B2 keys, and the sops
age key. A vault with a server dependency needs a vault without one behind it.

**This supersedes the current plan.** The README layout tree describes `passwords/` as "bitwarden.nix
(current) + keepassxc.nix (migration target)". The better end state is Vaultwarden as the
daily driver with the Bitwarden clients you already use, KeePassXC as the cold copy, and the
hosted account closed.

Also considered: `pass` ✅ / `gopass` ✅ (GPG, CLI-native, weak mobile and browser story),
`rbw` ✅ (Rust Bitwarden CLI, pairs well with Vaultwarden), `goldwarden` ✅. Padloc and
Passbolt are team-oriented with no advantage for one person.

---

## 7. Creative work (Adobe)

**Verdict: no Adobe application runs supported on Linux. The FOSS stack covers most of it and
you already have most of the stack.**

| Adobe | Replacement | Status |
|---|---|---|
| Photoshop | GIMP, Krita, Pinta. Photopea (web) for PSD | ✅ all three |
| Illustrator | Inkscape | ✅ |
| Premiere Pro | DaVinci Resolve. `kdePackages.kdenlive`, `shotcut` as lighter FOSS | ✅ Resolve |
| Dimension, 3D | Blender | ✅ |
| Audition (editing) | Audacity | ✅ |
| **Lightroom** | `darktable` (catalog + RAW) or `rawtherapee` | ➕ **GAP** |
| **InDesign** | `scribus` | ➕ **GAP** |
| **Bridge** | `digikam` | ➕ **GAP** |
| **Audition (multitrack)** | `ardour`, or `reaper` (proprietary, cheap, native) | ➕ **GAP** |
| Acrobat | §9 | ➕ GAP |
| After Effects | Blender compositor and VSE. `natron` ✅ is not a real replacement | ❌ |
| XD | Penpot (web or self-hosted), Figma (web) | ❌ native |
| Animate | `synfigstudio` ✅ | partial |
| Substance | Blender shader nodes | ❌ |

**Photography is the biggest hole.** Immich ✅ stores photos and edits none of them. There is
no RAW editor at all. `darktable` is the recommendation: non-destructive, catalog-based,
OpenCL accelerated on the 5080, and the genuine Lightroom analogue.

**Running actual Adobe:** Photoshop CC up to roughly 2021 can be coaxed through `bottles` ✅
and breaks on updates, with no GPU acceleration; the Creative Cloud installer does not work
and everything else fails. Do not build a workflow on it. If Adobe is required, that is the
strongest argument for the Windows path in §18, and there is already a Windows install on
the 2TB drive (§2.2).

---

## 8. Microsoft, Office, and Teams

**Teams.** Microsoft killed the native Linux client in 2023. Two working paths: the **Teams
PWA in Chrome or Edge**, which is what Microsoft officially recommends and which screen-shares
correctly through the portals `programs.niri` ✅ already wires; or `teams-for-linux` ✅, an
Electron wrapper with a tray icon.

**Office**, ranked by fidelity:

| Rank | Option | Notes |
|---|---|---|
| 1 | Office on the web | Free, real Microsoft rendering, fine for review and light edits |
| 2 | **`onlyoffice-desktopeditors` ✅** | **The recommendation.** Best OOXML fidelity of any Linux suite, Ribbon-clone UI so muscle memory transfers, round-trips files LibreOffice mangles |
| 3 | LibreOffice ✅ | Better for ODF and deeper in its own features, worse at complex Office round-trips |
| 4 | Windows, VM or the existing install (§2.2) | The last mile |

**What does not work outside Windows:** Excel VBA of any complexity, Power Query and Power
Pivot, Access, Publisher, Visio (use `drawio` ✅ or `dia` ✅), and .pptx with exotic
animations.

**OneDrive:** `rclone` ✅ for scripted sync, `onedriver` ✅ for a FUSE mount with on-demand
download that behaves like the real client. Google Drive: `rclone` ✅,
`google-drive-ocamlfuse` ✅, or `celeste` ✅ for a GUI.

---

## 9. PDF

🔀 **Choice.** Preview did several jobs; pick by which ones you actually did.

| Option | Nix | Best for |
|---|---|---|
| **Papers + PDF Arranger** | `papers` ✅ + `pdfarranger` ✅ | **Recommended default.** Papers is GNOME's Evince successor: GTK4, Wayland-native, matches Loupe (Thunar is no longer the FM). Views, highlights, annotates, fills forms. PDF Arranger does the merge, split, rotate and reorder Preview did by dragging thumbnails |
| Okular | `kdePackages.okular` ✅ | Most complete Preview replacement: full annotation, forms, digital signing, stamps. Costs KDE Frameworks in the closure and looks foreign beside the GTK apps |
| Zathura | `zathura` ✅ | Keyboard-driven, vim keys, no annotation. Reading papers, not working on documents |
| Xournal++ | `xournalpp` ✅ | Handwriting and freehand markup, best with a tablet |
| Sioyek | `sioyek` ✅ | Research reading, strong cross-reference navigation |

CLI companions worth having regardless: `ocrmypdf` ✅ (adds a text layer to a scan, Preview's
OCR), `qpdf` ✅ (split, merge, encrypt, repair), `poppler-utils` ✅ (`pdftotext`, `pdfimages`).

**Whichever you pick, pin `application/pdf`** in `desktop/mime.nix` beside the hand-pinned
block, or Calibre keeps winning (§1.1).

---

## 10. Fonts

**Verdict: `font-manager` ✅ is the Font Book equivalent. Understand the split first.**

Fonts come from two places and only one is GUI-manageable:

| Source | Mutable | Managed by |
|---|---|---|
| `fonts.packages` in `desktop/fonts.nix` | No, store-owned | Nix. font-manager can view, never disable |
| `~/.local/share/fonts` | Yes | font-manager fully: install, preview, enable/disable, collections, compare |

That is §6.3's authored-versus-app-managed rule applied to fonts. A font the config depends on
(the Nerd Font behind the prompt) stays declared. A font downloaded for one project is
app-managed. Font Book only ever operated on the second bucket.

`gnome-font-viewer` ✅ if you only want preview and install. `fontforge` ✅ to edit.

**One real gap.** Calibri and Cambria have no metric-compatible substitute:

```
$ fc-match Calibri  ->  DejaVuSans.ttf
$ fc-match Cambria  ->  DejaVuSerif.ttf
```

DejaVu has different metrics, so any Word document using modern Office defaults reflows in
LibreOffice: wrong line breaks, wrong page count. `carlito` ✅ and `caladea` ✅ are the
metric-compatible free substitutes, a two-line addition. Arial and Times already resolve
correctly to Liberation ✅.

`corefonts` ✅ ships genuine Arial, Times New Roman, Georgia and Verdana if exact rendering
matters. macOS fonts (SF Pro, Menlo, Helvetica Neue) are licensed to macOS and not
redistributable.

---

## 11. Sound

### 11.1 What the graph actually looks like

```
Sinks    Ryzen ALC897 Analog Stereo   [default, vol 0.79]
         GB203 HDMI Digital Stereo    [the 5080 -> LG panel]
Sources  Ryzen ALC897 Analog Stereo   [the only real input]
Filters  capture.rnnoise_source -> rnnoise_source  [loaded, passive, idle]
Clock    48000 Hz, quantum 1024, min 32, max 2048
```

PipeWire 1.6.8, rtkit ✅, the RNNoise chain from `audio/mic-denoise.nix` working exactly as
its header describes, no xruns on active streams.

### 11.2 ➕ The one-line gap: JACK is off

`audio/pipewire.nix:15` has `# jack.enable = true;` commented out. There is no `libjack` and
no `pw-jack`. Meanwhile `my.production.enable = true` ships LMMS, Audacity and Furnace, all of
which have JACK backends, and any DAW added later (Ardour, Reaper, Bitwig) assumes JACK
exists.

`services.pipewire.jack.enable = true` provides a JACK server through PipeWire with no second
daemon and no session juggling. **Do this before anything else in this section.** It unblocks
the production suite that is already enabled.

### 11.3 What Noctalia covers, precisely

| Capability | Noctalia |
|---|---|
| Master volume, OSD, media keys | ✅ |
| Output and input device selection | ✅ |
| Microphone toggle | ✅ |
| **Per-application volume** | ✅ yes. `Modules/Panels/Audio/AudioPanel.qml` has an Applications tab over `appStreams` with per-app icons and track labels |
| **Per-application output routing** | ❌ no. No stream-to-sink move exists |
| **EQ or DSP** | ❌ no |

So the gap is narrower than "Noctalia is not a mixer". It does volume; it does not do routing
or processing.

### 11.4 EasyEffects and the rest, in order

1. **`services.pipewire.jack.enable = true`** as above.
2. **`pwvucontrol` ✅** for per-app **routing**: move Firefox to HDMI while Godot stays on the
   analog output. Also exposes device profiles and port selection, which nothing else does.
   With two sinks live this comes up. (`pavucontrol` ✅ is the older PulseAudio-era equivalent.)
3. **`easyeffects` ✅**, HM module `services.easyeffects` ✅, homeManager class per §6. A
   PipeWire effects host running LV2 chains through virtual nodes.
   - **Worth having:** parametric EQ with **per-device autoload** (one preset for the analog
     out, another for HDMI, switched automatically); **AutoEQ headphone presets**, which are
     measured correction curves per headphone model and the single most audible improvement
     available for free; a convolver for room correction; compressor, limiter, loudness,
     crossfeed.
   - **The interaction that matters here.** `mic-denoise.nix` builds a *separate passive*
     source (`rnnoise_source`) that only voxtype targets, via a `stream.rules` retarget.
     EasyEffects' input chain wraps the *default* source instead, so they do not collide out
     of the box. They will collide if you enable EasyEffects' own RNNoise ("Noise Reduction")
     while anything records from `rnnoise_source`: double processing makes speech sound
     underwater. The existing chain is also deliberately tuned (VAD threshold 0, so it never
     gates word onsets, which the module says was hurting dictation accuracy) and EasyEffects
     does not expose that the same way.
   - **So: use EasyEffects for output only, leave the input chain alone.** If you want mic
     processing for calls specifically, that is a second preset and deserves a comment at the
     toggle.
   - **Latency:** it inserts a virtual sink ahead of the real one. Inaudible at quantum 1024
     for music and games, real nonetheless, and the reason to bypass rather than uninstall
     when tracking.
4. **`qpwgraph` ✅** patchbay (`helvum` ✅ is lighter). With a filter chain and three ALSA
   devices already live, this is how you see routing instead of guessing.
5. **`alsa-utils`.** There is no `alsamixer`, `amixer` or `speaker-test` on this machine. On a
   Realtek ALC897 the mic boost and jack retasking live in ALSA controls nothing above
   exposes.

`pw-top` ✅ is already installed, which is what you want for xrun hunting.

If audio becomes real work: `musnix` for realtime tuning, `reaper` ✅ or `ardour` ✅ for a DAW,
`bitwig-studio` ✅ as the Ableton analogue, **`yabridge` ✅** to run Windows VST plugins
natively (this is what makes Linux audio viable rather than theoretical), `carla` ✅ as a
plugin host, `musescore` ✅ for notation.

### 11.5 The honest hardware note

The only input is the motherboard's ALC897 analog mic jack. That is the weakest link in the
chain and no DSP fixes it; RNNoise is currently compensating for a cheap onboard codec. A USB
mic, or an interface for XLR, outclasses every software change listed here.

### 11.6 Media control across all players

Separate concern from §11.3, which is about volume. This is about transport: play, pause,
skip, and seeing what is playing where.

**Nothing on this machine controls media globally.** `config.kdl` binds
`XF86AudioRaiseVolume`, `XF86AudioLowerVolume` and `XF86AudioMute` to `wpctl`, and **zero**
transport keys. The keyboard's play, next and previous keys do nothing at all.

**What Noctalia actually does**, since the mini widget understates it:

- `MediaMini` follows exactly one player, whichever "most recently mattered" (anything
  actively playing wins, then `audio.preferredPlayer`, then first to register). That is by
  design, and `noctalia-media.nix` documents it.
- The **Media panel is better than the widget**: `MediaPlayerPanel.qml` carries a player
  dropdown that repeats over every available player and switches on click. It is
  `visible: getAvailablePlayers().length > 1`, so with a single player running it is hidden
  entirely, which is why the shell looks like it cannot handle more than one. Open a second
  player and the picker appears.
- So Noctalia gives **one player at a time with a switcher**, not a simultaneous view.

**There is no packaged GUI that shows and controls every player at once.** Checked against
the pinned nixpkgs: `mpris-timer` ✅ is a timer, `ymuse` ✅ and `plattenalbum` ✅ are MPD
clients. Multi-player control on Linux is either CLI or built into the shell, and Plasma's
applet and the GNOME extension are the only shell implementations, neither usable here.

**The missing piece is `playerctl` ✅, and it is not installed** despite being recommended
elsewhere in this document.

- `playerctl -a play-pause` acts on **every** player at once, which is the "control all media"
  request in its simplest form. `-p <name>` targets one, `playerctl -a metadata` lists
  everything currently registered.
- The package also ships **`playerctld`**, a daemon that tracks the most recently active
  player and makes it a stable target. That is the fix for media keys hitting the wrong
  application, which is the usual reason people give up on them.
- Binding `XF86AudioPlay`, `XF86AudioNext` and `XF86AudioPrev` in `config.kdl` alongside the
  existing volume keys is the actual gap to close, and it works regardless of which window
  has focus.

**If you genuinely want every player visible and controllable simultaneously, that is a
Noctalia plugin**, and it is a small one. `MediaService` already enumerates
`Mpris.players.values` and already exposes `getAvailablePlayers()`; the panel simply narrows
that to `currentPlayer`. A panel that repeats over the full list with per-player transport
controls is a modest amount of QML against an API that already exists, and it follows the
same pattern as the lane-rename, tray-order, lock-clock and backup-status plugins.

**Order:** install `playerctl` and bind the transport keys first, because that is a real
missing capability rather than a preference. Try the existing panel picker with two players
running. Build the plugin only if switching turns out not to be enough.

---

## 12. Display management

**Verdict: mostly solved. One package unlocks the missing piece.**

| BetterDisplay job | Status |
|---|---|
| **Hardware brightness over DDC/CI** | ➕ **the gap, see below** |
| HiDPI and scaling | ✅ niri natively; see `subsystems/device-management/` |
| Virtual displays | ✅ vkms in `niri-desktops` |
| Per-display color | sRGB clamp work, off by choice. Real fix is color-management-v1 in niri |
| Night shift | ✅ `noctalia-nightlight.nix` |
| Monitor input switching | Free with the fix below (`ddcutil setvcp 60`) |

**The fix: `ddcutil` ✅ plus `hardware.i2c.enable = true` ✅.** Highest value per line in this
document. Noctalia's `BrightnessService.qml` already probes for `ddcutil`:

```
Services/Hardware/BrightnessService.qml:26:      methods.push("ddcutil");
```

The Brightness bar widget, OSD and Display settings tab are written and waiting. Installing
`ddcutil` and enabling i2c makes DP-3's hardware backlight controllable from the bar.

Note the mechanism, because it is not the obvious one: `hardware.i2c.enable` creates the `i2c`
group but adds nobody to it, and does not need to. Its udev rule tags the devices
`TAG+="uaccess"`, which grants access to any locally-seated user. No group membership needed
on this machine.

`ddcui` ✅ adds a full control panel over the same protocol (contrast, color temperature,
input source) if the bar widget is not enough. `nwg-displays` ✅ or `wdisplays` ✅ for GUI
output arrangement, `kanshi` ✅ or `shikane` ✅ for automatic per-dock display profiles, both
of which matter the moment a laptop enters the fleet.

---

## 13. Screenshots and screen annotation

### 13.1 CleanShot X parity

Current stack ✅ in `niri-screencapture.nix`: grim, slurp, satty, tesseract,
gpu-screen-recorder (NVENC), kooha.

| CleanShot feature | Status | Answer |
|---|---|---|
| Region, window, full capture | ✅ | grim + slurp |
| Annotate | ✅ | satty |
| OCR from a capture | ✅ | tesseract |
| Screen recording | ✅ | gpu-screen-recorder, kooha |
| **Pin capture on top** | ➕ | No packaged tool. Pipe to `imv` ✅ or `swayimg` ✅ with a niri window rule to float and keep above. ~15 lines, matches how this repo solves things |
| **Self-timer** | ➕ | `sleep N && grim`, needs a keybind |
| **GIF export** | ➕ | `gifski` ✅ plus `wf-recorder` ✅. gpu-screen-recorder does not do GIF |
| Scrolling capture | ❌ | No Wayland equivalent. Firefox and Chrome both have built-in full-page screenshot |
| Cloud upload | ❌ | Skip, or a script to your own bucket |
| Recent-captures overlay | ➕ | A Noctalia widget. Real work, not a package |

All-in-one alternatives: `flameshot` ✅ (Wayland support under niri is poor), `ksnip` ✅ (Qt,
delay and annotation in one UI). Neither beats what is wired; the gaps above are cheaper.

### 13.2 Screen brush

`gromit-mpx` ✅ is the canonical on-screen annotation tool: hotkey toggles draw mode, draw over
anything, undo, clear. Built for presentations.

**Caveat:** it is X11. Under niri it runs through xwayland-satellite ✅ and can only draw over
the XWayland layer, not native Wayland surfaces. Test against the apps you present from before
depending on it live. `wl-mirror` ✅ mirrors an output if you would rather draw on a copy.

---

## 14. Desktop shell audit: Noctalia, keybinds, clipboard

### 14.1 Noctalia coverage found by reading the installed shell

**Already there and unused:**

- **`KeepAwake` widget** plus `Services/Power/IdleInhibitorService.qml`. This is Amphetamine,
  shipped, and not in `noctalia-bar-order.nix`. Adding `"KeepAwake"` to the widget list is the
  whole change. It is currently moot because `my.power.preventIdle.enable = true` keeps the
  machine awake unconditionally, and that policy is worth reconsidering: an explicit toggle
  beats a blanket one, especially once this config reaches a laptop.
- Bar widgets available and unused: `PowerProfile`, `SystemMonitor`, `DarkMode`,
  `KeyboardLayout`, `LockKeys`, `VPN`, `Taskbar`, `WallpaperSelector`.
- `CalculatorProvider.qml` in the launcher, so typing arithmetic into `Mod+Space` already
  answers it. See §22 for where a real calculator still helps.

**Not there:** no do-not-disturb or focus mode anywhere in the shell. See §15.

Standalone alternatives if Noctalia is ever dropped: `wlinhibit` ✅, `caffeine-ng` ✅, or
`systemd-inhibit <command>`, which is built in.

### 14.2 Keybinds

97 bindings defined in `config.kdl`. The window-switching family:

| Bind | Action | Origin |
|---|---|---|
| `Alt+Tab` | Searchable window switcher, this desktop | macOS Cmd+Tab, matched by physical key position |
| `Alt+Grave` | Visual app-window switcher with live previews | GNOME Alt+backtick |
| `Mod+Grave` | Cycle the focused app's windows, silent, compositor-side | macOS Cmd+backtick |

`Mod+Grave` and `Alt+Grave` are two bindings for conceptually the same action, one silent and
one with UI. Nothing is broken and both work, but the distinction is easy to forget. Either
pick one or make the difference explicit in `noctalia-keybind-cheatsheet.nix`.

The `Mod+C` / `Mod+V` / `Mod+Shift+V` reservation for macOS-style copy and paste is
well-documented in `config.kdl` and correct.

### 14.3 Clipboard

Working. `"enableClipboardHistory": true` in Noctalia's settings, cliphist ✅ and
wl-clipboard ✅ installed, bound to `Mod+Alt+C`.

⚠️ **One documentation bug.** `niri-clipboard.nix`'s header says the popup is "bound to
Mod+Shift+C in config.kdl". It is bound to `Mod+Alt+C`, and `Mod+Shift+C` is not bound to
anything at all. `config.kdl`'s own comment explains the move off Maccy's chord correctly;
the module header never followed. Per §6.1 a stale comment is a bug.

Add `wl-clip-persist` ✅ to that module while fixing the comment (§4.5).

---

## 15. The System Settings walkthrough

The pane-by-pane checklist for "is the migration actually done".

| macOS pane | Where it lives here |
|---|---|
| Wi-Fi / Network | Noctalia Network panel, NetworkManager ✅ (`mkDefault` in `base/networking.nix`), Tailscale ✅ |
| Bluetooth | Noctalia Bluetooth panel ✅ |
| Battery | N/A on a desktop. `my.power.*` ✅ is the equivalent, matters on a laptop |
| General | Split: hostname `base/networking.nix`, time `base/locale.nix`, software update **Airlock** ✅ |
| **Accessibility** | ➕ **GAP.** niri has no magnifier or screen-reader story |
| Appearance | `desktop/gtk.nix` ✅, Noctalia colorScheme ✅, DarkMode widget |
| Intelligence / Siri | claude-code ✅, claude-desktop ✅, voxtype ✅, buzz ✅. The Adjutant plan is this pane |
| Desktop & Dock | `config.kdl` ✅ + `noctalia-dock.nix` ✅ |
| Displays | `config.kdl` outputs ✅. ➕ `ddcutil` (§12), `nwg-displays` for a GUI |
| Menu Bar | Noctalia bar ✅ plus the tray-order and tray-group plugins ✅ |
| Spotlight | Noctalia launcher `Mod+Space` ✅ with calculator provider ✅. ➕ file search (§19) |
| Wallpaper | `desktop/wallpaper/` ✅ + Noctalia WallpaperSelector |
| Notifications | Noctalia NotificationHistory ✅ |
| Sound | Noctalia audio panel ✅. ➕ JACK, `pwvucontrol`, `easyeffects`, `alsa-utils` (§11) |
| **Focus / Do Not Disturb** | ➕ **GAP.** Noctalia has none |
| **Screen Time** | ➕ **GAP.** `activitywatch` ✅ is the closest |
| Lock Screen | Noctalia lock `Mod+L` ✅ + `noctalia-lock-clock` ✅ |
| Privacy & Security | ✅ **better than macOS.** opensnitch, usbguard, auditd + LAUREL, osquery, persistence, store-verify, privacy-indicator |
| **Touch ID & Password** | ➕ **GAP.** No biometrics, no `security.pam.u2f`. Needs hardware first |
| Users & Groups | `base/users.nix` ✅ declarative |
| **Internet Accounts** | ➕ **GAP.** No Online Accounts equivalent under niri. Thunderbird owns it per-app |
| Game Center | N/A. Steam ✅ |
| iCloud | §3 |
| Wallet / Apple Pay | N/A on Linux, browser only |
| Keyboard | `input/mac-keys.nix` xremap ✅, `config.kdl` xkb + 97 keybinds ✅ |
| Trackpad | `config.kdl` has a keyboard block, no touchpad block. Fine on a desktop, needed on a laptop |
| Printers & Scanners | Printing ✅. **Scanning is a gap:** `hardware.sane.enable` + `simple-scan` ✅ or `naps2` ✅ |

**Four gaps this list exposes that nothing else in the document caught:** Focus/DND,
Accessibility, Internet Accounts, and biometrics.

---

## 16. Browsers, extensions, and using the browser less

> **Amended 2026-08-23. This whole section is written against a two-browser machine, and
> there is now one.** Firefox was removed and Chrome took the daily job
> (`subsystems/browsers/2026-08-23_chrome-only.md`). Read 16.2 as the argument that *lost*,
> and note that its central point — Manifest V3 — is the real, accepted cost of that
> decision: **full uBlock Origin is not available on Chrome, only uBO Lite.** Every "for
> Firefox" recommendation below is void as written; the "for Chrome" ones are live and
> more relevant than they were.

### 16.1 You already built the extension mechanism, twice

`firefox.nix` wires `policies.ExtensionSettings`. `chrome.nix` writes
`ExtensionInstallForcelist` into `/etc/opt/chrome/policies/managed/`. Both force-install
Bitwarden and nothing else. Adding an extension is one entry each, declaratively, with no NUR
input. That machinery sitting idle is the finding.

### 16.2 The constraint that shapes everything

`chrome.nix` documents why Chrome exists: WebHID, for the NuPhy and Teevolution configurators
(`input/web-configurators.nix`). Firefox has no WebHID and is not getting it.

That is real, but it should confine Chrome to being an appliance, because of Manifest V3:
Chrome has reduced uBlock Origin to uBO Lite while Firefox still runs the full version. So the
correct split is **Firefox as the daily driver where blocking and privacy actually work, and
Chrome reduced to the two configurator pages.**

_Not what happened. On 2026-08-23 the opposite was chosen: running two browsers to cover one
API was judged to cost more, every day, than the blocking advantage was worth. The Manifest
V3 point was not refuted — it was accepted as the price. If ad blocking on Chrome turns out
to be worse in practice than it looks on paper, this paragraph is the argument to reread, and
`ungoogled-chromium` in 16.3 becomes the interesting line rather than an aside._

### 16.3 FOSS swaps

**For Chrome:** `ungoogled-chromium` ✅ keeps WebHID and strips Google integration. It reads
`/etc/chromium/policies/managed/`, a different path than `chrome.nix` writes, so a swap means
editing that path. It also drops Widevine, so DRM video breaks. Since Chrome only does WebHID
here, neither matters. `chromium` ✅ is the middle option if you want the Web Store to keep
working.

**For Firefox:** `librewolf` ✅ is the direct swap: same engine, same extensions, same policy
engine, telemetry stripped, uBO preinstalled. The honest trade-off is that
resistFingerprinting and cookie clearing are on by default and will log you out constantly
until relaxed. `arkenfox-userjs` ✅ is packaged separately if you would rather harden vanilla
Firefox yourself. `floorp` ✅ for built-in vertical tabs and workspaces. `mullvad-browser` ✅
and `tor-browser` ✅ are special-purpose. Zen is not in nixpkgs.

**Efficiency paradigm:** `qutebrowser` ✅ is the real answer for keyboard-driven browsing: vim
keybindings, no chrome, Qt WebEngine, and it fits a niri desktop better than anything else
here. `nyxt` ✅ is the Lisp-scriptable version.

### 16.4 Extensions worth force-installing

Through the mechanism already present. Efficiency: **uBlock Origin** (Firefox, for the reason
above), **Tridactyl** or Vimium for keyboard navigation, **Sidebery** for vertical tabs,
**Multi-Account Containers** to keep trading, work and personal identities separate in one
window. Quality of life: SponsorBlock, Dark Reader, ClearURLs, Auto Tab Discard, Refined
GitHub, Stylus, Violentmonkey. Plus **LanguageTool** pointed at the self-hosted server in
§22, so grammar checking works in every text box with nothing leaving the machine.

### 16.5 Productivity alternatives to the browser

The best browser optimization is using it less.

| Instead of | Use | Nix |
|---|---|---|
| YouTube in a tab | FreeTube: no ads, no account, SponsorBlock built in | `freetube` ✅ |
| Visiting sites for updates | RSS, the NetNewsWire equivalent | `newsflash` ✅ |
| Webmail | Thunderbird | ✅ installed |
| Browsing API docs | Offline doc browser | `zeal` ✅, `devdocs-desktop` ✅ |
| Pocket / read later | Self-hosted, runs in Podman ✅ | `wallabag` ✅ |
| Bookmarking a page that will rot | Save as one self-contained file | `monolith` ✅, `single-file-cli` ✅ |
| Opening a browser to search | Search from the shell | `ddgr` ✅ |
| Reading an article | Strip to text | `readability-cli` ✅ |
| Quick terminal lookup | Terminal browsing | `w3m` ✅, `browsh` ✅ |
| Downloading video | ✅ already installed | `yt-dlp` ✅ |

~~**`firefoxpwa` ✅ ties several recommendations together.**~~ **Moot 2026-08-23.** Google Maps
(§22), Teams and Office web (§8) and WhatsApp Web (§22) are all recommended as PWAs, and the
whole point of `firefoxpwa` was that Chrome does PWAs natively while Firefox does not. With
Chrome as the only browser the capability is already there: `--app=<url>` gives each site a
real window, its own launcher entry and no browser chrome. `comms/fastmail.nix` and
`input/web-configurators.nix` already use exactly that mechanism, so this is a pattern to
copy rather than a package to add.

---

## 17. Shell and terminal

**Verdict: keep zsh, keep Ghostty, add the two things actually missing.**

Current ✅: zsh, Powerlevel10k, Ghostty, fzf, zoxide, eza, bat, fd, ripgrep, direnv. A strong
stack.

- ➕ **No terminal multiplexer at all.** Ghostty's splits and tabs do not survive a
  disconnect or a compositor restart; mosh ✅ covers the network half only. `zellij` ✅ (HM
  module ✅) is the local recommendation: discoverable keybindings, sane defaults, session
  resurrection. `tmux` ✅ (HM module ✅) if you administer machines you do not control.
- ➕ **`atuin` ✅** (HM module ✅). Replaces Ctrl-R with a searchable history database
  filterable by directory, host, exit status and time, with optional end-to-end encrypted
  sync. Highest-ROI single shell addition, and it composes with the existing fzf binding.

On changing shells: **nushell** ✅ (HM module ✅) is genuinely different and good, and belongs
as a secondary shell invoked with `nu`, not the login shell. Every direnv hook, script and
p10k assumption here is POSIX-shaped, so switching the login shell is a migration rather than
an install. **Fish** ✅ has the same trade-off with less upside. **Starship** ✅ only wins if
you switch shells, since p10k is faster and configured; `carapace` ✅ pairs with nushell.

Also worth adding: `just` ✅, flagged in the 2026-06-21 doc and still unwired.

---

## 18. Dev tools, SFTP, containers, Windows

### 18.1 Transmit

You already have the best answer installed. gvfs/KIO ✅ means Dolphin opens `sftp://host/path` and
browses it like a local folder with the same drag and drop. That is Transmit's core loop.

Persistent mounts: `sshfs` ✅ or `rclone mount` ✅, and rclone also covers S3, B2, Drive,
OneDrive and Dropbox from one tool. Two-pane GUI: `filezilla` ✅. CLI power user: `lftp` ✅
(mirroring, queues, segmented transfers). Skip a dedicated app.

### 18.2 Containers and VMs

Have ✅: libvirt/QEMU/KVM, rootless Podman.

- ➕ **`virt-manager` ✅** (`programs.virt-manager.enable` ✅). The GUI for libvirt. Without it
  you drive VMs by `virsh`. Obvious missing piece given libvirt is enabled.
- ➕ **`distrobox` ✅** on the existing Podman: a full Ubuntu, Arch or Fedora userland
  integrated with your home directory, for when a project's install script assumes a normal
  distro. `boxbuddy` ✅ is its GUI.
- ➕ **`quickemu` ✅** builds a working Windows 11 VM in one command including virtio drivers
  and TPM. Fastest path to the Windows goal, though see §2.2: an install already exists.
- ➕ Container management: `lazydocker` ✅, `podman-tui` ✅, `dive` ✅, `k9s` ✅ if Kubernetes
  appears.
- ➕ Escape hatches worth having on a desktop: **`services.flatpak`** for sandboxed
  proprietary GUI apps not in nixpkgs, and **`programs.appimage`** for one-off binaries. The
  whole premise of this document is applications that are not packaged; these are the two
  standard answers.

**GPU passthrough** deserves a note because the hardware is unusually good for it: an RTX 5080
plus an idle AMD iGPU. Passing the 5080 to a Windows guest and driving Linux from the iGPU
gives near-native Windows performance for Adobe or games, and `looking-glass-client` ✅ removes
the second-monitor requirement. This is a project: VFIO binding, IOMMU group checks, and a
rebuild to switch back. Worth it only if Windows becomes regular.

`winapps` (Windows apps in seamless windows from a background VM, the Parallels Coherence
equivalent) is **not in nixpkgs**; it exists as a third-party flake. Worth watching.

**Explicitly not doing:** Parallels, VMware, Termius. libvirt plus Podman covers the ground
with better tooling.

### 18.3 Other dev gaps

- ➕ **Database GUI: nothing installed.** Given the client and Supabase work this is real.
  `beekeeper-studio` ✅ (lighter) or `dbeaver-bin` ✅ (universal, heavy). CLI: `pgcli` ✅,
  `usql` ✅, `lazysql` ✅.
- ➕ **API client: nothing installed.** `bruno` ✅ (FOSS Postman, collections are files in
  git), `posting` ✅ (TUI), `xh` ✅ or `httpie` ✅.
- ➕ **Terminal editor: nothing installed.** Matters the first time you SSH somewhere or edit
  a root-owned file. `helix` ✅ (no config needed) or `neovim` ✅.
- ➕ **Git:** `dev/git.nix` has neither `delta` ✅ nor `difftastic` ✅. Also `gh` ✅,
  `gitui` ✅ beside lazygit ✅.
- ➕ **Nix workflow, still unwired from the 2026-06-21 doc:** `nh` ✅ (`programs.nh` ✅),
  `nix-output-monitor` ✅, `comma` ✅ + `nix-index` ✅, `nix-tree` ✅ and `nix-du` ✅.
- ➕ **Nix authoring**, which this repo does constantly and has none of: `nix-init` ✅ and
  `nurl` ✅ (generate a package from a URL), `nix-update` ✅, `manix` ✅ (search options and
  docs from the CLI), `nixpkgs-review` ✅, `nix-melt` ✅ and `nix-inspect` ✅ (browse a lock
  file and a config), `diffoscope` ✅.
- ➕ **Data:** `jq` ✅, `yq-go` ✅, `miller` ✅, `duckdb` ✅, `csvlens` ✅, and `visidata` ✅,
  a full spreadsheet in the terminal and excellent for CSV work.
- ➕ **Documents:** `pandoc` ✅, `typst` ✅, `marp-cli` ✅, `presenterm` ✅.
- ➕ **Misc:** `hyperfine` ✅, `watchexec` ✅ or `entr` ✅, `tokei` ✅, `asciinema` ✅.

---

## 19. Files, archives, and system utilities

### 19.1 Archives (fixes §1.2)

| Package | Why |
|---|---|
| ~~`xarchiver`~~ | ~~The XFCE-native backend `thunar-archive-plugin` expects.~~ **Superseded:** Dolphin + Ark; Thunar is gone. |
| `p7zip` ✅ | 7z, and the widest format coverage of any single CLI tool |
| `unzip` ✅, `zip` ✅ | The baseline that is currently absent entirely |
| `unrar` ✅ | RAR, unfree |
| **`unar` ✅** | The Unarchiver's engine. Handles Mac-created archives, non-UTF8 filename encodings, RAR5, and formats the others choke on. Coming from macOS this is the one you want, and it is free |

~~`file-roller` or `kdePackages.ark` if you prefer a GNOME or KDE archive manager. Either
works with the Thunar plugin.~~ **Now:** Ark from `desktop/dolphin.nix` is the archive manager.

### 19.2 Filesystem tools

~~Current: Thunar (volman, archive plugin, tumbler, gvfs), Filelight, gdu.~~ **Now:** Dolphin is the GUI file manager (`desktop/dolphin.nix`), with Filelight and gdu still present.

- ➕ **Duplicate finder: `czkawka` ✅.** GUI and CLI. Duplicate files, *similar* images,
  similar videos, similar music, broken files, empty directories. Nothing on macOS or Windows
  is this good and free. `rmlint` ✅ and `fclones` ✅ are the CLI-first alternatives.
- ➕ **Instant filename search: `fsearch` ✅**, an explicit clone of the Windows "Everything"
  tool, and the honest answer to "Spotlight for filenames". `plocate` ✅ via
  `services.locate.enable` (plocate is already the module default) for the CLI version.
- ~~✅ **Bulk rename: already present.** Thunar ships `thunar-bulk-rename`: select, press F2.~~ **Now:** Dolphin is the FM (inline rename; Thunar is gone).
  `krename` ✅ for more.
- ➕ `meld` ✅ for directory and file diffs, `trash-cli` ✅ so CLI deletes are recoverable into
  the same trash Dolphin uses.
**Now:** Dolphin is the GUI file manager. ~~Alternative file managers: `kdePackages.dolphin` was listed as the most capable on any platform
  (split panes, tabs, embedded terminal, real search).~~ `nautilus` ✅ GNOME-native. TUI:
  `yazi` ✅ (removed here in the August 2026 pass), `superfile` ✅. `spacedrive` ✅ is early.
- On ext4, `duperemove` ✅ and `compsize` ✅ do not apply; they are btrfs tools. See §2.2.

### 19.3 Disks and media

- ➕ **`gnome-disk-utility` ✅** (the attribute is not `gnome-disks`) with `services.udisks2`.
  Format a USB stick, check SMART, create images. There is no GUI path today.
- ➕ `ventoy` ✅ or `impression` ✅ for bootable USB writing, the balenaEtcher job.
- ➕ `memtest86plus` ✅ as a boot entry via `boot.loader.systemd-boot.memtest86.enable`. Cheap
  and genuinely useful on a workstation.

### 19.4 AppCleaner and CleanMyMac

| macOS feature | Here |
|---|---|
| **Uninstall leftovers (AppCleaner)** | **Half solved.** See below: the store half is structural, the home-directory half is not |
| Cache and junk cleaning | ✅ `nix-collect-garbage` runs weekly, generation-preserving. `nh clean` ✅ is a nicer front end. Neither touches `~` |
| Disk visualisation | ✅ `gdu`, `filelight`. `nix-tree` ✅ and `nix-du` ✅ for the store |
| Startup items | `systemctl list-unit-files --state=enabled`, `systemd-analyze blame`. `sysz` ✅ makes this pleasant |
| Malware scan | ✅ The existing security suite is a far better answer. `vulnix` ✅ for closure CVEs, `lynis` ✅ for a hardening score |

**AppCleaner's job splits in two, and only one half is solved.**

The **store half is genuinely gone**. Remove a package from a module, rebuild, and after GC
nothing remains. There is no `/usr/local` to rot and no installer receipts to clean up. That
part of AppCleaner cannot have an equivalent because the problem does not exist.

The **home-directory half is untouched by Nix**, and that is exactly what AppCleaner was for.
Measured on this machine:

```
~/.local/share  27G      ~/.cache  5.5G      ~/.config  770M     (59 config dirs, 42 dotfiles in $HOME)
```

Roughly 33 GB of state Nix does not manage and will never reclaim. Orphans are already
visible: `~/.local/share/com.pais.handy` is 641M of models belonging to the dictation app
voxtype replaced, and `~/.config` still holds `epiphany`, `evolution`, `nautilus`, `KDE`,
`kdedefaults`, `goa-1.0` and `ibus` directories for software that is not installed. Removing
a Home Manager module deletes its symlinks and leaves all of this behind.

**The structural fix is already on your roadmap: impermanence (`2026-08-19_staged-rollout.md` step 6).** With `/home`
wiped on boot and only declared paths persisted, an app you remove leaves nothing because
nothing survives unless it was declared. That is the real AppCleaner, and it is the strongest
practical argument for finishing the staged rollout rather than stopping after LUKS.

Until then:

- **`xdg-ninja` ✅** scans `$HOME` for non-XDG-compliant dotfiles and tells you where each
  one should live. The closest thing to "what is all this junk", and the right first run.
- **`bleachbit` ✅** is the legitimate tool for the 5.5G of application caches, which is the
  one bucket Nix genuinely does not manage. (Earlier drafts of this document dismissed it;
  that was wrong. It is redundant for *store* cleanup and correct for *app cache* cleanup.)
  Avoid `stacer`, which does overreach into paths Nix owns.
- **`czkawka` ✅** (§19.2) finds the empty directories and duplicates left behind.
- Manual removal is three predictable paths per app: `~/.config/<app>`,
  `~/.local/share/<app>`, `~/.cache/<app>`. Non-compliant apps are what `xdg-ninja` finds.

### 19.5 The system administration toolkit

What a workstation this size actually wants for maintenance and performance, none of it
installed.

| Tool | Nix | Why this machine specifically |
|---|---|---|
| **`sysz` ✅** | package | fzf TUI over systemctl. You now run a large number of custom units (Airlock, restic, store-verify, osquery, auditd + LAUREL, persistence, Immich, Syncthing, backrest, ram-alert). Driving those by raw `systemctl` is the daily friction this removes |
| **`lnav` ✅** | package | Log navigator with format detection. You generate LAUREL audit JSON, OpenSnitch, osquery and Airlock logs; this is purpose-built for exactly that pile |
| **`atop` ✅** | `programs.atop` ✅ | Historical process accounting. **Nothing on this machine records what happened at 3am.** atop's daily logs answer postmortems that live monitors cannot |
| `sysstat` ✅ | `services.sysstat` ✅ | The `sar` alternative to atop, if you prefer counters to process snapshots |
| **`netdata` ✅** | `services.netdata` ✅ | Per-second metrics dashboard with alerting. Given you built Airlock as a Quickshell app, this is the monitoring centerpiece you do not have |
| `iotop-c` ✅ | package | Disk I/O per process. btop shows aggregate only, so this is a genuine blind spot |
| `smem` ✅ | package | Proportional-set-size memory accounting, the honest answer to "what is eating RAM". Pairs with your `ram-alert` module |
| **`amdgpu_top` ✅** | package | The AMD iGPU is completely unmonitored; nvtop ✅ covers NVIDIA only |
| `lshw` ✅, `inxi` ✅, `dmidecode` ✅ | packages | Hardware inventory, and the fastest way to answer a support question about this box |
| `fio` ✅, `hdparm` ✅ | packages | Disk benchmarking, directly relevant to the §2.2 storage decisions |
| `nix-health` ✅ | package | Checks a Nix installation for common misconfigurations |

**Already-known performance additions:** `ananicy-cpp` ✅ (`services.ananicy` ✅) auto-nices
foreground apps so a heavy build does not stutter the desktop; `mission-center` ✅ or
`resources` ✅ as a modern Task Manager beside btop ✅; `powertop` ✅ and `s-tui` ✅ for thermal
and power; `stress-ng` ✅ for burn-in; `hotspot` ✅ and `bpftrace` ✅ when something is slow but
you cannot say why.

**For the multi-host future** this repo is built for (Framework, System76, ThinkPads, VMs, a
gaming rig): `colmena` ✅ or `deploy-rs` ✅ become necessary the moment host number two exists.
Neither matters today, both are worth knowing about before the second machine, because the
choice shapes how `mkHost` evolves.

Still open from the 2026-06-21 doc: `linuxPackages_zen` ✅ or `linuxPackages_xanmod` ✅ for desktop
interactivity under load, and `scx` ✅ for pluggable schedulers.

---

## 20. Security, device tracking, and remote access

### 20.1 Find My

No single pane exists. Three separate answers.

| Goal | Answer |
|---|---|
| Find Apple devices | icloud.com/find in a browser. Works today, nothing to install |
| Find AirTags without a Mac | `macless-haystack`, not in nixpkgs, runs as a container (Podman ✅) |
| Find **this** machine | ✅ Tailscale. A stolen machine that reaches a network appears in the tailnet with its exit IP, which is most of what Find My gives. A timer reporting geoip to a private endpoint closes the rest |
| Manage a personal fleet | ✅ Tailscale's admin console: device list, ACLs, key expiry, SSH. `headscale` ✅ to self-host the control plane. `trayscale` ✅ for a desktop UI |

`prey` is **not in nixpkgs**. Real MDM targets fleets of fifty and is not worth the weight.
If device recovery genuinely matters the higher-leverage move is finishing LUKS at `2026-08-19_staged-rollout.md` step 5,
so a stolen drive is worthless.

### 20.2 ➕ Remote desktop, which nothing else here covers

macOS Screen Sharing has no answer in this config, and you are planning a Windows VM.

- **`rustdesk` ✅** is the self-hostable TeamViewer replacement, and the one to pick.
- **`wayvnc` ✅** is the niri-native VNC server if you only need to reach this machine.
- **`gnome-remote-desktop` ✅** as the RDP-server alternative.
- For connecting *to* the Windows VM or other machines: **`remmina` ✅** or
  **`kdePackages.krdc` ✅**.

### 20.3 Other security tooling

`yubikey-manager` ✅ and `yubioath-flutter` ✅ if a hardware key is added, with
`security.pam.u2f` for login and sudo 2FA (this is also the §15 biometrics gap).
`veracrypt` ✅ for encrypted containers until LUKS lands. `wireshark` ✅, `nmap` ✅,
`termshark` ✅, `mtr` ✅, `iperf3` ✅ for network work. `vulnix` ✅ and `lynis` ✅ were in the
2026-06-21 doc and neither is wired. `firejail` ✅ to sandbox individual risky applications.

---

## 21. This repo's own toolchain

A migration document that only covers desktop applications misses the code this repo is made
of. Measured:

```
QML          8,518 lines across 43 files  (largest: niri-desktops/plugin/Main.qml, 2,864)
shell        2,752 lines across 6 files, plus 36 writeShellApplication sites
patches      11 files
markdown     42 files
dev shell    nixd, nixfmt, statix, deadnix, nvd
```

**Credit first: the shell is already linted by construction.** All 36 script sites use
`writeShellApplication`, which runs shellcheck at build time, and the standalone `.sh` files
are pulled into those same derivations with `builtins.readFile`. That is better hygiene than
most repos.

The genuine gaps:

- ➕ **8,518 lines of QML with no linting at all.** `qmllint` and `qmlformat` ship in
  `kdePackages.qtdeclarative` ✅ and are absent from the dev shell. It is the largest
  hand-written surface in the repo and the only one with no automated check, and Quickshell
  QML errors surface at runtime as a broken bar, which is exactly what a linter catches first.
- ➕ **`statusline.sh` (231 lines) is the one unchecked script**, because CLAUDE.md links it
  out-of-store to the working tree so it never passes through `writeShellApplication`.
- ➕ **The markdown style rules are enforced by hand.** The README bans em dashes and caps its own
  lines at 120 characters. Both are two lines of `rg` in a pre-commit hook beside the existing
  gitleaks gate, or `markdownlint-cli2` ✅ with a custom rule. `pre-commit` ✅ and
  `git-hooks.nix` were in the 2026-06-21 doc and are still unwired, and `.githooks/` already exists
  to hang them off.

Also useful in the dev shell: `shellcheck` ✅ and `shfmt` ✅ directly (for editing scripts
before a build catches them), `taplo` ✅, `yamllint` ✅, `prettier` ✅. Note `nodePackages.*`
was removed from nixpkgs, so any recipe referencing it is stale.

---

## 22. Other tools worth knowing

All verified present in the pinned nixpkgs.

### Productivity gaps with no current answer

- ➕ **Task management: nothing anywhere.** `super-productivity` ✅, `planify` ✅,
  `endeavour` ✅, or `taskwarrior3` ✅ with `vit` ✅.
- ➕ **Emoji picker.** macOS Ctrl+Cmd+Space is a daily habit with no equivalent bound.
  `smile` ✅, `rofimoji` ✅, `wofi-emoji` ✅.
- ➕ **Text expander: `espanso` ✅** (HM module `services.espanso` ✅). The TextExpander
  replacement, useful for commit prefixes, trading note templates and addresses.
- ➕ **Time tracking: `activitywatch` ✅**, the Screen Time and RescueTime equivalent.
- **Calculator: `qalculate-gtk` ✅.** Units, live currency conversion, symbolic algebra,
  plotting, date arithmetic, and it parses `15% of 240 USD in EUR`. Note Noctalia's launcher
  already answers plain arithmetic (§14.1), so this is for everything beyond that. `qalc` CLI
  ships in `libqalculate` ✅.
- **AirDrop: `localsend` ✅.** Cross-platform including iOS, LAN-only, no account, encrypted.
  Needs TCP and UDP **53317** open. `croc` ✅ and `magic-wormhole` ✅ send a file to any machine
  over the internet with a short code, which AirDrop cannot.
- Launchers, if Noctalia's is ever dropped: `walker` ✅, `fuzzel` ✅, `anyrun` ✅,
  `rofi-wayland` ✅, `ulauncher` ✅.
- ➕ **Hazel-style file automation** has no packaged equivalent. systemd path units are the
  native answer.

### Maps

Google Maps in the browser wins on POI data, hours, traffic and transit, and no FOSS option is
best-in-class. Install it as a PWA (§16.5). For offline and trails, `organicmaps` ✅ is the
best FOSS option; `gnome-maps` ✅ is a light viewer, `kdePackages.marble` ✅ an atlas,
`qgis` ✅ real GIS.

### Hardware and peripherals

| Tool | Nix | Replaces |
|---|---|---|
| OpenRGB | `openrgb` ✅ (`services.hardware.openrgb` ✅) | iCUE, Synapse, Aura |
| CoolerControl | `coolercontrol` ✅ (`programs.coolercontrol` ✅) | Macs Fan Control, relevant with a 5080 |
| Deskflow | `deskflow` ✅ | One keyboard and mouse across machines |
| Piper | `piper` ✅ | Gaming mouse config, though yours are WebHID-configured |
| Vial / VIA / QMK | `vial` ✅, `via` ✅, `qmk` ✅ | If the NuPhy ever runs QMK |

### Media

`mpv` ✅ beside VLC (better engine, scriptable; `celluloid` ✅ or `haruna` ✅ for a GUI).
`handbrake` ✅ transcoding, `mkvtoolnix` ✅ container editing. `jellyfin` ✅ media server
beside Immich ✅ (photos only), `navidrome` ✅ for music. `foliate` ✅ is a far nicer ebook
reader than Calibre's viewer, and would want a mime pin so it does not repeat §1.1.
`upscayl` ✅ AI upscaling. 🔀 Music streaming, none installed: `spotify` ✅, `tidal-hifi` ✅,
`feishin` ✅, `nuclear` ✅. `qbittorrent` ✅ if relevant.

### Knowledge and writing

`zotero` ✅ reference manager, `anki` ✅ spaced repetition, `logseq` ✅ or `anytype` ✅ beside
Obsidian ✅.

**Grammarly replacement:** `languagetool` ✅ with NixOS module `services.languagetool` ✅ runs
a local HTTP server; point the browser extension at `http://localhost:8081` and nothing leaves
the machine. It also integrates with LibreOffice and Thunderbird. **`harper` ✅** is the
faster, LSP-based option with a **Zed extension**, which matters because Zed is your editor.
`vale` ✅ is a prose linter for style rules and could enforce this repo's own writing
conventions in CI. The one thing nothing FOSS replicates is Grammarly's tone rewriting, and
Claude does that better anyway.

### Local AI on the idle 5080

`ollama` ✅ (`services.ollama` ✅ with `acceleration = "cuda"`), `open-webui` ✅, `lmstudio` ✅,
`aichat` ✅. Flagged in the 2026-06-21 doc and still unwired.

### Gaming beyond Steam

`heroic` ✅ (Epic, GOG), `lutris` ✅, `bottles` ✅. `gamescope` ✅ is the standard answer for
Wayland gaming (fullscreen handling, upscaling, framerate limiting) and is not installed.
`mangohud` ✅ + `goverlay` ✅, `gamemode` ✅ (`programs.gamemode` ✅), `protonup-qt` ✅.
`sunshine` ✅ + `moonlight-qt` ✅ stream games to anything including an iPad.

---

## 23. Messaging

Discord ✅ is installed. Everything else below is a gap or a swap.

### 23.1 The networks you actually use

| Network | Client | Nix | Notes |
|---|---|---|---|
| **Discord** | **`vesktop` ✅** | ➕ **swap** | The one change worth making immediately. The official `discord` ✅ client cannot share screen **with audio** on Wayland; Vesktop can, and it bundles Vencord. Same account, better client |
| **Slack** | `slack` ✅ | ➕ GAP | Official, unfree, works. `slack-term` ✅ exists for CLI but loses threads and huddles |
| **Facebook Messenger** | **`caprine` ✅** | ➕ GAP | There has never been an official Linux client. Caprine is the long-standing FOSS Electron wrapper and the only real option. `caprine-bin` ✅ if you would rather not build it |
| **WhatsApp** | **`zapzap` ✅** | ➕ GAP | No official client, ever. Qt wrapper, maintained, tray and native notifications. `whatsapp-for-linux` ✅ is the older Electron option; a Chrome PWA needs no packaging; `waydroid` ✅ runs the real APK |
| **Telegram** | `telegram-desktop` ✅ | ➕ GAP | Official, FOSS, first-class Linux. Nothing to weigh up |
| **Signal** | `signal-desktop` ✅ | 🔀 | You do not use it, so this is only worth installing if §3's phone migration moves people off iMessage. `flare-signal` ✅ is a native GTK alternative to the Electron client |

Discord alternatives beyond Vesktop, for completeness: `webcord` ✅ and `legcord` ✅ are
web-wrapper clients that avoid the proprietary binary entirely (at the cost of voice
quality), and `discordo` ✅ is a TUI.

### 23.2 The FOSS answer: Matrix with bridges

This is the thing worth knowing, and it fits how you already build. **Every network you named
except Slack has a first-class NixOS bridge module**, so one self-hosted homeserver can carry
all of them into a single client.

| Piece | Nix | NixOS module |
|---|---|---|
| Homeserver | `matrix-synapse` ✅ | `services.matrix-synapse` ✅ |
| Lighter homeserver | `conduit` ✅, `dendrite` ✅ | both ✅ |
| Facebook Messenger + Instagram | `mautrix-meta` ✅ | ✅ |
| WhatsApp | `mautrix-whatsapp` ✅ | ✅ |
| Discord | `mautrix-discord` ✅ | ✅ |
| Telegram | `mautrix-telegram` ✅ | ✅ |
| Signal | `mautrix-signal` ✅ | ✅ |
| IRC | `matrix-appservice-irc` ✅, `heisenbridge` ✅ | both ✅ |
| **Slack** | `mautrix-slack` ✅ | ❌ **package only, wire it by hand** |

Clients: `element-desktop` ✅ (reference), `nheko` ✅ (Qt, light), `fractal` ✅ (GTK4, native
next to your other GTK apps), `cinny-desktop` ✅, and `gomuks` ✅ or `iamb` ✅ for a TUI.

**The honest caveats, because this is the part people skip.** Bridges are unofficial and
break when the upstream network changes, which WhatsApp and Messenger do deliberately. Most
authenticate as *your* account, so there is a real ban risk on those two. Voice and
screenshare do not bridge at all: Discord voice, Slack huddles and WhatsApp calls are simply
absent. And each bridge is a service plus a database plus a registration file to maintain.

So bridges are excellent for **consolidating and archiving text** and poor as a replacement
for the apps. Beeper is the commercial version of exactly this stack (§4.4).

**Recommendation:** install native clients for what you use daily, and treat Matrix plus
bridges as a later consolidation project rather than a first move. You already self-host
Immich ✅ with Vaultwarden (§6) and Radicale (§3) planned, so the infrastructure habit is
there; this is just a bigger commitment than it looks.

### 23.3 IRC and the older FOSS networks

Since you asked specifically. IRC is alive and the tooling is excellent.

- **GUI:** `halloy` ✅ is the modern one (Rust, actively developed, looks native).
  `hexchat` ✅ is the traditional option.
- **TUI:** `weechat` ✅ is the power-user standard and scriptable to death. `irssi` ✅ is the
  classic. `senpai` ✅ and `catgirl` ✅ are the modern minimal takes.
- **Always-on:** a bouncer keeps you connected and backlogged while the client is closed.
  `soju` ✅ is the modern one, `znc` ✅ the established one. `thelounge` ✅ is a self-hosted
  web client that doubles as a bouncer, which is the easiest path if you want IRC on the
  phone too.
- **`bitlbee` ✅** deserves a mention as the original idea behind all of this: an IRC server
  that gateways other networks, so any IRC client becomes a multi-protocol client. Largely
  superseded by Matrix bridges, still charming.

**XMPP**, if it ever comes up: `dino` ✅ (GTK, modern, does OMEMO and calls) or `gajim` ✅
(feature-complete), `profanity` ✅ for a TUI.

**Others worth knowing:** `mumble` ✅ is the FOSS voice-chat answer and is genuinely better
than Discord for low-latency voice, `revolt-desktop` ✅ is an open Discord-alike.

### 23.4 Calls and meetings

`zoom-us` ✅ native, and screen sharing works through the xdg portals `programs.niri` ✅
already wires. `teams-for-linux` ✅ or the Teams PWA (§8). `jitsi-meet-electron` ✅ for FOSS
video, or meet.jit.si in a browser. Signal does encrypted 1:1 and small group video.

---

## 24. Suggested order

Nothing here is committed. This order returns the most per unit of risk.

**Batch 1, fixes and free wins (small, no preference calls):**
archive tooling `xarchiver` + `p7zip` + `unzip` + `zip` + `unrar` + `unar` (§1.2, §19.1); a
PDF viewer plus the `application/pdf` mime pin (§1.1, §9); `carlito` + `caladea` (§10);
`ddcutil` + `hardware.i2c.enable` (§12); `services.pipewire.jack.enable` (§11.2);
`"KeepAwake"` in the bar order (§14.1); fix the `niri-clipboard.nix` comment and add
`wl-clip-persist` (§14.3).

**Batch 2, high value, no preference calls:**
`pwvucontrol` + `easyeffects` + `alsa-utils` (§11.4); `playerctl` plus the transport
keybinds niri has never had (§11.6); `qalculate-gtk` (§22); `localsend`
(§22); `virt-manager` (§18.2); `atuin` + `zellij` (§17); `nvme-cli` + `smartmontools` +
`services.smartd` (§2.1); `czkawka` + `trash-cli` + `gnome-disk-utility` (§19); the admin
toolkit `sysz` + `lnav` + `atop` (§19.5); `xdg-ninja` to survey the home directory (§19.4);
a terminal editor and a database GUI (§18.3); `qmllint` in the dev shell (§21); scanning via
`hardware.sane` + `simple-scan` (§15).

**Batch 3, needs a decision first:**
Vaultwarden and closing the hosted Bitwarden account (§6). The phone: Android and GrapheneOS,
plus Radicale as the one missing server (§3). Which chat clients, and whether to self-host
Matrix bridges (§23). Whether Adobe or Office force the Windows path (§7, §8). Browser
posture: LibreWolf as daily driver with Chrome demoted to a WebHID appliance (§16). Music
streaming (§22).

**Batch 4, projects rather than installs:**
The screenshot pin-to-screen tool (§13.1). The storage layout decision, which belongs with §7
step 3 (§2.2). Ollama on the 5080 (§22). GPU passthrough (§18.2). Focus/DND and Accessibility,
which need building rather than installing (§15).
