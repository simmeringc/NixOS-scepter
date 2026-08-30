# Discord chat client (user app), installed through the application door
# (security/confinement/): an Electron app that runs remote code and holds an account
# token. Landing it took two sessions; what each fault was, so none is re-learned:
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
#   - The "stuck on updater" reading was WRONG: the updater passed ("Host is up to
#     date"), the gateway connected, the main window was created -- and its RENDERER
#     segfaulted (exitCode 139) about a minute in, whereupon Discord reloads it forever
#     behind the splash. The splash renderer survives; only the main one dies.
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
        my.apps.discord = {
          package = pkgs.discord;
          # Its own config only. Notably NOT ~/Downloads: a file sent from the dialog is
          # granted individually by the document portal.
          homeRw = [ ".config/discord" ];
          gpu = true; # video decode
          # Not optional for Discord: its discord_utils.node segfaults without a
          # display to talk to (see header). The server it gets is the box's own.
          x11 = true;
          audio = true; # voice chat: playback and microphone share one socket
          camera = true; # video calls
          # The keyring, so the account token survives a restart.
          dbusTalk = [ "org.freedesktop.secrets" ];
          env.ELECTRON_OZONE_PLATFORM_HINT = "auto";
        };
      };
    };
}
