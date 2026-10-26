# nh: the interactive front end to what nix.nix and generations.nix already set up.
# Answers "which generation is which, and how do I get back to one" from a terminal, which
# is where that question actually gets asked. The boot menu is the emergency path only, and
# boot.nix caps it at 10 entries precisely because it is bad at this.
#
#   nh os info      generations with dates and the labels generations.nix writes
#   nh os rollback  activate a previous one
#   nh os switch    rebuild with a live build monitor and an nvd version diff at the end
#   nh clean all    prune generations (policy note below)
#   nh search       package/option search without a browser
#
# `nh os switch` is NOT a replacement for `nixos-rebuild` in the agent workflow. nh
# activates by running the built toplevel's switch-to-configuration under sudo, while the
# NOPASSWD rule in users.nix is scoped to /run/current-system/sw/bin/nixos-rebuild, so nh
# will prompt. Do not widen that rule to cover nh: NOPASSWD on a store path is NOPASSWD on
# anything the user can build. nh is for humans, nixos-rebuild stays the agent's path.
#
# Merges into modules.nixos.base.
{
  flake.modules.nixos.base =
    { config, pkgs, ... }:
    {
      programs.nh = {
        enable = true;

        # Default flake for `nh os` (sets NH_FLAKE), so the commands need no --flake.
        flake = "${config.my.user.home}/nixos";

        # Off deliberately. `nh clean` deletes generations, which is the one thing nix.nix
        # refuses to do on a timer (see its gc comment: full rollback history stays intact,
        # pruning is a deliberate manual act). Prune by hand when it is worth it:
        #   nh clean all --keep 20 --keep-since 30d --dry   # preview, deletes nothing
        #   nh clean all --keep 20 --keep-since 30d --ask
        clean.enable = false;
      };

      # nvd on the interactive PATH. Security Manager vendors it into its own update pipeline
      # (security/security-manager/security-manager.nix) and shells.nix puts it in the devShell, but neither
      # makes it callable from a normal terminal, so it looked installed and was not.
      #   nvd diff /nix/var/nix/profiles/system-{336,337}-link
      environment.systemPackages = [ pkgs.nvd ];
    };
}
