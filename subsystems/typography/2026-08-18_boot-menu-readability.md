# The boot menu

**Status: the island is gone and confirmed by capture (§11) — one full-screen console in
both boot phases, tuigreet centered. What is left is glyph size, now a font problem and
not a resolution one: `console.font = "ter-u12n"` is built, committed and booted, and NOT
in effect after nvidia-drm takes fb0 — every capture since (20 boots, 2026-09-03 21:02 to
2026-09-04 01:03) and the live VT read `tty1: 48 128`, the 8x16 grid; see the 2026-09-04
note at the end of §11. Open, not fixed.
The menu half held at the 2026-08-21 boot (right-sized generation list,
operator-confirmed), but the `r` survey in §7 has still not run, so this board's mode
list stays unknown.** Three earlier attempts at this problem were wrong in instructive
ways (§8); the island design §6 describes is the fourth, kept as the mechanism record.
Note when reading §3 and §6: their 800x600 handover framebuffer belongs to the old mode-2
boots, and mode 1 now hands over 1280x1024 (§11).

The boot menu is the emergency path. It is what you reach when the machine will not come
up any other way, and until 2026-08-17 it was unusable in exactly the situation it exists
for: 300+ entries in a native-resolution text console drawn with a fixed bitmap font.

## 1. The problem

Three constraints, and the first two pull against each other.

**The font belongs to the firmware.** systemd-boot draws the menu through the UEFI Simple
Text Output protocol, so the glyphs are the board's, not ours. There is no font setting to
change, in this repo or anywhere else. The only lever is the console *mode*, which sets
how many character cells the screen is divided into.

**The graphics resolution follows the mode.** The firmware picks a graphics mode to match
the console mode, and the panel upscales whatever it gets: at the 2026-08-19 boots the
kernel inherited an 800x600 framebuffer (§3). Fewer, larger cells therefore also mean a
softer image — readability and sharpness pull against each other inside the same lever.

**The entry count fights the cell count.** Every system generation is one menu entry, and
this machine has 371 of them. A mode with big readable glyphs has few rows, so a long
list becomes a scrolling exercise at the exact moment you are trying to get a dead machine
back. The two settings are one decision, not two.

## 2. The one lever, and its limits

UEFI fixes only the first two console modes. Mode 0 is 80x25 and mode 1 is 80x50 (listed
as optional); from mode 2 onward the list is whatever the OEM put there, and there is no
way to enumerate it from Linux. EFI console modes exist only before `ExitBootServices`,
so the running system cannot see them — the boot menu itself is the only place the list
is visible.

The NixOS option narrows it further. `boot.loader.systemd-boot.consoleMode` is an enum of
`"0"`, `"1"`, `"2"`, `"5"` (a SteamDeck horizontal mode), `"auto"`, `"max"`, and `"keep"`,
and the builder writes it into `loader.conf` verbatim as `console-mode <value>`. There is
no option that takes a raw mode number, so a board-specific mode above 2 cannot be *named*
declaratively.

It can still be *reached*. `extraInstallCommands` is spliced into the install script after
the builder has written `loader.conf`, and nothing rewrites the file later, so a `sed`
there sticks. That is the escape hatch for a verified high mode, and the word "verified"
is doing the work: it may only ever carry a number read off the menu with `r` (§5.4),
never a guess. Guessing at mode numbers is what §8 is a record of.

## 3. Evidence from this machine

| Measurement | Value | Source |
| --- | --- | --- |
| ESP | `/dev/nvme0n1p1`, 1022 MiB, 42 MiB used, 981 MiB free | `df -h /boot` |
| Kernel + initrd, 6.18.42 | 13.0 + 28.2 = 41.2 MiB | `ls -lL` on the store paths |
| Unique kernel+initrd pairs across the 40 newest generations | **1** | `readlink -f` on each `system-N-link` |
| Generations | 371 highest, 357 profile links | `/nix/var/nix/profiles` |
| Rebuild rate | gen 332 at 2026-08-16 18:44 → gen 371 at 2026-08-18 01:13: 39 in 30.5 h, ~31/day | link mtimes |
| Firmware | MSI PRO B850-P WIFI (MS-7E56), AMI 5.41, BIOS 2.A07 (2026-03-19), UEFI 2.110 | DMI, `LoaderFirmwareInfo` |
| **EFI framebuffer at kernel handoff, both mode-2 boots** | **800x600** — `Console: switching to colour frame buffer device 100x37` (100 cols x 8 px = 800; 37 rows = 600/16 floored; strictly the grid pins 800-807 x 592-607, and 800x600 is the standard mode in that box) | journal `-k`, boots of 2026-08-18 20:10:56 and 2026-08-19 05:12:37 |
| Kernel console after nvidia-drm binds (~7 s in) | **1024x768 island** on a 3840x2160 fb — `Console: switching to colour frame buffer device 128x48` (exactly 1024x768 at 8x16) | same journals |
| Kernel built-in console fonts | 8x8, 8x16, TER16x32 | `CONFIG_FONT_*` in `/proc/config.gz` |
| Console font configured | none — `/etc/vconsole.conf` is `KEYMAP=us` and nothing else (as of 2026-08-18; `FONT=ter-u12n` since 2026-08-23, §11) | the running system |

