# Places sidebar sections: System and Places

_Snapshot: 2026-08-21. Status: **the patch is written and builds; the KDE-wide rebuild it
forces was halted partway, nothing is switched, and the option is committed OFF so it does
not arm that build for the next unrelated switch.** The sidebar on the running machine is
unchanged apart from one new bookmark. Subject:
`modules/features/storage/file-manager/dolphin/` (`kio-places-sections.patch`,
`places-sections.nix`, `user-places.xbel`) and the option flip in
`modules/hosts/nixos-scepter.nix`. Everything marked verified below was read out of kio 6.28.0's
own source, this machine's store, or its journal on 2026-08-21._

_Amended 2026-08-28. **This landed: the option is ON, the build finished, and the patched
system is switched.** Everything below headed "What stopped it", "Where it stands" and "To
resume" is the 2026-08-21 state and is kept as the record of why it stalled, not as current
fact. What changed since:_

- _The custom section is named **Places**, not Areas, so the name KDE gave the built-in
  section moves to the custom one and the built-in becomes System._
- _`base/nix.nix` caps the daemon at `max-jobs = 4` and leaves `cores = 0` on purpose (every
  core to each job; capping both was tried and made the common one-package rebuild four
  times slower). Bounding jobs is what made the build finishable; it was the daemon default
  of sixteen wide that earlyoom kept killing._
- _The build ran clean at that cap - no OOM kill, no failed derivation - and reproduced the
  **same** `kio` store path recorded under Verified, `lw1rkkcr...`, which had been
  garbage-collected in between. 28 KDE packages built from source; the 72 figure a dry-run
  reports is the whole switch, most of it per-switch derivations that rebuild anyway._
- _`~/nixos/subsystems` was pinned as a plain bookmark, and `Home` was moved into the Places
  section ahead of `inbox`. Both GroupName entries are the last local bookmarks, which is the
  ordering the header depends on._
- _**Seen on screen 2026-08-28**, which nothing in this record had ever been until now:
  **System** holding nixos, features, subsystems, Trash, then **Places** holding Home and
  inbox. Remote, Recent, Devices and Removable Devices keep their names and their order, so
  both patch hunks took and the GroupType enum is untouched as intended. The section names
  being what they are is the proof the label hunk works: had only the GroupName hunk applied,
  the custom name would have matched the built-in "Places" and the two would have merged into
  one section, which is indistinguishable from the option being off._

## The want

Dolphin's sidebar in two sections: the built-in one renamed **System**, and a new **Places**
below it holding `~/inbox`. The other sections - Remote, Recent, Search For, Devices,
Removable Devices, Tags - keep their names and their order.

## Why it cannot be configured

Sections are compiled into kio, not read from anything.

- `KFilePlacesItem::setBookmark` picks a `KFilePlacesModel::GroupType` from the URL scheme.
  Every local `file://` folder becomes `PlacesType`; `remote:`, `recentlyused:`, `tags:`,
  anything whose `KProtocolInfo::protocolClass` is not `:local`, and Solid devices take the
  other six. `trash:` declares `Class = :local`, so Trash is a Places item like any folder.
- The label for each type is then hardcoded through `i18nc`. There is no per-bookmark group
  field anywhere in the format, so no edit to `user-places.xbel` can rename a section or
  open one.
- Dolphin does not implement its own sidebar: `PlacesPanel` is a `KFilePlacesView` subclass,
  so it inherits all of the above from the framework.
- Section ORDER comes from a `std::stable_sort` on the group type, so items keep their xbel
  order inside a group but groups always appear in enum order.

The opening that makes a small patch possible: the view decides where a header goes by
comparing the group NAME of two adjacent visible rows
(`KFilePlacesViewDelegate::indexIsSectionHeader`), not by counting types. Overriding the
name is therefore enough to open a section, with the enum and the built-in order untouched.

A translation catalog was considered as the no-rebuild route and rejected. ki18n returns the
msgid without consulting a catalog once it reaches the code language, and the code language
is `en_US`, so an override needs a fake locale set through `LANGUAGE` - and it could only
rename the one section, never add a second.

## What was built

- **`kio-places-sections.patch`** - two hunks in `src/filewidgets/kfileplacesitem.cpp`:
  the `PlacesType` label becomes `System`, and a `GroupName` metadata item on a bookmark
  replaces the label the group type produced.
- **`places-sections.nix`** - `my.storage.dolphin.placesSections.enable`, an overlay using
  `kdePackages.overrideScope` so every KDE package links the patched kio rather than only
  the top-level attribute changing.
