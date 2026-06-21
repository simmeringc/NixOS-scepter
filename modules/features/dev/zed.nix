# Zed editor (user app), wired through programs.zed-editor so its config is declarative.
#
# mutableUserSettings stays at its default (true): Home Manager deep-merges the
# userSettings below into ~/.config/zed/settings.json at activation but leaves the file
# writable, so Zed can still persist in-app changes on top of our declared defaults.
# Set it to false for a fully locked, read-only settings.json.
#
# This is the scaffold: the package is wired and each config section is ready to fill.
# Empty sections are no-ops, so the build stays identical until we add settings.
#
# Gated on the graphical role (GUI editor); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.zed =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.zed-editor = {
          enable = true;
          package = pkgs.zed-editor;

          # Base settings, deep-merged into settings.json. Examples:
          #   theme = "One Dark";
          #   vim_mode = true;
          #   buffer_font_size = 14;
          #   telemetry = { metrics = false; diagnostics = false; };
          userSettings = { };

          # Keybindings (keymap.json). Each entry is { context = "..."; bindings = { ... }; }.
          userKeymaps = [ ];

          # Editor extensions installed declaratively, e.g. [ "nix" "toml" ].
          extensions = [ ];

          # Tools placed on Zed's PATH (language servers, formatters), e.g. [ pkgs.nixd ].
          extraPackages = [ ];
        };
      };
    };
}
