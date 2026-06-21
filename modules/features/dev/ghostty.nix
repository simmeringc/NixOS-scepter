# Ghostty terminal emulator (user app), declarative via programs.ghostty.
#
# settings is a freeform attrset written to Ghostty's config file; keybindings live
# there too (as `keybind` entries). Scaffolded empty and ready to fill; empty stays a
# near no-op until we add config.
{
  flake.modules.homeManager.ghostty =
    { pkgs, ... }:
    {
      programs.ghostty = {
        enable = true;
        package = pkgs.ghostty;

        # Ghostty config keys, for example:
        #   theme = "catppuccin-mocha";
        #   font-family = "JetBrains Mono";
        #   font-size = 12;
        #   keybind = [ "ctrl+a>c=new_tab" ];
        settings = { };
      };
    };
}