The framebuffer rows are quoted verbatim because nothing else durable holds them:
`loglevel=4` gates what reaches the screen, not the journal, and journal retention on this
machine is under a day, so this evidence expires hours after any boot that produces it.

What 800x600 says about the menu: under the EFI 8x19 system font it is 100x31, the AMI
convention for mode 2. It does not prove the firmware was in mode 2 — the kernel sees the
graphics mode, not the text grid — but it is exactly what mode 2 working would look like,
and it rules out a resolution that never leaves 4K.

Two proxies for this geometry look authoritative and measure the wrong layer (both were
fallen for once, §8.3):

- `/sys/class/graphics/fb0` describes NVIDIA's framebuffer within seconds of boot
  (`virtual_size` read 3840,2160 then; 3840,2234 since plug day, §10), not the
  firmware's.
- The visible size of kernel text says nothing about the framebuffer either: the tiny
  top-left text is the 1024x768 nvidia console island sitting unscaled on the 4K panel
  (§6).

The unique-pairs row is the one that decides the entry count. Entries reference their
kernel and initrd by store path, so generations that share a kernel share the file on the
ESP: the 40 newest all point at one 6.18.42 pair, which is the whole 42 MiB the partition
is using. The ESP only grows by another ~41 MiB per kernel bump that stays inside the
window, and at ~31 rebuilds a day a 40-entry window spans about a day, so it holds two
kernels at most. There is room for roughly 23 more pairs.

Nothing prunes generations automatically (`base/nix.nix` sets `nix.gc.options = ""`
deliberately), so `configurationLimit` is purely a menu decision. It never destroys a
rollback target: everything older stays in `/nix/var/nix/profiles`, in git, and in NixOS
Manager.

## 4. What is configured now, and why

Two of the settings live in `modules/features/base/boot.nix`; the kernel-console
`video=` pair lives in `niri-desktops.nix` (§10).

**`consoleMode = "1"`**, as a guess with bounded cost rather than a conclusion: 0 is known
worse (bigger cells still, §8.1), 2 is the menu just rejected (§8.2), and 1 is the only
untested value the enum can name. If mode 1 is missing, sd-boot fails upward — on a board
with a real mode 2 that lands back on today's menu, on one with nothing above mode 0 it
lands on 0 (§5.2). One reboot bounds either outcome, and the `r` survey at that same
reboot (§7) is what actually decides.

**`configurationLimit = 40`** covers about a day and a quarter at this machine's rebuild
rate, and costs nothing (§3). On the entry line it protects: every generation is written
with the same `title NixOS`, so systemd-boot disambiguates by appending the version field,
and a line comes out as:

```text
NixOS (Generation 371 NixOS Zokor 2026-08-18_07h06m21s-nixos-workstation-niri-26.11 (Linux 6.18.42), built on 2026-08-18)
```

That is 121 characters, cut at the console width rather than wrapped. At 80 columns the
timestamp survives and the kernel version does not; at 100 most of the line does. The
generation number leads the line and survives any width, and that is the field the
emergency path needs — column count is a tiebreaker in the `r` survey, not a goal to
chase.

**No console font parameter.** The kernel console is §10's arrangement: `video=` lines in
`niri-desktops.nix` boot the primary at the 1024x768 console floor, the panel upscales
it, and at that size the kernel's default 8x16 is the right font.

_Superseded by §11 (2026-08-23): `base/boot.nix` sets `console.font = "ter-u12n"` with
`earlySetup`. Built; per the 2026-09-04 note there, not in effect after the driver takeover._

## 5. What systemd-boot actually does

