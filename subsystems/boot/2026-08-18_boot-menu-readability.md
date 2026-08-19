# The boot menu

**Status: changed 2026-08-18, unverified.** The change is committed and evaluates, but
nothing has been switched or rebooted, and the one setting that matters cannot be checked
from a running system. §7 is the procedure that settles it, and it is written to take one
reboot rather than a cycle of them.

The boot menu is the emergency path. It is what you reach when the machine will not come
up any other way, and until 2026-08-17 it was unusable in exactly the situation it exists
for: 300+ entries in a 3840x2160 text console drawn with a fixed bitmap font.

## 1. The problem

Two faults at once, and fixing either alone makes the other worse.

**The font belongs to the firmware.** systemd-boot draws the menu through the UEFI Simple
Text Output protocol, so the glyphs are the board's, not ours. There is no font setting to
change, in this repo or anywhere else. The only lever is the console *mode*, which sets
how many character cells the screen is divided into, and the firmware picks a graphics
resolution to match. Fewer cells means bigger text and less of it.

**The entry count fights the cell count.** Every system generation is one menu entry, and
this machine has 371 of them. A mode with big readable glyphs has few rows, so a long
list becomes a scrolling exercise at the exact moment you are trying to get a dead machine
back. The two settings are one decision, not two.

## 2. The one lever, and its limits

UEFI fixes only the first two console modes. Mode 0 is 80x25 and mode 1 is 80x50; from
mode 2 onward the list is whatever the OEM put there, and there is no way to enumerate it
from Linux. EFI console modes exist only before `ExitBootServices`, so the running system
cannot see them — the boot menu itself is the only place the list is visible.

The NixOS option narrows it further. `boot.loader.systemd-boot.consoleMode` is an enum of
`"0"`, `"1"`, `"2"`, `"5"` (a SteamDeck horizontal mode), `"auto"`, `"max"`, and `"keep"`,
and there is no `extraConfig` escape hatch on this module. A board-specific mode above 2
cannot be named declaratively at all.

## 3. What the first fix got wrong

2026-08-17 set `consoleMode = "0"` and `configurationLimit = 10`, and both overshot.

Mode 0 is 80x25. The firmware drops the graphics resolution to something small and the
panel scales it back up, so the glyphs came out enormous and soft — legible, but three
times the size anyone needs, on 25 rows that show almost nothing.

10 entries was chosen against "there are 300+ of them" without measuring how fast they
accumulate. At this machine's rate it covers about eight hours, so the menu could not
reach yesterday's known-good system, which is the case rollback exists for.

## 4. What changed 2026-08-18

`consoleMode = "2"` and `configurationLimit = 40`, in `modules/features/base/boot.nix`.

Mode 2 is the firmware's first non-standard mode. On AMI Aptio it is conventionally
100x31, which would give less upscaling, smaller glyphs, and 20 more columns. That is a
convention, not a fact about this board, and it is the single unverified assumption in the
change.

The columns matter as much as the rows. Every generation entry is written with the same
`title NixOS`, so systemd-boot disambiguates them by appending the version field, and a
line comes out as:

```text
NixOS (Generation 371 NixOS Zokor 2026-08-18_07h06m21s-nixos-workstation-niri-26.11 (Linux 6.18.42), built on 2026-08-18)
```

That is 121 characters, and it is cut at the console width rather than wrapped. At 80
columns the timestamp survives and the kernel version does not. At 100 columns most of it
does.

40 entries covers about a day and a quarter, and costs nothing. §5 is why.

## 5. Evidence from this machine

| Measurement | Value | Source |
| --- | --- | --- |
| ESP | `/dev/nvme0n1p1`, 1022 MiB, 42 MiB used, 981 MiB free | `df -h /boot` |
| Kernel + initrd, 6.18.42 | 13.0 + 28.2 = 41.2 MiB | `ls -lL` on the store paths |
| Unique kernel+initrd pairs across the 40 newest generations | **1** | `readlink -f` on each `system-N-link` |
| Generations | 371 highest, 357 profile links | `/nix/var/nix/profiles` |
| Rebuild rate | gen 332 at 2026-08-16 18:44 → gen 371 at 2026-08-18 01:13: 39 in 30.5 h, ~31/day | link mtimes |
| Firmware | MSI PRO B850-P WIFI (MS-7E56), AMI 5.41, BIOS 2.A07 (2026-03-19), UEFI 2.110 | DMI, `LoaderFirmwareInfo` |

