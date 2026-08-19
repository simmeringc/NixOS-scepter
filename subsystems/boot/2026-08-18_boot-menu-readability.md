# The boot menu

**Status: mode 1 configured 2026-08-19, unverified; the 2026-08-19 morning analysis is
retracted.** The 2026-08-18 change was switched and rebooted on 2026-08-19 and the menu came
up large and blurry. A first analysis that morning concluded the board has no mode 2 and the
graphics resolution never leaves 4K; the journal of those same boots says otherwise (§5): the
kernel inherited an 800x600 framebuffer, which is mode 2's conventional geometry, so the
likeliest reading is that mode 2 took effect and its low resolution upscaled to the panel IS
the blur. The same pass surfaced a real second fault in the kernel console (§8), whose
mechanism also needed correcting. §7 is the procedure, and the `r` survey in it is the only
step that settles the mode question.

The boot menu is the emergency path. It is what you reach when the machine will not come
up any other way, and until 2026-08-17 it was unusable in exactly the situation it exists
for: 300+ entries in a native-resolution text console drawn with a fixed bitmap font.

## 1. The problem

Three constraints, and the first two pull against each other.

**The font belongs to the firmware.** systemd-boot draws the menu through the UEFI Simple
Text Output protocol, so the glyphs are the board's, not ours. There is no font setting to
change, in this repo or anywhere else. The only lever is the console *mode*, which sets
how many character cells the screen is divided into.

**The graphics resolution follows the mode.** The firmware picks a graphics mode to match the
console mode, and the panel upscales whatever it gets: at the 2026-08-19 boots the kernel
inherited an 800x600 framebuffer (§5). Fewer, larger cells therefore also mean a softer
image — readability and sharpness pull against each other inside the same lever. A
morning-of-2026-08-19 revision of this paragraph claimed the opposite from an inference the
journal contradicts; §5 carries the correction.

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

Mode 0 is 80x25. The 2026-08-17 write-up said the firmware drops the graphics resolution,
the panel scales it back up, and the glyphs come out enormous and soft. That description was
right. A 2026-08-19 revision of this paragraph called the softness "never real" and blamed
cell aspect on a fixed 4K surface instead; the journal contradicts it (§5) and that revision
is retracted. What mode 0 actually got wrong is only proportion: 25 rows show almost
nothing, and the glyphs are far larger than legibility needs.

10 entries was chosen against "there are 300+ of them" without measuring how fast they
accumulate. At this machine's rate it covers about eight hours, so the menu could not
reach yesterday's known-good system, which is the case rollback exists for.

## 4. What changed 2026-08-18

`consoleMode = "2"` and `configurationLimit = 40`, in `modules/features/base/boot.nix`.

Mode 2 is the firmware's first non-standard mode. On AMI Aptio it is conventionally
100x31, which would give smaller glyphs and 20 more columns. That is a convention, not a
fact about this board, and it is the single unverified assumption in the change.

What the reboot showed is §4b.

## 4b. What changed 2026-08-19

The reboot brought up a menu with large, soft glyphs, first read as "the board has no mode
2, so sd-boot wrapped to mode 0 and the change was a no-op". That reading is retracted. The
kernel log of that boot (§5) shows an 800x600 framebuffer at handoff, and 800x600 under the
EFI 8x19 system font is 100x31 — exactly the AMI mode-2 convention §4 was betting on. The
consistent story is that mode 2 exists and took effect, and that 100 columns at 800x600
stretched onto a 4K panel still reads as large and blurry. The menu's column count was
never actually measured, and the framebuffer geometry describes the graphics mode rather
than the text grid, so mode 2 working is not *proven* either — but no evidence supports the
wrap-to-0 story, and the 800x600 fact fits its rival exactly.

`consoleMode = "1"`, as a guess with bounded cost rather than a conclusion: 0 is known
worse (bigger cells still), 2 is the menu just rejected, and 1 is the only untested value
the enum can name. If mode 1 is missing, sd-boot fails upward — on a board with a real
mode 2 that lands back on today's menu, on one with nothing above mode 0 it lands on 0
(§6.2). One reboot bounds either outcome, and the `r` survey at that same reboot (§7) is
what actually decides, because it is the only place the mode list is visible at all.

`boot.kernelParams = [ "fbcon=font:TER16x32" ]`, for the separate fault in §8.

On the entry line: every generation is written with the same `title NixOS`, so systemd-boot
disambiguates by appending the version field, and a line comes out as:

```text
NixOS (Generation 371 NixOS Zokor 2026-08-18_07h06m21s-nixos-workstation-niri-26.11 (Linux 6.18.42), built on 2026-08-18)
```

That is 121 characters, cut at the console width rather than wrapped. At 80 columns the
timestamp survives and the kernel version does not; at 100 most of the line does. The
generation number leads the line and survives any width, and that is the field the
emergency path needs — column count is a tiebreaker in the `r` survey, not a goal to chase.

40 entries covers about a day and a quarter, and costs nothing; §5 is why.

## 5. Evidence from this machine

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
| Console font configured | none — `/etc/vconsole.conf` is `KEYMAP=us` and nothing else | the running system |

The framebuffer rows were nearly lost twice. A 2026-08-19 morning revision of this document
declared the geometry unmeasurable and reasoned from how the text looked; the lines above
had been in the journal the whole time — `loglevel=4` gates what reaches the screen, not
the journal. And journal retention on this machine is under a day, so the evidence would
have expired within hours. The excerpts are quoted verbatim in the table because nothing
else durable holds them.