Read out of the systemd sources (v260, matching the installed loader), because three of
these are the opposite of what they look like.

1. **`"auto"` is a no-op on this problem, via its small-mode exit.** `get_auto_mode()`
   keeps any mode whose resolution is at most 1920x1080 before any other check runs, so it
   blesses the 800x600 mode as-is.
2. **A mode the firmware lacks fails upward and wraps, never downward.** On failure
   `console_set_mode()` retries with `next_mode(target, +1)`, and `next_mode()` returns
   `CONSOLE_MODE_RANGE_MIN` (mode 0) once the mode reaches `MaxMode-1`. Concretely: a
   missing mode 2 on a two-mode board lands on 0, and a missing mode 1 lands on mode 2
   when one exists, on 0 when not. Nothing steps down to the next-smaller mode, and
   nothing self-corrects.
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

## 6. The other fault: the kernel console

Everything above is about the menu, which the firmware draws. The moment an entry is
selected the firmware is out of the picture and Linux draws the console itself, and that
is a separate fault with a separate fix — the two were reported together on 2026-08-19 as
one broken screen.

Two kernel consoles appear in sequence, and both geometries are measured (§3). simpledrm
inherits the 800x600 EFI framebuffer and draws 100x37 cells with the kernel's built-in
8x16 font, upscaled to fill the panel — large and legible, gone in about seven seconds.
Then nvidia-drm takes fb0 and the console becomes 128x48: a 1024x768 region drawn 1:1 in
a corner of the 4K panel. 1024x768 is exactly DP-1's `video=`-forced mode (those
parameters belong to the power and display modules, not here), but how nvidia picks the
console size across heads is not pinned down — the same journal shows it rejecting DP-2's
forced 3456x2234 (`User-defined mode not supported`), so "the smallest forced mode" is not
the mechanism. The geometry is measured; the pick logic is not. That island is the "tiny
text in the top-left": the font never changed, the surface under it did, and `loglevel=4`
letting only a dozen lines through is why the island is mostly empty.

`fbcon=font:TER16x32` is the fix. `CONFIG_FONT_TER16x32=y` is already compiled into this
kernel (§3), so the parameter needs no font package, no initrd copy, and no
`systemd-vconsole-setup` — and with no `FONT=` in vconsole.conf, vconsole-setup leaves the
console font alone, so nothing later resets it. It applies from the first line fbcon
draws, initrd included. Expected result: 50x18 during the simpledrm phase and a 64x24
island after nvidia binds — glyphs twice the size in both phases, still in the corner in
the second.

The parameter only earns its keep because these framebuffers are small. Left alone, the
kernel picks its default console font by framebuffer size and would choose TER16x32 by
itself on anything roughly 2560 px wide or more (verified in the v6.12 font tables; the
running 6.18 is assumed to match). The observed 8x16 at takeover is itself one more piece
of evidence that the handoff framebuffer was small. If the `video=` parameters ever
change, this behavior moves with them.

`console.font` with `console.earlySetup = true` is the more common NixOS answer and was
not used: it only takes effect once vconsole-setup runs, it pulls in a font package to
express the same 16x32 cell, and `earlySetup` exists to buy back coverage the kernel
parameter never loses in the first place.

Superseded 2026-08-22: §10 designs the island itself away rather than refonting it. The
mechanism this section measured stands, and §10 closes the pick-logic question it left
open.

## 7. The procedure at the next reboot

The switch has run (generation 469 carries the §10 revision and the evidence capture);
what remains needs the console.

1. Confirm the half that needs no reboot, if not already done:
   `sudo cat /boot/loader/loader.conf` shows `console-mode 1`, and
   `sudo ls /boot/loader/entries | wc -l` shows 40.
2. Reboot once, and at the menu **press `r` regardless of how it looks**. It cycles only
   the modes this firmware supports, redraws immediately, and prints `Console mode changed
   to N`. Write down every number it visits and what each looks like — that list settles
   in one pass whether mode 2 exists, whether mode 1 exists, and whether anything better
   sits above them. This is the only place the mode list is ever observable (§2), and one
   pass ends the guessing recorded in §8. Stop on the best one and boot; it persists in
   NVRAM.
3. Reconcile afterwards. If the winning number is 0, 1, or 2, set `consoleMode` to match
   and press `R` at the next natural reboot so this repo is the truth again. If it is 3 or
   higher, name it through `extraInstallCommands` (§2) — legitimate now that the number is
   verified — and press `R` so the declarative value is what applies.
