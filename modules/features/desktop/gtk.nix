# GTK theming for the niri session. niri pulls in no desktop environment, so GTK apps (Ghostty,
# Loupe, the file dialogs, etc.) fall back to an unstyled default with the brown Tango folder
# icons. Set a Catppuccin
# Mocha GTK theme (the darkest flavour) and a dark Papirus icon set as a fixed dark base for
# GTK apps. Deliberately does NOT track my.desktop.niri.colorScheme: the host runs Gunmetal
# there today (Catppuccin-Blue before it), and repainting GTK per scheme would need a packaged
# theme per scheme; a neutral dark-on-dark pairing reads fine under any of them. Blue accent
# matches the Papirus folder icons and the selection highlight.
#
# Gated to niri: GNOME and KDE theme their own GTK apps (gnome-dconf.nix / plasma-config.nix),
# so applying this everywhere would fight them. The osConfig read uses an `or` default for the
# standalone Home Manager path, same as the other session-gated modules.
{
  flake.modules.homeManager.gtk =
    {
      config,
      osConfig,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "niri") == "niri";
      # Catppuccin Mocha, blue accent, standard size. The override fixes the flavour/accent so
      # the build only ships the one variant we use; the resulting theme dir is named below.
      catppuccinGtk = pkgs.catppuccin-gtk.override {
        accents = [ "blue" ];
        variant = "mocha";
        size = "standard";
      };
    in
    {
      config = lib.mkIf onNiri {
        gtk = {
          enable = true;
          theme = {
            name = "catppuccin-mocha-blue-standard";
            package = catppuccinGtk;
          };
          iconTheme = {
            name = "Papirus-Dark";
            package = pkgs.papirus-icon-theme;
          };
          # Names the face GTK was already landing on, rather than changing it. Unset, GTK
          # falls back to "Sans 10", and desktop/fonts.nix points the sans-serif default at
          # Inter, so the result was right by accident. This makes it a declaration.
          #
          # The GTK surface here is small and worth knowing before anyone retunes this: the
          # Ghostty tab bar and titlebar, the blueman tray menus, the polkit password dialog
          # and the voxtype OSD. Dolphin is Qt Widgets and all five shell apps are Qt Quick,
          # so none of them read this.
          font = {
            name = "Inter";
            size = 10;
          };

          # Nudge apps that read the hint to their dark variant (GTK3 apps generally).
          gtk3.extraConfig.gtk-application-prefer-dark-theme = true;
          gtk4.extraConfig.gtk-application-prefer-dark-theme = true;

          # GTK4 CSS. Setting this at all is the point as much as the rules are: nothing
          # was writing ~/.config/gtk-4.0/gtk.css, so GTK4 apps ran on stock libadwaita
          # plus a colors.css a Plasma login left behind in June (its variables are all
          # named *_breeze). Declaring extraCss makes Home Manager own the file and the
          # KDE leftovers stop being read. The Catppuccin theme above is GTK3-shaped and
          # is deliberately NOT imported here; GTK4 keeps libadwaita's own dark styling.
          #
          # Ghostty is the only GTK4 app whose frame is visible against a translucent
          # background (dev/shell/ghostty.nix runs it at background-opacity 0.8), which is
          # what makes both rules below worth having.
          gtk4.extraCss = ''
            /* libadwaita's stock accent is blue and reaches ghostty's headerbar and tab
               bar. Point it at the niri focus ring color (desktop/niri/config.kdl) so the
               window has one accent rather than two. */
            @define-color accent_color #468C8F;
            @define-color accent_bg_color #468C8F;

            /* libadwaita draws a hairline just inside the window edge: measured as two
               pixels of white at 7.5% and 15% alpha, dimming to 5.6% and 11.6% when
               unfocused. Invisible on an opaque window, but it lands ON TOP of niri's
               focus ring - niri excludes the CSD margin from window geometry, so the ring
               runs underneath - and the pair reads as a gradient stepping into a
               translucent ghostty. Recoloring the ring cannot fix it: the hairline is
               additive white, so it lifts whatever sits beneath.

               Both sources, read out of libadwaita 1.9.2's own stylesheet:

                 window.csd        outline: 1px solid RGB(255 255 255/7%)
                 window.csd.tiled  box-shadow: 0 0 0 1px currentColor @ --border-opacity

               niri tiles, so the .tiled rule is the one usually in force, but a floating
               window takes the first - hence both. The selector is the window node
               itself; `> decoration` is a GTK3 shape and matches nothing here. Drop
               shadows go with the box-shadow, which costs nothing in a tiling session. */
            window.csd,
            window.csd:backdrop,
            window.csd.tiled,
            window.csd.tiled:backdrop,
            window.csd.tiled-top,
            window.csd.tiled-left,
            window.csd.tiled-right,
            window.csd.tiled-bottom {
              outline: none;
              box-shadow: none;
            }
          '';
        };

        # The pointer cursor, declared rather than inherited.
        #
        # This was never set, and the system default is whatever the installed packages make
        # it. Adding a Plasma session silently repointed /share/icons/default at
        # `Inherits=breeze_cursors`, so the pointer changed size across the whole desktop
        # without anything in this repo changing. Removing Plasma would have swung it back
        # just as silently, and left NO cursor theme installed at all, since Breeze was the
        # only one on the machine.
        #
        # home.pointerCursor covers every consumer at once: XCURSOR_THEME/XCURSOR_SIZE for
        # the compositor and Wayland clients, ~/.icons/default/index.theme for anything
        # resolving through XCURSOR_PATH, and the GTK cursor keys. That last part is why it
        # lives here. Deliberately NOT set in niri's config.kdl: the environment reaches
        # X11 clients through xwayland-satellite too, and config.kdl would not.
        #
        # Adwaita because it is the neutral default most of the desktop already assumes, it
        # is a few hundred kilobytes, and it depends on nothing that can be uninstalled out
        # from under it.
        home.pointerCursor = {
          # Explicit since Home Manager 26.05: relying on the block's presence to switch
          # cursor generation on is deprecated and warns on every evaluation.
          enable = true;
          name = "Adwaita";
          package = pkgs.adwaita-icon-theme;
          size = 24;
          gtk.enable = true;
          x11.enable = true;
        };

        # Overwrite ~/.gtkrc-2.0 instead of trying to preserve what was there.
        #
        # The gate above is on the CONFIGURED desktop, and my.desktop.extraSessions split that
        # from the RUNNING one: the host is configured "niri" while a Plasma session is
        # available at the greeter. Plasma rewrites this exact file to theme its own GTK apps,
        # so a KDE login leaves a file Home Manager did not write, Home Manager then tries to
        # back it up, and the activation DIES on the second occurrence because a
        # .gtkrc-2.0.backup from the previous one is already there. That is not hypothetical --
        # it failed a switch on 2026-08-27 against a backup left by a KDE session in June.
        #
        # force is right rather than a workaround: this file has no durable content. Whichever
        # desktop ran last generates it, and the declared theme here is the only version worth
        # keeping. Backing it up preserves nothing and turns a routine switch into a hard
        # failure. gtk.gtk2.configLocation is an absolute path, so the home.file key is too,
        # and mkForce is required because Home Manager's own gtk2 module pins force = false.
        home.file.${config.gtk.gtk2.configLocation}.force = lib.mkForce true;
      };
    };
}
