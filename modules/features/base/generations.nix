# Dynamic generation naming. Stamp each system generation's boot-menu label with a
# readable identity (date, host, profile, roles, desktop), and record the flake's git
# commit so `nixos-rebuild list-generations` maps a generation back to a commit.
#
# The date is mm-dd-yy taken from the flake's lastModifiedDate (the building commit's
# date, or the current time when the tree is dirty). It is pure when committed, so this
# needs no --impure; a dirty tree stamps "now" and therefore rebuilds each time, which is
# the expected behavior for an uncommitted build.
#
# We set system.nixos.label directly rather than system.nixos.tags, because tags are
# sorted into the label and we want this exact component order. The label charset is
# limited to [A-Za-z0-9:_.-], so every component below uses only those characters (roles
# are separate parts, not joined with a "+").
{
  flake.modules.nixos.generations =
    {
      config,
      lib,
      inputs,
      ...
    }:
    let
      ts = inputs.self.lastModifiedDate; # "YYYYMMDDHHMMSS"
      date = "${builtins.substring 4 2 ts}-${builtins.substring 6 2 ts}-${builtins.substring 2 2 ts}";

      # The single enabled profile (workstation/server), or a marker when a host runs off
      # profile by setting roles directly.
      profile =
        if config.my.profiles.workstation.enable then
          "workstation"
        else if config.my.profiles.server.enable then
          "server"
        else
          "noprofile";

      # Active roles, each its own label part.
      roles =
        lib.optional config.my.roles.graphical "graphical" ++ lib.optional config.my.roles.cli "cli";

      parts = [
        date
        config.networking.hostName
        profile
      ]
      ++ roles
      ++ [ config.my.desktop.environment ];
    in
    {
      # Boot-menu label, for example: 06-21-26-nixos-workstation-graphical-cli-gnome
      system.nixos.label = lib.concatStringsSep "-" parts;

      # Full git commit in `nixos-rebuild list-generations` (Configuration Revision).
      system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or "dirty";
    };
}