4. Record the full mode list in §3 whichever way it goes. It is the one fact about this
   board that no future session can rediscover without another reboot.

Verify the kernel-console half at the same reboot, against the right expectation: the tiny
top-left text does not move and does not fill the screen — it is a 1024x768 island (§6) —
it gets twice as large, wrapping near 64 columns. Judge the parameter by glyph size only.
Expecting full-screen normal-sized text and declaring the parameter failed is the
ready-made misdiagnosis here.

Superseded for the kernel-console half, 2026-08-22: §10 changes what the reboot should
show — a full-screen console in every phase and no island. Step 2, the `r` survey, is
untouched and still owed.

Iterating by rebuilding instead of by pressing `r` is what turns this into repeated
restarts. That is the only way it gets expensive.

## 8. Wrong turns, kept on purpose

Three attempts in three days were wrong. Each encodes a trap that will look plausible
again, which is why this section exists.

**8.1 — 2026-08-17: `consoleMode = "0"`, `configurationLimit = 10`.** Both overshot. The
write-up said the firmware drops the graphics resolution, the panel scales it back up, and
the glyphs come out enormous and soft — that mechanism was right, and a later revision
that called the softness "never real" was itself the error (§8.3). What mode 0 got wrong
is proportion: 25 rows show almost nothing, and the glyphs are far larger than legibility
needs. 10 entries was chosen against "there are 300+ of them" without measuring the
rebuild rate; it covered about eight hours, so the menu could not reach yesterday's
known-good system, the case rollback exists for.

**8.2 — 2026-08-18: `consoleMode = "2"`.** Set on the AMI convention that mode 2 is
100x31 — a convention, not a fact about this board, and the single unverified assumption
in the change. The reboot could not confirm or deny it: the menu came up large and blurry,
which is what 100x31 at 800x600 upscaled to a 4K panel looks like, so mode 2 most likely
exists and took effect and was simply not good enough. The lesson is that a reboot spent
without pressing `r` produces no information about the mode list at all.

**8.3 — 2026-08-19 morning: the retracted analysis.** A same-day pass concluded "the
board has no mode 2, sd-boot wrapped to mode 0, and the GOP never leaves 4K", and shipped
it before the journal was checked. It rested on the two proxies §3 warns about: reading
NVIDIA's `fb0` and calling it the firmware's framebuffer, and inferring a large surface
from small text that was actually the 1024x768 island. The journal of those same boots
falsified both within hours. Smaller claims from the same pass needed correcting too: the
"auto" keep was attributed to the screen-to-viewport area ratio (it is the at-most
1920x1080 early exit, §5.1); the fail-upward path was described as "1 → 2 → 0" on a board
without mode 2 (a missing mode 1 lands on a real mode 2, §5.2); and the fbcon fix was
given an acceptance test — "full-screen 1080p-sized text" — that its own island geometry
guarantees would fail. The lessons: the journal outranks every proxy, quote evidence into
this file before retention eats it, and a falsifying observation ("the menu still renders
at 80 columns") has to be an actual measurement, which that one never was.

## 9. What this subsystem owns

- `modules/features/base/boot.nix` — systemd-boot on UEFI, the EFI variable permission,
  the console mode, and the entry count.
- `modules/features/base/generations.nix` — the label every menu entry displays, and the
  `system.configurationRevision` that maps a generation back to a commit.
- `modules/features/base/boot-console-evidence.nix` — the per-boot capture of exactly
  this file's evidence class (console geometry, fbdev journal lines, live sysfs and
  tty state) into `/var/lib/boot-console`, newest twenty kept, because retention
  expires the journal before it can be quoted (§3, §10).

Most kernel command line arguments arrive from elsewhere and are not this subsystem's to
own, though they land on the same line: `security/hardening.nix` (the hardening
parameters) and `power/devices.nix`. The kernel-console half of the legibility problem
travels with the `video=` parameters in `niri-desktops.nix` (§10): the parking force is
what sets the console floor, so the compensating primary-output mode lives beside it,
one comment covering both — co-locating cause and compensation is the same lesson that
once put `fbcon=font:` in this file. `security/hidden-disks.nix` documents the related
boundary — the firmware and systemd-boot never consult udev, so hiding a disk from Linux
does not hide it from the menu.

