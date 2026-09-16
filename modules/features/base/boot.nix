# Bootloader baseline: systemd-boot on UEFI.
# (Root LUKS2, TPM2 unlock and lanzaboote all landed with the 2026-09-03 reinstall:
# hardware/nixos-scepter.nix, boot/tpm2-unlock.nix, boot/secure-boot.nix; record at
# subsystems/security/boot/2026-09-04_secure-boot-chain.md.)
# The record for the two settings below, and the reboot procedure that verifies them, is
# subsystems/typography/2026-08-18_boot-menu-readability.md.
{
  flake.modules.nixos.base =
    { pkgs, ... }:
    {
      boot.loader.systemd-boot.enable = true;
      boot.loader.efi.canTouchEfiVariables = true;

      # What the console mode does here was measured at the 2026-08-19 boots (journal,
      # both boots after the mode-2 switch): the kernel took over an 800x600 EFI
      # framebuffer -- "Console: switching to colour frame buffer device 100x37" at
      # simpledrm bind; 100 cols x 8 = 800 wide, and 37 rows is 600/16 floored, the
      # standard mode in that box. So the firmware DOES drop
      # the graphics resolution to match the mode and the panel upscales the result,
      # which is exactly the large soft menu observed. 800x600 under the EFI 8x19 system
      # font is 100x31, the conventional AMI mode 2, so the likeliest reading is that
      # mode 2 exists and took effect; an earlier revision of this comment claimed the
      # opposite ("no mode 2, wrapped to mode 0, GOP stays 4K") from a wrong inference
      # and is retracted. The record with the journal excerpts is
      # subsystems/typography/2026-08-18_boot-menu-readability.md.
      #
      # UEFI fixes only modes 0 (80x25) and 1 (80x50, optional); 2 onward is OEM. The
      # NixOS option is an enum (0/1/2/5/auto/max/keep), but a higher mode verified at
      # the menu is still reachable: extraInstallCommands runs after the builder writes
      # loader.conf and nothing rewrites it later, so a sed there sticks.
      #
      # "1" is a guess with bounded cost, not a conclusion: 0 is known worse (bigger
      # cells still), 2 is the menu just rejected, and 1 is the only untested value the
      # enum can name. If mode 1 is missing, sd-boot fails upward -- console_set_mode()
      # retries with next_mode(+1), wrapping to mode 0 only past the top -- so it lands
      # on a real mode 2 (today's menu) or, with nothing above mode 0, on 0.
      # "auto" would be a no-op: get_auto_mode() keeps any mode at or under 1920x1080,
      # so it blesses the 800x600 mode as-is. "max" picks the densest mode, the
      # microscopic end of this axis.
      #
      # The real decision procedure is pressing "r" at the boot menu: it cycles the
      # modes this firmware actually has, prints each number, and persists the choice in
      # the LoaderConfigConsoleMode EFI variable when the menu exits -- from then on
      # that variable overrides this line until "R" clears it. Iterate with "r", never
      # by rebuilding.
      #
      # Mode 1 is live and the framebuffer it hands over is BIGGER than mode 2's, not
      # smaller: the 2026-08-23 capture (/var/lib/boot-console) shows simpledrm taking
      # over at 160x64, i.e. 1280x1024 at 8x16, where mode 2 gave 100x37 at 800x600.
      boot.loader.systemd-boot.consoleMode = "1";

      # The kernel console is the other half of the same legibility problem, and it
      # lives where the video= parameters live (niri-desktops.nix): the parking force
      # pins the console grid to a 1024x768 minimum, so the primary output boots at
      # that same mode and the panel upscales it full-screen. No fbcon=font parameter
      # here: every boot framebuffer is small (1280x1024 from the firmware, then
      # 1024x768 under nvidia-drm), and at those sizes a LARGER font on an upscaled
      # console is what makes boot text enormous (that was fbcon=font:TER16x32, now
      # deleted). Record and measurements:
      # subsystems/typography/2026-08-18_boot-menu-readability.md.
      #
      # The font is the only size dial left, because the resolution cannot rise. The
      # grid is the per-axis minimum over the lit heads, the smallest is the sinkless
      # parking connector, and nvidia-drm refuses every mode absent from a sink's EDID
      # (verified 2026-08-20, network/sunshine.nix), so DP-1 offers nothing above
      # 1024x768 and the floor is hardware.
      #
      # The kernel's default 8x16 left both boot phases readable but oversized once the
      # panel scales them: 160x64 cells through simpledrm, then a chunkier 128x48 under
      # nvidia-drm, so the text visibly GREW at the handoff into tuigreet. Terminus 6x12
      # takes those to 213x85 and 170x64 -- the tuigreet phase lands on the density the
      # simpledrm phase already had, which is the size that read as acceptable. Nudge
      # this one step at a time: ter-u14n (8x14) is a milder cut, ter-u16n (8x16) is the
      # old default. earlySetup puts setfont in the initrd so the scrolling text is
      # covered too, not just tuigreet; the 'u' variants carry the box-drawing glyphs
      # tuigreet and systemd's status lines draw with.
      console.packages = [ pkgs.terminus_font ];
      console.font = "ter-u12n";
      console.earlySetup = true;

      # There is deliberately no `quiet` here (removed 2026-08-28). It never governed the
      # scrolling boot text people reach for it to stop: the EFI stub was the only thing
      # it touched on this machine. The stub parses exactly one verbosity option and that
      # was it -- efi-stub-helper.c matches nokaslr, quiet, noinitrd, nosoftreserve,
      # novamap and efi=, and never reads loglevel=, so the loglevel=4 that
      # boot.consoleLogLevel already emits does nothing before ExitBootServices. The stub
      # threshold starts at LOGLEVEL_NOTICE (printk.c) and warnings are level 4, so
      # without `quiet` they print; `quiet` dropped the threshold to
      # CONSOLE_LOGLEVEL_QUIET, also 4 here, and the stub returned early on anything at
      # or above it. Kernel console verbosity was never in play either way -- loglevel=4
      # lands console_loglevel on 4 with or without it.
      #
      # So dropping it puts one firmware warning back on the screen: this boot is
      # marginally NOISIER than it was, which was accepted knowingly. What returns was
      # read off the screen and never captured -- stub output goes to the UEFI console and
      # reaches no log -- so the exact line is an INFERENCE, not an observation: the
      # message reported matches "EFI stub: WARNING: Unable to unprotect memory range
      # [...]", the firmware refusing the DXE SetMemorySpaceAttributes call the stub makes
      # to strip RO/XP off the decompressed kernel, and a boot that SUCCEEDED rules out the
      # two sibling warnings, which return their failure instead of swallowing it. Cosmetic
      # by construction -- that branch of efi_adjust_memory_range_protection breaks out of
      # its loop and still returns EFI_SUCCESS (x86-stub.c), so nothing about the boot
      # changes. If the line that actually appears is anything else, capture it: this
      # paragraph is the only claim in this file resting on memory of a screen.
      #
      # The sibling branch does NOT swallow its failure, and that hazard is independent of
      # `quiet`: if this firmware ever ships EFI_MEMORY_ATTRIBUTE_PROTOCOL and fails the
      # same way, the status propagates and the stub aborts with "Failed to decompress
      # kernel". Keep a known-good generation reachable across a BIOS flash.
      #
      # systemd.show_status=1 is now REDUNDANT, and is kept anyway. systemd(1):
      # show_status "Defaults to enabled, unless quiet is passed as kernel command line
      # option, in which case it defaults to error" -- with `quiet` gone, enabled is
      # already the default. It stays explicit so that re-adding `quiet` for the stub
      # warning cannot silently take the per-unit status lines with it. Those lines (229
      # of them at the 2026-08-28 boot) are precisely the boot legibility the console font
      # above exists to serve; anyone who wants them gone wants this param set to 0, not
      # `quiet` back.
      boot.kernelParams = [
        "systemd.show_status=1"
      ];

      # Every system generation is a menu entry, and there are 371 of them. 10 was too
      # few: this machine rebuilds ~30 times a day, so ten entries covered about eight
      # hours, not the "yesterday still booted" case the menu exists for. 40 covers
      # roughly a day and costs nothing, because entries share kernel and initrd by
      # store path -- all 40 newest generations point at one 6.18.42 pair, 41 MiB of a
      # 1022 MiB ESP with 981 MiB free. The ESP only grows by another ~41 MiB per
      # kernel bump that stays inside the window. Everything older stays in
      # /nix/var/nix/profiles and in git (nothing prunes them, base/nix.nix), which is
      # where rollback actually lives. Raising this re-adds entries on the next rebuild.
      boot.loader.systemd-boot.configurationLimit = 40;
    };
}
