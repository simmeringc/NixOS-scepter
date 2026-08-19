# Bootloader baseline: systemd-boot on UEFI.
# (LUKS / TPM / lanzaboote are staged later. See backlog/2026-08-19_staged-rollout.md.)
# The record for the two settings below, and the reboot procedure that verifies them, is
# subsystems/boot/2026-08-18_boot-menu-readability.md.
{
  flake.modules.nixos.base = {
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    # The firmware hands systemd-boot a 3840x2160 text console drawn with a fixed
    # bitmap font, hundreds of characters wide and microscopic on the LG. The font
    # belongs to the firmware, so the only lever is the console mode, and UEFI only
    # fixes the first two: 0 is 80x25, 1 is 80x50, and 2 onwards is whatever the OEM
    # put there. The NixOS option takes 0, 1, 2, a SteamDeck-specific 5, and the
    # keywords, so a board-specific mode above 2 cannot be named here at all.
    #
    # "0" was the first fix and overshot: 80x25 makes the firmware drop the GOP to
    # something like 640x480, the panel scales it back up, and the result is
    # enormous soft glyphs on 25 rows. "2" should be the middle: less upscaling,
    # smaller glyphs, and more columns, which matters because a menu line reads
    # "NixOS (Generation 371 NixOS Zokor <label> (Linux 6.18.42), built on ...)" and
    # is cut at the console width. On AMI Aptio (this board is an MSI PRO B850-P
    # WIFI) mode 2 is usually 100x31, but that is an expectation, not a promise.
    #
    # Nothing here self-corrects. If the board has no mode 2, sd-boot's retry wraps
    # to mode 0 and the giant font is back; if mode 2 is another dense high-res
    # mode, the text is small again. Either way the fix is a manual edit to "1",
    # which is 80x50, always exists, and still halves mode 0's glyph height. Do not
    # use "auto": its heuristic keeps the current mode whenever the text viewport
    # covers more than a tenth of the screen, which a full-screen 4K text console
    # always does, so it is a no-op on exactly this problem.
    #
    # To survey what this firmware really offers without rebuilding, press "r" at
    # the boot menu. It cycles the supported modes live and prints "Console mode
    # changed to N". That choice is written to the LoaderConfigConsoleMode EFI
    # variable when the menu exits, and from then on it overrides this setting --
    # this line stops being the truth until "R" clears the variable again.
    boot.loader.systemd-boot.consoleMode = "2";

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