**Staged, not built:** LUKS and TPM, then lanzaboote for secure boot
(`backlog/2026-08-19_staged-rollout.md` step 5). That step is the largest remaining hole
in the design, because the age key guarding the backup credentials sits in plaintext on an
unencrypted root disk. When it lands it lands here, and it changes what the boot menu is:
with lanzaboote, entries are signed and an unsigned generation is not bootable, which
makes this subsystem's readability question a security question too.

_Amended 2026-09-04: landed 2026-09-03. Root is LUKS2+btrfs (`cryptroot` on nvme0n1p2,
`hardware/nixos-scepter.nix`), `my.boot.tpm2Unlock.enable` and `my.boot.secureBoot.enable` are true
in the host, and the chain is recorded in
`subsystems/security/boot/2026-09-04_secure-boot-chain.md`. The age-key hole above closed
with it._

## 10. 2026-08-22: the island is designed away

The 2026-08-21 boot delivered exactly what §6 and §7 designed — giant 50x18 text through
the simpledrm phase, then a 64x24 TER16x32 island with the tuigreet login box centered
inside it, in the top-left of the 4K panel — and seeing it settled what §7 left open: the
designed outcome is not good enough. Both halves came back as faults ("really big"
scrolling text, a "little window in the top left" asking for the password). This section
revises the design; nothing §6 measured was wrong.

**The pick logic §6 left open is now pinned.** Live probes of that boot, taken
2026-08-22 (the journal was already vacuumed; these are sysfs and the live VT, durable
only while that boot ran):

| Measurement | Value | Source |
| --- | --- | --- |
| VT1 grid under nvidia-drm | 64x24 — 1024x768 at TER16x32 | `sudo stty -F /dev/tty1 size` |
| fb0 surface | 3840,2234 | `/sys/class/graphics/fb0/virtual_size` |
| Heads lit at fbdev setup | DP-1 1024x768 (forced), DP-2 3456x2234 (inferred from the surface height, below), DP-3 3840x2160 (same arithmetic, width), HDMI-A-2 1920x1080 (EDID preferred; its whole list is 1080p-or-under, so it can bind neither extreme) | sysfs `status`/`modes`, surface arithmetic |
| 1024x768@60 in the LG's EDID | established-timings byte 36 = `0x08`, exactly that bit | `od` on sysfs `edid` |

The surface is the per-axis maximum over the heads' picked modes — 3840 wide from DP-3,
and 2234 tall reachable only through the plug's 3456x2234, which pins DP-2's picked mode
as the Mac mode (sysfs lists 1920x1080 first for DP-2, but list order is not the
preferred flag, and reading it as one would be an §8.3-class proxy error; §3's 3840,2160
surface predates plug day for the same reason) — and the console grid is the per-axis
minimum over the same picked modes, drawn 1:1 top-left so every head can show all of it.
Picked modes, not full mode lists: had the minimum run over the lists, DP-3's own
640x480 would have set a 40x15 grid, and the measured 64x24 rules that out. That is
stock drm_fb_helper behavior. "DP-1's forced mode" and "the smallest head" were the same
number all along, which is why §6 could not tell them apart; the rejected 3456x2234 was
the other mechanism entirely — nvidia-drm validates every mode against the sink's EDID
(`network/sunshine.nix`, the finding that forced the plug's EEPROM reflash rather than
any software EDID injection). That same finding closes the tempting exit here: DP-1 has
no sink, so no EDID, so nothing above 1024x768, ever. The floor is hardware.

**The revision inverts the fix: stop refonting the island, boot the primary at the
floor.** `video=DP-3:1024x768@60` (in `niri-desktops.nix`, beside the DP-1 force that
sets the floor, one comment covering both) is a mode hint with no force flag, naming the
established timing the LG's EDID really offers. nvidia-drm's fbdev then drives the LG at
1024x768: the console grid equals the viewport, and the panel's scaler fills the screen
with it — the same upscale the 800x600 menu already rides, on the same panel that
already proved it handles a 4:3 frame acceptably. If nvidia ever rejects the hint, the
failure is benign: preferred 4K, and the island returns exactly as it was.

`fbcon=font:TER16x32` is deleted in the same change. It was sized for an island read at
4K pixel density; on an upscaled full-screen console it is what "really big" text is
made of. At these framebuffer sizes the kernel default is 8x16 (§6's font-table note,
read in reverse), giving 100x37 through the simpledrm phase — unchanged, the geometry §6
called large and legible — and 128x48 after nvidia binds, a near match for the menu
density already accepted. All three boot phases now share one shape: a small 4:3
framebuffer scaled to fill the panel.

