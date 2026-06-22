# Zed editor (user app), wired through programs.zed-editor so its config is declarative.
#
# mutableUserSettings stays at its default (true): Home Manager deep-merges the
# userSettings below into ~/.config/zed/settings.json at activation but leaves the file
# writable, so Zed can still persist in-app changes on top of our declared defaults.
# Set it to false for a fully locked, read-only settings.json.
#
# userSettings below were synced from the in-app GUI (~/.config/zed/settings.json) so the
# preferences are reproducible. To capture future GUI tweaks, copy the new keys from that
# file into userSettings here. The remaining sections (keymaps, extensions, extraPackages)
# stay empty scaffolds and are no-ops until filled.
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

          # Base settings, deep-merged into settings.json. Synced from the Zed GUI.
          userSettings = {
            ui_font_size = 16;
            buffer_font_size = 15;
            theme = {
              mode = "dark";
              light = "One Light";
              dark = "One Dark";
            };
            telemetry = {
              metrics = false;
              diagnostics = false;
              anthropic_retention = false;
            };
            session.trust_all_worktrees = true;
          };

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
