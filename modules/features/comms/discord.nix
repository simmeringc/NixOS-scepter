# Discord chat client (user app). Package only, DELIBERATELY UNCONFINED for now.
#
# It belongs behind the application door (security/confinement/) and the declaration
# below is written and ready; it is commented out because the boxed build does not yet
# reach a usable app. What was learned trying, 2026-08-29, so the next attempt starts
# here rather than repeating it:
#
#   - The door must launch the package's mainProgram, not bin/<attrname>. discord ships
#     bin/Discord (the wrapped, sandboxed one) beside bin/discord (the ORIGINAL, raw
#     one), so launching by attribute name ran it with no box at all while the confined
#     registry counted it as protected. Fixed in confinement.nix with lib.getExe; the
#     lesson generalises to any package whose mainProgram differs from its attribute.
#   - The box needs a PATH. Discord's own stage-modules script shells out to `ln` and
#     dies on "command not found" before drawing a window. Fixed in confinement.nix.
#   - The box needs /sys/devices/system/cpu. Chromium reads CPU topology at startup and
#     SEGFAULTS without it (status 139). Fixed in confinement.nix.
#   - REMAINING BLOCKER: with all three fixed, Discord renders but hangs on its own
#     updater screen, repeatedly reporting crashes to Sentry. Its updater wants to stage
#     modules into a writable tree; the nixpkgs package normally handles this outside a
#     sandbox. Next attempt should look at what the updater writes and whether it needs
#     a writable module directory, or whether the updater can be skipped.
#
# Obsidian went through the same door successfully, so this is a Discord-specific
# packaging interaction rather than a fault in the door.
# Unfree license, permitted globally by nixpkgs.config.allowUnfree in base/nix.nix.
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.discord =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.discord ];
      };
    };
}