**Expected at the reboot, in order:** the menu as before; 100x37 kernel text filling the
screen for about seven seconds; a blink as nvidia-drm re-modes the LG; then a 128x48
console, still filling the screen, slightly denser, with tuigreet's box centered on the
panel. VT switches out of niri (Ctrl+Alt+F-key) land on that same full-screen console
instead of the island. niri is untouched: `config.kdl` carries no DP-3 mode line, niri
picks the EDID-preferred 4K at session start, and a command-line mode hint does not
change EDID preference. Judge the change by where the login box sits and by the absence
of a corner island in any phase; glyph size should read near the menu's throughout.
Switched as generation 467.

Reconciliation no longer races retention: `boot-console-evidence.nix` (added with this
revision, generation 469) captures the geometry lines and live sysfs/tty state to
`/var/lib/boot-console` at every boot, so the verdict — including any "User-defined
mode not supported" rejection — can be read from the capture whenever. Its first run
recorded the pre-reboot baseline: the island's `tty1: 24 64` under the old command
line, and "(no matching lines)" from the journal, the retention gap it exists to close.

## 11. 2026-08-23: the island is gone, and the font becomes the dial

§10's revision was reached and confirmed by capture. `/var/lib/boot-console/2026-08-23_console-212704.log`,
the first boot under `video=DP-3:1024x768@60`:

| Measurement | Value |
| --- | --- |
| simpledrm phase | `Console: switching to colour frame buffer device 160x64` — 1280x1024 at 8x16 |
| nvidia-drm phase | `Console: switching to colour frame buffer device 128x48` — 1024x768 at 8x16 |
| VT1 grid | `tty1: 48 128` |
| DP-1 top mode | 1024x768, still |

Two things §10 predicted differently. The menu's handover framebuffer is **1280x1024, not
800x600**: `consoleMode = "1"` gives a *larger* graphics mode than the mode-2 boots §3
measured, so §6's "100x37 for seven seconds" is now 160x64. And the island is genuinely
gone — one full-screen console in both phases, tuigreet centered on the panel — which was
the whole point of the revision.

**The remaining fault is size, and it is a font problem now.** The operator read both
phases as "a bit large" against the boot menu, and the two phases do not match each other:
128x48 is visibly chunkier than the 160x64 that precedes it, so the text *grows* at the
nvidia handoff. Resolution cannot answer it — §10 established the 1024x768 floor is
hardware (no sink on DP-1, and nvidia-drm refuses every non-EDID mode) — so the only dial
left is the glyph.

`console.font = "ter-u12n"` with `console.earlySetup = true` (`base/boot.nix`). Terminus
6x12 takes the phases to 213x85 and 170x64: the nvidia phase lands on the density the
simpledrm phase already had, so the two stop disagreeing, and both come down about a
quarter. `earlySetup` puts setfont in the initrd — verified in the built closure, the
initrd carries `/etc/kbd/consolefonts/ter-u12n.psf.gz` and `FONT=ter-u12n` in its own
`/etc/vconsole.conf` — so the scrolling text is covered and not just tuigreet. This is a
userspace `setfont`, not `fbcon=font:`; the cmdline stays free of font parameters, and the
kernel's own first lines (before the initrd) keep the built-in 8x16.

The 'u' variants, not 'v': tuigreet's box and systemd's status glyphs need the wider
coverage. Nudging is one word — `ter-u14n` (8x14) is a milder cut, `ter-u16n` (8x16) is
the old default.

**Expected at the reboot:** both phases smaller and matched in density, tuigreet still
centered full-screen, no island. Built and verified as far as a build can go; judge it at
the boot.

**Judged 2026-09-04, from the captures: not in effect.** Twenty boots in
`/var/lib/boot-console/` (2026-09-03 21:02 to 2026-09-04 01:03) and the live VT all read
`tty1: 48 128` — 8x16 cells on 1024x768, where ter-u12n would read `tty1: 64 170`.
`/etc/vconsole.conf` carries `FONT=ter-u12n` and `systemd-vconsole-setup` exits 0 (01:03:02
this boot); nvidia-drm took fb0 at 01:03:05, three seconds later, and the console it brings
up is on the kernel's built-in 8x16. The setfont lands on the simpledrm console and does not
survive the driver takeover. Open; not fixed here.
