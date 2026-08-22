# Bootloader baseline: systemd-boot on UEFI.
# (LUKS / TPM / lanzaboote are staged later. See backlog/2026-08-19_staged-rollout.md.)
# The record for the two settings below, and the reboot procedure that verifies them, is
# subsystems/boot/2026-08-18_boot-menu-readability.md.
{
  flake.modules.nixos.base = {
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
    # subsystems/boot/2026-08-18_boot-menu-readability.md.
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
    boot.loader.systemd-boot.consoleMode = "1";

    # The kernel console is the other half of the same legibility problem, and it
    # lives where the video= parameters live (niri-desktops.nix): the parking force
    # pins the console grid to a 1024x768 minimum, so the primary output boots at
    # that same mode and the panel upscales it full-screen. No fbcon=font parameter
    # here: every boot framebuffer is small (800x600 from the firmware, then
    # 1024x768 under nvidia-drm), and at those sizes the kernel's default 8x16 font
    # gives menu-density text (100x37 cells, then 128x48) once the panel scales it.
    # A larger font on an upscaled console is what makes boot text enormous.
    # Record and measurements: subsystems/boot/2026-08-18_boot-menu-readability.md.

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