The third row is the one that decides the entry count. Entries reference their kernel and
initrd by store path, so generations that share a kernel share the file on the ESP: the 40
newest all point at one 6.18.42 pair, which is the whole 42 MiB the partition is using.
The ESP only grows by another ~41 MiB per kernel bump that stays inside the window, and at
~31 rebuilds a day a 40-entry window spans about a day, so it can hold two kernels at
most. There is room for roughly 23 more pairs.

Nothing prunes generations automatically (`base/nix.nix` sets `nix.gc.options = ""`
deliberately), so `configurationLimit` is purely a menu decision. It never destroys a
rollback target: everything older stays in `/nix/var/nix/profiles`, in git, and in NixOS
Manager.

## 6. What systemd-boot actually does

Read out of the systemd sources rather than assumed, because three of these are the
opposite of what they look like.

1. **`"auto"` is a no-op on this problem.** `get_auto_mode()` keeps the current mode
   whenever the screen area divided by the text viewport area is under 10, computed with
   an 8x19 cell. A text console that fills a 4K screen is always under that ratio, so auto
   declares it readable and changes nothing. It is built for the opposite fault — a small
   console island on a large framebuffer — and reads as the obvious answer here while
   doing nothing.
2. **A missing mode 2 wraps to mode 0, it does not step down to mode 1.** On failure
   `console_set_mode()` retries with `next_mode(target, +1)`, and `next_mode()` returns
   `CONSOLE_MODE_RANGE_MIN` once the mode reaches `MaxMode-1`. So the worst case of `"2"`
   is the giant font we already had, and the fallback to `"1"` is a manual edit. Nothing
   self-corrects.
3. **The menu scrolls, so entry count is independent of row count.** `visible_max` is
   `y_max - 2`, and the viewport re-centers on the highlighted entry unless it is near
   either end. 40 entries render correctly on a 25-, 31-, or 50-row console.
4. **`r` at the menu cycles the supported modes live** and prints `Console mode changed to
   N`, skipping modes the firmware rejects. `R` resets to the configured one. This is the
   only way to see what a board actually offers.
5. **The EFI variable outranks this repo.** The mode chosen with `r` is written to
   `LoaderConfigConsoleMode` non-volatile when the menu exits, and startup applies
   `console_mode_efivar` in preference to the `console-mode` line from `loader.conf`. Once
   anyone presses `r`, `boot.nix` stops describing the machine until `R` clears the
   variable. Worth knowing before touching that key casually.

## 7. The procedure at the next reboot

The point of this order is that a wrong guess about mode 2 costs zero extra reboots.

1. `sudo nixos-rebuild switch`, then check the half that needs no reboot:
   `sudo cat /boot/loader/loader.conf` shows `console-mode 2`, and
   `sudo ls /boot/loader/entries | wc -l` shows 40.
2. Reboot once. If the menu is readable, done.
3. If it is not, **do not reboot again** — press `r` at the menu. It cycles only the modes
   this firmware supports, redraws immediately, and prints the mode number. Stop on the one
   that looks right and boot. It persists in NVRAM without a rebuild.
4. Reconcile afterwards. If the winning number is 0, 1, or 2, set `consoleMode` to match
   and press `R` at the next natural reboot so this repo is the truth again. If it is 3 or
   higher, the enum cannot express it (§2); the EFI variable already holds the right
   behavior, so record the number here and treat the reconciliation as cosmetic.

Iterating by rebuilding instead of by pressing `r` is what turns this into repeated
restarts. That is the only way it gets expensive.

## 8. What this subsystem owns

- `modules/features/base/boot.nix` — systemd-boot on UEFI, the EFI variable permission,
  the console mode, and the entry count.
- `modules/features/base/generations.nix` — the label every menu entry displays, and the
  `system.configurationRevision` that maps a generation back to a commit.

Kernel command line arguments arrive from elsewhere and are not this subsystem's to own,
though they land on the same line: `security/hardening.nix` (the hardening parameters) and
`power/devices.nix`. `security/hidden-disks.nix` documents the related boundary — the
firmware and systemd-boot never consult udev, so hiding a disk from Linux does not hide it
from the menu.

**Staged, not built:** LUKS and TPM, then lanzaboote for secure boot (`backlog/2026-08-19_staged-rollout.md` step 5).
That step is the largest remaining hole in the design, because the age key guarding the
backup credentials sits in plaintext on an unencrypted root disk. When it lands it lands
here, and it changes what the boot menu is: with lanzaboote, entries are signed and an
unsigned generation is not bootable, which makes this subsystem's readability question a
security question too.
