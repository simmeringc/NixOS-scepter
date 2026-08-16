# Dynamic generation naming. Sets each generation's boot-menu label (which also becomes
# the system derivation name) to a readable identity, and records the flake's git commit
# so `nixos-rebuild list-generations` maps a generation back to a commit.
#
# Label format (order is deliberate; generations already list newest-first by number, so
# the timestamp is for readability rather than for sorting, but it is ISO anyway because
# every date this repo writes is ISO, README.md §6.2):
#
#   <YYYY-MM-DD>_<HHhMMmSSs>-<host>-<profile>-<desktop>-<release>
#   e.g. 2026-06-22_18h30m45s-nixos-workstation-gnome-26.11
#
# - Timestamp comes from the flake lastModifiedDate (the building commit's time, in UTC,
#   or now when the tree is dirty), so it is pure when committed and needs no --impure.
# - Time uses h/m/s separators, not "HH:MM:SS", because the label becomes part of the Nix
#   store path and ":" is not a legal store-path character.
# - Roles are intentionally dropped: a profile implies its roles (workstation => graphical
#   + cli), so listing both is redundant.
# - The release is system.nixos.release (tracks nixpkgs, e.g. 26.11 on unstable), which is
#   distinct from system.stateVersion.
# - The label is set directly, not via system.nixos.tags, to keep this exact component
#   order; tags get sorted.
{
  flake.modules.nixos.generations =
    {
      config,
      lib,
      inputs,
      ...
    }:
    let
      ts = inputs.self.lastModifiedDate; # "YYYYMMDDHHMMSS", UTC
      part = start: builtins.substring start 2 ts;
      # YYYY-MM-DD_HHhMMmSSs
      stamp = "${builtins.substring 0 4 ts}-${part 4}-${part 6}_${part 8}h${part 10}m${part 12}s";

      # The single enabled profile, or a marker when a host runs off profile.
      profile =
        if config.my.profiles.workstation.enable then
          "workstation"
        else if config.my.profiles.server.enable then
          "server"
        else
          "noprofile";
    in
    {
      system.nixos.label = lib.concatStringsSep "-" [
        stamp
        config.networking.hostName
        profile
        config.my.desktop.environment
        config.system.nixos.release
      ];

      # Full git commit in `nixos-rebuild list-generations` (Configuration Revision).
      system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or "dirty";
    };
}