Reading the geometry has a trap in each direction, and this document walked into both on
the same morning. `/sys/class/graphics/fb0` describes NVIDIA's framebuffer within seconds
of boot (`virtual_size` says 3840,2160), not the firmware's — reading it produced the
retracted "the GOP stays 4K" claim. And the visible size of the kernel text says nothing
about the framebuffer either: the tiny top-left text is the 1024x768 nvidia console island
sitting unscaled on the 4K panel (§8), which is what the fallback inference "the messages
are small, so the surface must be large" missed. The journal lines are the measurement;
everything else is a proxy for the wrong layer.

What 800x600 says about the menu: under the EFI 8x19 system font it is 100x31, the AMI
mode-2 convention. It does not prove the firmware was in mode 2 — the kernel sees the
graphics mode, not the text grid — but it is exactly what mode 2 working would look like,
and it is incompatible with a resolution that never leaves 4K.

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

1. **`"auto"` is a no-op on this problem, via its small-mode exit.** `get_auto_mode()`
   (systemd v260) keeps any mode whose resolution is at most 1920x1080 before any other
   check runs, so it blesses the 800x600 mode as-is. An earlier revision of this item said
   the keep came from the screen-to-viewport area ratio instead; that branch computes with
   a nominal 8x19 cell and on this board's numbers would actually switch — the conclusion
   held, the stated mechanism did not.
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

## 7. The procedure at the next reboot

The 2026-08-19 reboot looked at the menu and stopped without pressing `r`, which is how a
whole reboot got spent producing a wrong conclusion about mode 2. The `r` survey is the only
step that produces information, so it now runs unconditionally.

1. `sudo nixos-rebuild switch`, then check the half that needs no reboot:
   `sudo cat /boot/loader/loader.conf` shows `console-mode 1`, and
   `sudo ls /boot/loader/entries | wc -l` shows 40.
2. Reboot once, and at the menu **press `r` regardless of how it looks**. It cycles only
   the modes this firmware supports, redraws immediately, and prints `Console mode changed
   to N`. Write down every number it visits and what each looks like — that list settles
   in one pass whether mode 2 exists, whether mode 1 exists, and whether anything better
   sits above them. This is the only place the mode list is ever observable (§2), and one
   pass ends the guessing that produced §4 and §4b. Stop on the best one and boot; it
   persists in NVRAM.
3. Reconcile afterwards. If the winning number is 0, 1, or 2, set `consoleMode` to match and
   press `R` at the next natural reboot so this repo is the truth again. If it is 3 or
   higher, name it through `extraInstallCommands` (§2) — now that the number is verified,
   that is legitimate rather than a guess — and press `R` so the declarative value is what
   applies.
4. Record the full mode list in §5 whichever way it goes. It is the one fact about this
   board that no future session can rediscover without another reboot.

Verify the kernel-console half at the same reboot, against the right expectation: the tiny
top-left text does not move and does not fill the screen — it is a 1024x768 island (§8) —
it gets twice as large, wrapping near 64 columns. Judge the parameter by glyph size only.
Expecting full-screen normal-sized text and declaring the parameter failed is the
ready-made misdiagnosis here.

Iterating by rebuilding instead of by pressing `r` is what turns this into repeated
restarts. That is the only way it gets expensive.

## 8. The other fault: the kernel console

Everything above is about the menu, which the firmware draws. The moment an entry is
selected the firmware is out of the picture and Linux draws the console itself, and that is
a separate fault with a separate fix — it was reported together with the menu problem on
2026-08-19 as if it were one broken screen.

Two kernel consoles appear in sequence, and both geometries are measured (§5). simpledrm
inherits the 800x600 EFI framebuffer and draws 100x37 cells with the kernel's built-in 8x16
font, upscaled to fill the panel — large and legible, gone in about seven seconds. Then
nvidia-drm takes fb0 and the console becomes 128x48: a 1024x768 region drawn 1:1 in a
corner of the 4K panel. 1024x768 is exactly DP-1's `video=`-forced mode (those parameters
belong to the power and display modules, not here), but how nvidia picks the console size
across heads is not pinned down — the same journal shows it rejecting DP-2's forced
3456x2234 (`User-defined mode not supported`), so "the smallest forced mode" is not the
mechanism. The geometry is measured; the pick logic is not. That island is
the "tiny text in the top-left". The font never changed; the surface under it did, and
`loglevel=4` letting only a dozen lines through is why the island is mostly empty.

`boot.kernelParams = [ "fbcon=font:TER16x32" ]`. `CONFIG_FONT_TER16x32=y` is already compiled
into this kernel (§5), so the parameter needs no font package, no initrd copy, and no
`systemd-vconsole-setup` — and with no `FONT=` in vconsole.conf, vconsole-setup leaves the
console font alone, so nothing later resets it. It applies from the first line fbcon draws,
initrd included. Expected result: 50x18 during the simpledrm phase and a 64x24 island after
nvidia binds — glyphs twice the size in both phases, still in the corner in the second.

The parameter only earns its keep because these framebuffers are small. Left alone, the
kernel picks its default console font by framebuffer size and would choose TER16x32 by
itself on anything roughly 2560 px wide or more (verified in the v6.12 font tables; the
running 6.18 is assumed to match). The observed 8x16 at takeover is itself one more piece
of evidence that the handoff framebuffer was small. If the `video=` parameters ever change,
this behavior moves with them.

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
