# Qt theming for the niri session. Dolphin, Ark and Filelight are the only Qt apps on this
# machine and all three are KDE apps, so they read ~/.config/kdeglobals directly through
# KConfig. No Qt platform theme is set and none is needed: QT_QPA_PLATFORMTHEME=kde would
# pull plasma-integration and systemsettings onto a host that runs no Plasma, to supply a
# palette these apps already read from the file below.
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
      # drop the ~50 translated scheme names, add SingleClick to the [KDE] group the file
      # already has, and append the [Icons] group it has none of.
      kdeglobals = pkgs.runCommand "kdeglobals" { } ''
        {
          sed -e '/^Name\[/d' \
              -e '/^\[KDE\]$/a SingleClick=false' \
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
}
