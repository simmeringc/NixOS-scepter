# GNOME and Plasma removed: niri is the only desktop

> **Done 2026-08-27.** `my.desktop.environment` now offers `niri` or `headless` and nothing
> else. The `gnome/` and `kde/` module directories are deleted, `plasma-manager` is out of the
> flake, and the greeter launches niri directly again.

## Why

Plasma was installed on 2026-08-26 as a second session at the greeter, to measure KWin's colour
management against ours (`subsystems/color-management/2026-08-26_kde-color-evaluation.md`). That
evaluation concluded: **KWin's advantage was that it ships no gamut correction**, which niri
reaches with the clamp off, and its warmth is a colour matrix, which niri now does natively
(`srgb-clamp` mode `warm`). Nothing was left to gain by keeping it.

GNOME went with it. It had been the enum's default since before the niri switch and was dead
weight — no host selected it.

## What a second desktop actually cost while it was here

Worth recording, because none of it was visible in the config:

- **The whole niri stack started under Plasma.** `graphical-session.target` is reached by every
  desktop, so noctalia-shell drew a second panel over Plasma's, swaybg fought its wallpaper,
  polkit-gnome sat beside polkit-kde, and four niri plugins talked to an IPC socket that was not
  there. Fixed by gating ten units on `ConditionEnvironment` plus `Requisite=niri.service`; the
  gates are kept as cheap insurance now that they are defensive rather than load-bearing.
- **It broke a `nixos-rebuild switch`.** Plasma rewrites `~/.gtkrc-2.0` to theme GTK apps. Home
  Manager backs up files it did not write, and the activation died on the *second* occurrence
  because a backup from a June experiment was still sitting there. Fixed with `force` on that
  file, which is right regardless: it has no durable content.
- **It silently changed the mouse pointer, system-wide.** Installing Plasma repointed
  `/share/icons/default` at `Inherits=breeze_cursors`. The pointer grew across the whole desktop
  with nothing in this repo changing — and Breeze was the *only* cursor theme on the machine, so
  removing Plasma would have left none at all. **The repo had never declared a cursor.** It does
  now: `home.pointerCursor` = Adwaita at 24 in `desktop/gtk.nix`, which covers the compositor,
  Wayland clients, XWayland and GTK in one place. _Amended 2026-09-04: the declaration is
  owned by `desktop/warm-pointer.nix` now, Adwaita-Warm at size 20 (`config.kdl`'s
  `cursor {}` block matches); gtk.nix only comments on it._

## What was NOT removed, deliberately

**KDE libraries stay, and that is correct.** Dolphin is the file manager and Filelight is the
disk-usage tool; both are KDE applications and pull Qt and KDE Frameworks. `breeze-icons` and
`kwallet` come with them. A closure grep for "kde" will therefore never come back empty, and
that is not leftover desktop.

The distinction that matters: **`plasma6`, `sddm` and `gnome` are `false`** — no desktop
environment, no second display manager, no second session at the greeter.

## The change

| | |
|---|---|
| deleted | `modules/features/desktop/gnome/`, `modules/features/desktop/kde/` |
| flake | `plasma-manager` input removed, plus its wiring in `mkHost.nix` and `home.nix` |
| enum | `gnome`/`plasma` dropped; `niri` is now the default and `headless` the only alternative |
| greeter | back to `--cmd niri-session`; the session picker is gone |
| profiles | a workstation defaults to `niri`, not `gnome` |
| fallbacks | four of the ~38 `or "gnome"` defaults in gate expressions became `or "niri"`; the rest still say gnome, which is harmless (that fallback only fires under standalone Home Manager, where the enum is absent) |
| added | `home.pointerCursor` (Adwaita 24), which had never been declared. _Amended 2026-09-04: now Adwaita-Warm at 20, owned by `desktop/warm-pointer.nix`_ |

## Reversing it

Add the enum value back, add a module that gates on it, and re-add whatever input it needs. The
deleted modules are in history at the commit before this one. **Do not** reintroduce a second
session at the greeter without re-reading the four costs above — every one of them was silent.
