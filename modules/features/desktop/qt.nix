# Qt theming for the niri session. Dolphin, Ark and Filelight are the only Qt apps on this
# machine and all three are KDE apps, so they read ~/.config/kdeglobals directly through
# KConfig.
#
# A platform theme *is* needed, which this file used to deny. Measured 2026-08-16 by capturing
# one folder in Dolphin under each variant: with no platform theme the apps pick up most of
# kdeglobals but nothing ever fills QPalette::AlternateBase, so KColorScheme falls back to its
# compiled-in Breeze *Light* default of 247,247,247. Dolphin's details view then striped every
# other row near-white and drew the near-white [Colors:View] ForegroundNormal on top of it, so
# half the filenames were white on white. Writing BackgroundAlternate into [Colors:View] does
# not help; the key is read for BackgroundNormal and ignored for the alternate. Dropping
# BreezeDark.colors into ~/.local/share/color-schemes does not help either. Setting only
# QT_QPA_PLATFORMTHEME=kde does not help: the palette is assembled solely once
# plasma-integration's KDEPlasmaPlatformTheme6.so is loadable, and Nix does not put a
# profile-installed Qt plugin on any app's plugin path by itself.
#
# So the NixOS module below is nixpkgs' own `qt.platformTheme = "kde"` minus its systemsettings
# dependency, which is the part worth avoiding on a host that runs no Plasma. plasma-integration
# itself is +2 store paths on top of what Dolphin already pulls (itself and kstatusnotifieritem),
# and pulls no plasma-workspace and no systemsettings.
#
# Nix owns kdeglobals because the copy on disk was left behind by the June Plasma try-out and
# outlived it. It carried a full *light* Breeze palette and no [Icons] group at all, which is
# what the Thunar -> Dolphin swap walked into:
#
#   no [Icons] Theme   KDE never reaches the breeze-dark set that is already installed, so
#                      every file falls back to a generic icon instead of one per type
#   light palette      Dolphin renders light chrome while dolphinrc asks for BreezeDark and
#                      every other app on the session is dark
#
# SingleClick is pinned off for a third reason the swap introduced: KDE opens files on a
# single click and Thunar did not, so the file manager silently changed behaviour under
# Mod+E without that being anyone's decision. Pin it rather than inherit the KDE default.
#
# The palette is the packaged BreezeDark.colors verbatim, minus its translated Name[] lines,
# so it tracks the breeze package instead of being a copied colour table that rots. Breeze
# rather than a Catppuccin port to match gtk.nix exactly, because nothing packages Catppuccin
# for Qt6; a neutral dark reads fine beside the Mocha GTK base. The widget *style* is left
# alone deliberately: Qt6 resolves style plugins from the wrapped app's own QT_PLUGIN_PATH,
# so a breeze6.so sitting in the user profile would never be loaded and setting widgetStyle
# would be a line that silently does nothing.
#
# The font size lives here rather than in dolphinrc because Dolphin 26.04 no longer honours a
# per-view font: [DetailsMode] ViewFont is still read for family migration but its point size
# does nothing (measured -- 11pt, 13pt and 16pt render pixel-identical), and the [DetailsMode]
# group does not cascade in from XDG_CONFIG_DIRS at all. kdeglobals is the only lever that
# moves the list text, so the setting reaches Ark and Filelight too. JetBrainsMono Nerd Font at
# 11pt to match the terminal (dev/shell/ghostty.nix), rather than the Inter 12pt this used to
# carry. Write the family exactly as spelled: "JetBrains Mono" is not installed -- fonts.nix
# ships only the Nerd Fonts build, whose family is the unspaced "JetBrainsMono Nerd Font", and
# the spaced name silently falls through fontconfig to DejaVu Sans Mono.
#
# Read-only, the same trade baloofilerc makes in dolphin.nix: Dolphin's Settings > Colors and
# Settings > Icons pages cannot save. Reproducible beats adjustable for a file that has now
# gone stale once already.
#
# Gated to niri, like gtk.nix: GNOME themes its own apps and Plasma owns kdeglobals outright,
# so applying this everywhere would fight them. The osConfig read uses an `or` default for
# the standalone Home Manager path (README.md §5.4), same as the other session-gated modules.
{
  flake.modules.homeManager.qt =
    {
      osConfig,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      # BreezeDark.colors is already in kdeglobals format, so this is a filter, not a rewrite:
      # drop the ~50 translated scheme names, add SingleClick to the [KDE] group and font to
      # the [General] group the file already has, and append the [Icons] group it has none of.
      kdeglobals = pkgs.runCommand "kdeglobals" { } ''
        {
          sed -e '/^Name\[/d' \
              -e '/^\[KDE\]$/a SingleClick=false' \
              -e '/^\[General\]$/a font=JetBrainsMono Nerd Font,11,-1,5,50,0,0,0,0,0' \
              ${pkgs.kdePackages.breeze}/share/color-schemes/BreezeDark.colors
          printf '\n[Icons]\nTheme=breeze-dark\n'
        } > $out
      '';
    in
    {
      config = lib.mkIf onNiri {
        # Named explicitly because kdeglobals now points at breeze-dark by name; leaving it
        # to arrive transitively through Dolphin would make the icon theme a build accident.
        home.packages = [ pkgs.kdePackages.breeze-icons ];

        xdg.configFile."kdeglobals".source = kdeglobals;
      };
    };

  # The platform theme has to be a session variable rather than a Home Manager wrapper around
  # Dolphin: Dolphin is KDBusService::Unique and is also D-Bus activated from its .service file,
  # which names the unwrapped binary, so a wrapper would be skipped on exactly the launches that
  # come from other apps. PAM sets these at login, so they reach niri and everything it spawns.
  flake.modules.nixos.qt =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        environment.systemPackages = [ pkgs.kdePackages.plasma-integration ];
        environment.sessionVariables.QT_QPA_PLATFORMTHEME = "kde";
        # Installing the plugin is not enough to make it findable. Nix wraps every Qt app with
        # its own QT_PLUGIN_PATH and the default search path never includes a profile, so the
        # theme would sit in the store unloaded. The wrappers prefix rather than replace, so an
        # inherited entry survives into the app.
        environment.profileRelativeSessionVariables.QT_PLUGIN_PATH = [ "/lib/qt-6/plugins" ];
      };
    };
}
