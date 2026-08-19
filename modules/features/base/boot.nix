# Bootloader baseline: systemd-boot on UEFI.
# (LUKS / TPM / lanzaboote are staged later. See backlog/2026-08-19_staged-rollout.md.)
# The record for the two settings below, and the reboot procedure that verifies them, is
# subsystems/boot/2026-08-18_boot-menu-readability.md.
{
  flake.modules.nixos.base = {
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    # The GOP stays 3840x2160 from POST to kernel handoff -- measured, not assumed:
    # the kernel's framebuffer comes up 3840x2160 (fb0/virtual_size), so the firmware
    # never drops resolution and the panel never upscales. The console mode therefore
    # only decides how many character cells that fixed 4K surface is cut into, and the
    # firmware stretches its own bitmap font to fill a cell. Fewer columns means wider
    # glyphs, not a lower resolution.
    #
    # That kills the earlier reading of this setting. "0" (80x25) was called "enormous
    # soft glyphs from a 640x480 GOP the panel scales back up"; it is really a 48x86
    # pixel cell on the native 4K surface, so the glyphs are three times taller than
    # wide. Nothing is soft and nothing is upscaled -- the aspect is just wrong.
    #
    # "2" was then set on the expectation that AMI Aptio's first OEM mode is 100x31.
    # This board (MSI PRO B850-P WIFI) has no mode 2: the menu still renders at 80
    # columns, which is sd-boot's failure path -- console_set_mode() retries with
    # next_mode(+1) and next_mode() wraps to CONSOLE_MODE_RANGE_MIN, so a missing mode
    # 2 lands back on mode 0 rather than stepping down to 1. The 2026-08-18 change was
    # a no-op.
    #
    # "1" is 80x50: the same 80 columns, half the glyph height (48x43), twice the rows.
    # UEFI lists it as optional, so it may not exist either -- but the wrap makes that
    # free, because 1 -> 2 -> 0 ends on the mode we already have. There is no downside
    # case. Do not use "auto": get_auto_mode() keeps the current mode whenever screen
    # area over text-viewport area is under 10, which a full-screen 4K text console
    # always is, so it is a no-op on exactly this problem. Do not use "max" either: it
    # picks the densest mode, which is the microscopic end of this same axis.
    #
    # 80 columns cuts the entry line, which reads "NixOS (Generation 371 NixOS Zokor
    # <label> (Linux 6.18.42), built on ...)". The generation number sits at the front
    # and survives any width, and that is the field the emergency path actually needs,
    # so legibility wins over the tail of the line.
    #
    # To survey what this firmware really offers without rebuilding, press "r" at
    # the boot menu. It cycles the supported modes live and prints "Console mode
    # changed to N". That choice is written to the LoaderConfigConsoleMode EFI
    # variable when the menu exits, and from then on it overrides this setting --
    # this line stops being the truth until "R" clears the variable again. A mode
    # above 2 cannot be named in the NixOS enum, but extraInstallCommands can sed
    # loader.conf after the builder writes it, so a verified high mode is reachable.
    boot.loader.systemd-boot.consoleMode = "1";

    # The kernel console is a separate fault on the same 4K surface, and it is the
    # other half of what looks like one broken boot screen. fbcon defaults to the
    # built-in 8x16 font, which on 3840x2160 is a 480x135 grid with glyphs about
    # 1.5mm tall; loglevel=4 prints roughly a dozen lines, so they sit unreadable in
    # the top-left corner. Nothing else in this config sets a console font.
    #
    # TER16x32 is compiled into this kernel (CONFIG_FONT_TER16x32=y), so naming it on
    # the command line needs no font package, no initrd copy, and no vconsole-setup:
    # it applies to the first line fbcon draws. The result is a 240x67 grid, which is
    # the apparent glyph size an 8x16 console has on a 1080p screen -- normal, not
    # magnified. console.font plus console.earlySetup would also work, but only from
    # the initrd onward, and it would pull in a font package to say the same thing.
    boot.kernelParams = [ "fbcon=font:TER16x32" ];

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
