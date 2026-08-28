# Custom sections in Dolphin's Places sidebar: the built-in local-folder section is called
# System, and a bookmark can open its own section below it (patches kdePackages.kio).
#
# Sections are not a setting anywhere in KDE. KFilePlacesItem derives the section from the
# URL scheme - every local file:// folder lands in one group - and hardcodes that group's
# label, so no edit to user-places.xbel can rename a section or add one. The patch beside
# this file makes the label overridable from a GroupName metadata item on the bookmark and
# renames the built-in one to System; the seed in user-places.xbel then carries
# GroupName=Places on the inbox entry, so the name KDE gave the built-in section ends up on
# the custom one. The patch header has the mechanism and the one behaviour it does not cover
# (Hide Section still acts on the whole group).
#
# THE COST IS A FULL KDE REBUILD. kio sits under every KDE package installed here, and
# overrideScope rebuilds the set against the patched copy, so dolphin, kio-extras, ark,
# baloo and the thumbnailers all come from source with no binary cache - about 110 store
# paths on this host. That is why this is its own switch: the sidebar is cosmetic and this
# is the expensive way to get it, so turning it off has to be one line.
#
# Gated behind an option and flipped by the host, the convention this repo uses for patches.
# Rollback: set it false and rebuild - kio comes back from the cache and the sidebar returns
# to a single "Places" section, with the inbox bookmark still in it (an unpatched kio just
# ignores the GroupName metadata). Both this file and the .patch must be git-added or the
# flake cannot see them.
{
  flake.modules.nixos.dolphin =
    { config, lib, ... }:
    {
      options.my.storage.dolphin.placesSections.enable =
        lib.mkEnableOption "custom sections in Dolphin's Places sidebar (patches kdePackages.kio)";

      config = lib.mkIf config.my.storage.dolphin.placesSections.enable {
        # overrideScope, not an attrset merge: dolphin and every other KDE package here was
        # built against the scope's own kio, so replacing the top-level attribute alone would
        # leave them linked to the unpatched library and change nothing.
        nixpkgs.overlays = [
          (_final: prev: {
            kdePackages = prev.kdePackages.overrideScope (
              _kfinal: kprev: {
                kio = kprev.kio.overrideAttrs (old: {
                  patches = (old.patches or [ ]) ++ [ ./kio-places-sections.patch ];
                });
              }
            );
          })
        ];
      };
    };
}
