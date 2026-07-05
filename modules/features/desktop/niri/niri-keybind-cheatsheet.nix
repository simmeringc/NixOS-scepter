# Keybind cheatsheet: a sectioned, searchable "how do I drive this system" popup for the niri
# session, shipped as a Noctalia plugin (keybind-cheatsheet by blacku, from the noctalia-dev/
# noctalia-plugins repo). It auto-detects niri, parses THIS repo's config.kdl (following include
# directives), and renders the binds grouped into sections, themed with the active colour scheme.
#
# Why the plugin over niri's built-in hotkey overlay (still bound to Mod+Shift+Slash as a
# zero-dependency fallback): niri's overlay is a flat list with no real sections and only limited
# ordering control. The plugin gives true sections (via the `// #"Category"` header comments in
# config.kdl's binds{} block), multi-column layout, per-category theming, and search, which is
# what makes it usable as a living guide to the whole system. It reads the actual config, so it
# never drifts from the real binds.
#
# Packaging (mirrors noctalia-colorschemes.nix): the plugin is third-party QML we pin by commit +
# hash with fetchFromGitHub, and Home Manager symlinks the plugin's subdirectory into Noctalia's
# drop-in plugins dir. That keeps it reproducible (reproduces on every machine, survives a wipe)
# instead of the documented manual `cp -r ... ~/.config/noctalia/plugins/`. The plugin dir holds
# only code + assets (read-only is fine); the plugin's runtime settings live in Noctalia's own
# plugins.json/settings, which stay app-managed (README.md §6.3). To update the plugin, bump rev
# and hash below (nix-prefetch-git --url https://github.com/noctalia-dev/noctalia-plugins).
#
# One-time enable (app-managed GUI state, like the clipboard-history feature): open Noctalia
# Settings -> Plugins, enable "Keybind Cheatsheet", and add its widget to the bar. Then click the
# keyboard icon (or bind the plugin's IPC call) to open the cheatsheet.
#
# Gated to niri like the other Noctalia pieces; merges into flake.modules.homeManager.niri. The
# osConfig read uses an `or` default for the standalone Home Manager path (README.md §5.4, §6).
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # Pinned plugin source. Requires Noctalia >= 3.6.0 (this host runs 4.7.7). rev is the
      # noctalia-plugins repo commit; hash covers the whole repo, we use only keybind-cheatsheet/.
      noctaliaPlugins = pkgs.fetchFromGitHub {
        owner = "noctalia-dev";
        repo = "noctalia-plugins";
        rev = "3ec1f1b5c65815bd675cd8ddf088a81bda9d55d8";
        hash = "sha256-Qy9p4HT0ZOcVyhKMzBgNCr51YMhpVM3ml+Uj/ogB4lA=";
      };
    in
    {
      config = lib.mkIf onNiri {
        # Drop-in: Noctalia scans ~/.config/noctalia/plugins/ and lists whatever it finds. This
        # symlinks the one plugin subdir into that dir (Noctalia keeps managing plugins.json itself).
        xdg.configFile."noctalia/plugins/keybind-cheatsheet".source =
          "${noctaliaPlugins}/keybind-cheatsheet";
      };
    };
}