- **`user-places.xbel`** - `~/inbox` added with `GroupName=Places`, placed after `trash:/`.
  It has to be the LAST local bookmark: anywhere earlier and the header splits the System
  list in two instead of opening a section below it.
- **`modules/hosts/nixos-scepter.nix`** - the option, committed `false`. One word turns it on.

## Verified

- kio 6.28.0 builds with the patch applied:
  `/nix/store/lw1rkkcrp9gzsyd73imyyk7fni4bjf8d-kio-6.28.0`. Its build log records
  `applying patch .../kio-places-sections.patch` and `patching file
  src/filewidgets/kfileplacesitem.cpp` with no hunk failure, so both hunks landed - `patch`
  fails the build if either misses.
- The built `libKF6KIOFileWidgets` carries the UTF-16 literal `GroupName`, which the
  unpatched 6.28.0 sitting beside it in the store does not. The label rename cannot be
  proven the same way: the linker tail-merges the msgid with unrelated strings that were
  already present, so both `Places` and `System` appear in both libraries.
- `statix` and `deadnix` are clean on the new files; `nix fmt` changed nothing.
- The `inbox` bookmark is live and sorts last in the local group, which is the position the
  custom header will use. Under the current unpatched kio it simply reads as an ordinary
  Places entry, which is also the graceful-degradation behaviour if the patch is ever
  turned off.

## Not verified

Nothing visual, as of 2026-08-21. The sections cannot be seen until the closure is built,
switched, and Dolphin restarted - a running Dolphin keeps the old library mapped and looks
unchanged. (Settled 2026-08-28: seen on screen, per the amendment at the top.)

## What stopped it

The overlay pulls kio out of the binary cache, and kio sits under about 110 store paths on
this host. earlyoom killed the build four times.

- `trusted-users = root`, so the daemon discards `--max-jobs` and `--cores` from this user
  and builds at `max-jobs = 16, cores = 0` - sixteen packages compiling on sixteen cores
  each.
- 30 GB of RAM with roughly 18 GB already held by the desktop (voxtype, Firefox, Claude, a
  restic run) leaves nowhere near enough for that.
- The journal records `Low memory! Killing process <pid> nix-daemon` on each occasion, and
  nix reports it as `error: interrupted by the user`. `base/earlyoom.nix` lists `nix` in
  `--prefer` on purpose, so this is the brake working as designed rather than a
  misconfiguration. Bound the build; do not weaken the brake.

## Where it stands

Already built and in the store: kio, breeze, ark, filelight, kio-fuse. Still to build:
dolphin, plasma-integration, krita-plugin-gmic, krita-unwrapped, krita, then the toplevel.
krita is in the set because it links kio too.

## To resume

The sequencing that avoids the problem, since a daemon-side job cap cannot be installed by
the same rebuild it is meant to protect:

1. With `placesSections.enable = false`, add a `nix.settings.max-jobs` cap (or put this user
   in `trusted-users`) and switch. Everything is cached, so that rebuild is cheap.
2. Flip `placesSections.enable = true` and build with the desktop quiet. The daemon now
   honours the cap.
3. `nixos-rebuild switch`, then quit every Dolphin window and reopen.

Stopping earlyoom for the duration would also work and is worse: the brake exists because
the alternative is a multi-minute freeze.

## The cheap alternative

Set `placesSections.enable = false` and keep the bookmark. `~/inbox` stays in the sidebar
under the stock Places header with no rebuild at all, and the patch waits in the repo for
whenever the build is convenient. This is the state to fall back to if the rebuild proves
more trouble than the two headings are worth.

## Amendment 2026-09-03: the reinstall exposed two undeclared files

The root reinstall (`subsystems/portability/2026-09-03_root-reinstall.md`) started Dolphin on
an empty home for the first time since dolphinrc was pinned. Every panel came up visible,
Folders above the sidebar, Information on the right, and a Terminal strip that only says
Konsole is not installed. Cause: the pinned `Version=202` tells Dolphin this is not a first
run, and hiding those panels is first-run behaviour; with no saved window state, the docks
keep their constructed state, which is visible. The default view had also reverted to icons.
Both now come from seeds beside `user-places.xbel`: `dolphinstaterc` (panel set, seeded to
`~/.local/state`) and `view-properties.directory` (Details view, previews off, seeded to the
global view properties). Seed-if-absent like the sidebar, recaptured by `dolphin-save`.
