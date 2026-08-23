# Drag tray icons to reorder them, and keep that order in the repo.
#
# Upstream Noctalia has no tray ordering at all: with the drawer disabled (how
# noctalia-tray.nix runs it) the widget shows items in whatever order the SystemTray
# service registered them, which is application start order and therefore different on
# every login. The patch beside this file adds an explicit order, a drag to change it,
# and the reflow animation that makes the drag legible.
#
# WHERE THE ORDER LIVES, and why it is a directory symlink:
#
# `order.json` sits in this feature directory, in the repo. ~/.config/noctalia/tray is
# an out-of-store symlink to it, so dragging an icon writes straight into the working
# tree: version controlled, diffable, and transportable to another machine. Same
# convention as the workspace-layout presets and claude/skills/ ), and
# the same reason: an order you author by using it is authored config, not scratch
# state, and left in a state directory it would be backed up by nothing.
#
# The DIRECTORY is linked rather than the file. A writer that saves by writing a temp
# file and renaming it over the target replaces a file symlink with a regular file and
# silently severs the link to the repo; renaming inside a linked directory lands in the
# repo either way. The patch writes in place today, but that is the writer's choice to
# change and not something this should depend on.
#
# It only becomes transportable once committed. An uncommitted drag exists on this disk
# and nowhere else, exactly like a saved workspace layout.
#
# Unlike a layout preset, this one travels honestly: the file holds application names,
# not monitors or pixel sizes, so "Bitwarden before Syncthing" means the same thing on
# any machine.
#
# Overlay-with-patch, same shape as srgb-clamp/, noctalia-lane-rename/ and
# noctalia-tray-group/. Written against noctalia-shell 4.7.7; a nixpkgs bump that
# breaks it fails the build loudly, which is the failure mode the Security Manager pipeline
# exists to catch before a switch. Rollback: drop the host flip and rebuild. Both this
# file and the .patch must be git-added or the flake cannot see them (README.md 10).
#
# Gated behind an option and flipped by the host, the convention this repo uses for
# patches: a patch is the thing most likely to need turning off in a hurry.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.trayOrder.enable =
        lib.mkEnableOption "drag to reorder Noctalia tray icons, with the order stored in this repo (patches noctalia-shell)";

      config = lib.mkIf config.my.desktop.niri.trayOrder.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./tray-drag-reorder.patch ];
            });
          })
        ];
      };
    };

  # Home Manager side: put the repo directory where the patched widget reads and
  # writes it. Gated on niri via osConfig with an `or` default for the standalone
  # Home Manager path (the stub osConfig defines only my.roles).
  flake.modules.homeManager.niri =
    {
      osConfig,
      config,
      lib,
      ...
    }:
    lib.mkIf ((osConfig.my.desktop.environment or "gnome") == "niri") {
      xdg.configFile."noctalia/tray".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/noctalia-tray-order/state";
    };
}
