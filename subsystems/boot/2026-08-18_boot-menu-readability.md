# The boot menu

**Status: rebooted 2026-08-19, mode 2 falsified, changed to mode 1 and unverified.** The
2026-08-18 change was switched and rebooted on 2026-08-19 and turned out to be a no-op:
this board has no console mode 2, so sd-boot wrapped back to mode 0 and the menu rendered
exactly as it had before. It also overturned the resolution story §1 and §3 were built on —
the graphics mode does not follow the console mode on this board (§5, the GOP row, including
why that is inferred and not measured) — and surfaced a second fault one layer down, in the
kernel console rather than the menu (§8). §7 is the procedure as it now stands, reordered so
that the step which actually produces information comes first.

The boot menu is the emergency path. It is what you reach when the machine will not come
up any other way, and until 2026-08-17 it was unusable in exactly the situation it exists
for: 300+ entries in a 3840x2160 text console drawn with a fixed bitmap font.

## 1. The problem

Three constraints, and the first two pull against each other.

**The font belongs to the firmware.** systemd-boot draws the menu through the UEFI Simple
Text Output protocol, so the glyphs are the board's, not ours. There is no font setting to
change, in this repo or anywhere else. The only lever is the console *mode*, which sets
how many character cells the screen is divided into.

**The graphics resolution does not follow the mode.** This was assumed until 2026-08-19 and
is wrong on this board. The GOP stays high across the mode change, so the firmware stretches
its bitmap font to fill whatever cell the mode implies: fewer columns means *wider* glyphs on
the same large surface, not a lower resolution the panel scales back up. Nothing during boot
is upscaled and no boot text is soft. The evidence for this is indirect and its limits are
set out in §5 — but the direction is not in doubt, because a mode change that lowered the
resolution could not leave the kernel messages microscopic (§8).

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
and the builder writes it into `loader.conf` verbatim as `console-mode <value>`. There is no
option that takes a raw mode number, so a board-specific mode above 2 cannot be *named*
declaratively.

It can still be *reached*, which this document previously denied. `extraInstallCommands` is
spliced into the install script after the builder has written `loader.conf`, so a `sed` there
can replace the line with any mode number the firmware actually has. That is the escape hatch
for a verified high mode, and the word "verified" is doing the work: it should only ever be
used for a number read off the menu with `r` (§6.4), never for a guess. Guessing at mode
numbers is what §4 and §4b are a record of.

## 3. What the first fix got wrong

2026-08-17 set `consoleMode = "0"` and `configurationLimit = 10`, and both overshot.

Mode 0 is 80x25, and if the surface is the panel's native 3840x2160 that is a 48x86 pixel
cell: glyphs roughly twice as tall as they are wide, on 25 rows that show almost nothing.
The exact numbers depend on the GOP resolution (§5), but the shape does not — 80 columns
over a wide framebuffer is what makes them oversized. This was written up at the time as
"enormous and soft, because the firmware drops the graphics resolution and the panel scales
it back up". The softness was never real (§1) — what is wrong with mode 0 is the cell
aspect, not upscaling. The conclusion held, but for the wrong reason, which is why the
replacement was chosen badly.

10 entries was chosen against "there are 300+ of them" without measuring how fast they
accumulate. At this machine's rate it covers about eight hours, so the menu could not
reach yesterday's known-good system, which is the case rollback exists for.

## 4. What changed 2026-08-18

`consoleMode = "2"` and `configurationLimit = 40`, in `modules/features/base/boot.nix`.

Mode 2 is the firmware's first non-standard mode. On AMI Aptio it is conventionally
100x31, which would give less upscaling, smaller glyphs, and 20 more columns. That is a
convention, not a fact about this board, and it is the single unverified assumption in the
change.

**It was wrong.** See §4b.

## 4b. What changed 2026-08-19

The reboot showed the menu still rendering at 80 columns with the same oversized glyphs.
80 columns is not 100x31, so this board has no mode 2, and §6.2 says what happens then:
`console_set_mode()` retries with `next_mode(+1)` and `next_mode()` wraps to
`CONSOLE_MODE_RANGE_MIN`, landing on mode 0. The menu had been on mode 0 the entire time
and the 2026-08-18 change never took effect.

`consoleMode = "1"`. 80x50 keeps the same 80 columns and halves the glyph height, with twice
the rows. UEFI lists mode 1 as optional, so this board may not have it
either — but the wrap makes that free: 1 → 2 → 0 ends on the mode we already have, so there
is no worse case than today. This is the first change here whose failure mode costs
nothing.

The 80-column cut is now accepted rather than fought. The entry line is 121 characters and
gets truncated, but the generation number sits at the front and survives any width, and
that is the field the emergency path actually needs. Chasing columns is what produced two
bad changes in a row.

`boot.kernelParams = [ "fbcon=font:TER16x32" ]`, for the separate fault in §8.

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
| **GOP resolution at kernel handoff** | **high, exact value unknown** — inferred, see below | operator observation of the kernel messages |
| Kernel built-in console fonts | 8x8, 8x16, TER16x32 | `CONFIG_FONT_*` in `/proc/config.gz` |
| Console font configured | none — `/etc/vconsole.conf` is `KEYMAP=us` and nothing else | the running system |

