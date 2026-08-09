# Audacity: audio editor (FOSS). The standard for recording, trimming, normalizing,
# and layering sound; for game sfx work it pairs with a generator (jsfxr in a
# browser) rather than replacing one. Music composition is a different concern
# (LMMS or a tracker) and gets its own file if it ever lands here.
{
  flake.modules.homeManager.production =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf (osConfig.my.production.enable or false) {
        home.packages = [ pkgs.audacity ];
      };
    };
}
