# Bootloader baseline: systemd-boot on UEFI.
# (LUKS / TPM / lanzaboote are staged later. See README.md §7.)
{
  flake.modules.nixos.base = {
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    # The firmware hands systemd-boot a 3840x2160 text console drawn with a fixed
    # 8x16 bitmap font, roughly 480x135 characters and microscopic on the LG. The
    # font belongs to the firmware, so the only lever is the console mode, and UEFI
    # only fixes the first three: 0 is 80x25, 1 is 80x50, 2 is the firmware's first
    # non-standard mode (100x31 on most boards). Modes above 2 are board-specific
    # and the NixOS option will not accept them anyway.
    #
    # "0" was the first fix and overshot. 80x25 drops the GOP to 640x480, the panel
    # upscales that 6x, and the result is enormous, soft glyphs on 25 rows. "2" is
    # the middle: a less-upscaled mode, smaller glyphs, ~31 rows, and ~100 columns,
    # which matters because a menu line reads "NixOS (Generation 371 NixOS Zokor
    # <label> (Linux 6.18.42), built on ...)" and is truncated at the console width.
    #
    # If this board's mode 2 is another dense high-res mode, fall back to "1": 80x50
    # is guaranteed and still halves the glyph height of "0". Do not use "auto" --
    # its heuristic keeps the current mode whenever the text viewport covers more
    # than a tenth of the screen, which a full-screen 4K text console always does,
    # so it is a no-op on exactly this problem. To survey what the firmware really
    # offers, press "r" at the boot menu to cycle modes live; that choice persists
    # in the LoaderConfigConsoleMode EFI variable and overrides this setting until
    # "R" resets it.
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
