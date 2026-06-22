# GNOME desktop background (dconf). Points the session wallpaper at my.desktop.wallpaper
# (declared desktop-neutrally in desktop/wallpaper/wallpaper.nix), which resolves to a store
# path bundled in the repo. Setting it here, rather than via GNOME's GUI (which copies the
# file to ~/.config/background as mutable runtime state), is what makes the wallpaper
# declarative and reproducible.
#
# Gated on the GNOME desktop, like the rest of the GNOME dconf. Theme and idle live in
# gnome-dconf.nix; the background is a separate concern, hence a separate file.
#
# osConfig.my.desktop.wallpaper uses an `or null` fallback: the standalone Home Manager path
# (README.md §5.4) injects an osConfig stub carrying only my.roles, so a bare read would throw
# "attribute missing". null there means "set no wallpaper" (standalone targets a non-NixOS,
# non-GNOME host), and the mkIf drops the block entirely. See the convention in README.md §6.
{
  flake.modules.homeManager.gnome-background =
    { osConfig, lib, ... }:
    let
      onGnome = (osConfig.my.desktop.environment or "gnome") == "gnome";
      wallpaper = osConfig.my.desktop.wallpaper or null;
    in
    {
      config = lib.mkIf (onGnome && wallpaper != null) {
        dconf.settings."org/gnome/desktop/background" = {
          # Same image for the light and dark variants. "zoom" fills the screen preserving
          # aspect ratio (this matches what the GUI had set).
          picture-uri = "file://${wallpaper}";
          picture-uri-dark = "file://${wallpaper}";
          picture-options = "zoom";
        };
      };
    };
}