The GOP row reframes everything above it, so it is worth being exact about how weak the
evidence is. **It is not measured, and on this machine it cannot be.** The kernel replaces
`efifb` with `simpledrm`, which logs neither a mode nor a resolution — the boot log has no
framebuffer geometry in it at all. `/sys/class/graphics/fb0` is no help either: `nvidia-drm`
rebinds `fb0` about eight seconds in (`fbcon: nvidia-drmdrmfb (fb0) is primary device`), so
by the time anything can read it, its `virtual_size` describes NVIDIA's framebuffer sized to
the LG and says nothing about the firmware's. Reading 3840x2160 there and calling it the GOP
is a trap, and it was fallen into once on 2026-08-19 before being caught.

What the inference actually rests on is the kernel messages being *small*. fbcon draws them
with a built-in 8x16 font on whatever the EFI framebuffer is. A low-res GOP would give a
~80x30 grid of large glyphs; the operator sees a few tiny lines in the top-left corner
instead, which only happens on a large framebuffer. So the GOP is high, and since the menu
drawn moments earlier on that same surface has oversized glyphs, the console mode is not
what sets the resolution. That is enough to act on and not enough to write down as a number.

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

The 2026-08-18 run of this procedure stopped at step 2 and never reached step 3, which is
why a no-op change survived a whole reboot looking like a verdict on mode 2. Step 3 is the
only step that produces information, and it is now first.

1. `sudo nixos-rebuild switch`, then check the half that needs no reboot:
   `sudo cat /boot/loader/loader.conf` shows `console-mode 1`, and
   `sudo ls /boot/loader/entries | wc -l` shows 40.
2. Reboot once, and at the menu **press `r` regardless of how it looks**. It cycles only
   the modes this firmware supports, redraws immediately, and prints `Console mode changed
   to N`. Write down every number it visits and what each looks like. This is the only way
   the mode list is ever observable (§2), it costs nothing, and one pass ends the guessing
   that produced §4 and §4b. Stop on the best one and boot; it persists in NVRAM.
3. Reconcile afterwards. If the winning number is 0, 1, or 2, set `consoleMode` to match and
   press `R` at the next natural reboot so this repo is the truth again. If it is 3 or
   higher, name it through `extraInstallCommands` (§2) — now that the number is verified,
   that is legitimate rather than a guess — and press `R` so the declarative value is what
   applies.
4. Record the full mode list in §5 whichever way it goes. It is the one fact about this
   board that no future session can rediscover without another reboot.

Verify the kernel-console half at the same reboot: the messages after selecting an entry
should be about the size a console is on a 1080p screen. If they are still microscopic, the
`fbcon=font:` parameter did not take (§8).

Iterating by rebuilding instead of by pressing `r` is what turns this into repeated
restarts. That is the only way it gets expensive.

## 8. The other fault: the kernel console

Everything above is about the menu, which the firmware draws. The moment an entry is
selected the firmware is out of the picture and Linux draws the console itself, and that is
a separate fault with a separate fix — it was reported together with the menu problem on
2026-08-19 as if it were one broken screen.

Nothing in this config sets a console font (§5), so fbcon uses the kernel's built-in 8x16.
On a framebuffer this size that is roughly a 480x135 character grid with glyphs about 1.5mm
tall, and because `loglevel=4` only lets a dozen or so lines through, they sit in the
top-left corner and nowhere else. Nothing is wrong with the framebuffer; the font is simply
sized for a screen from 1995.

`boot.kernelParams = [ "fbcon=font:TER16x32" ]`. `CONFIG_FONT_TER16x32=y` is already compiled
into this kernel (§5), so the parameter needs no font package, no initrd copy, and no
`systemd-vconsole-setup` — it applies to the first line fbcon draws, including anything the
initrd prints before the root filesystem exists, which is exactly when this console matters.
Doubling the cell to 16x32 gives a 240x67 grid, the apparent glyph size an 8x16 console has
on a 1080p screen.

`console.font` with `console.earlySetup = true` is the more common NixOS answer and was not
used: it only takes effect once vconsole-setup runs, it pulls in a font package to express
the same 16x32 cell, and `earlySetup` exists to buy back coverage the kernel parameter never
loses in the first place.

## 9. What this subsystem owns

- `modules/features/base/boot.nix` — systemd-boot on UEFI, the EFI variable permission,
  the console mode, the entry count, and the `fbcon` console font.
- `modules/features/base/generations.nix` — the label every menu entry displays, and the
  `system.configurationRevision` that maps a generation back to a commit.

Most kernel command line arguments arrive from elsewhere and are not this subsystem's to own,
though they land on the same line: `security/hardening.nix` (the hardening parameters) and
`power/devices.nix`. `fbcon=font:` is the exception and belongs here (§8): it is not a kernel
policy setting but the second half of the same legibility problem the console mode addresses,
and splitting the two across modules is how it stayed invisible for as long as it did.
`security/hidden-disks.nix` documents the related boundary — the firmware and systemd-boot
never consult udev, so hiding a disk from Linux does not hide it from the menu.

**Staged, not built:** LUKS and TPM, then lanzaboote for secure boot (`backlog/2026-08-19_staged-rollout.md` step 5).
That step is the largest remaining hole in the design, because the age key guarding the
backup credentials sits in plaintext on an unencrypted root disk. When it lands it lands
here, and it changes what the boot menu is: with lanzaboote, entries are signed and an
unsigned generation is not bootable, which makes this subsystem's readability question a
security question too.
