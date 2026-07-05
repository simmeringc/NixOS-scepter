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
# only code + assets (read-only is fine). To update the plugin, bump rev and hash below
# (nix-prefetch-git --url https://github.com/noctalia-dev/noctalia-plugins).
#
# Enable + bar placement (concern 2): the plugin's ON state lives in ~/.config/noctalia/plugins.json
# and its bar widget lives in settings.json, both app-managed files Noctalia rewrites. Rather than
# leave those as a manual "enable it once in the GUI" step, we drive them from the repo the same way
# niri-nightlight.nix drives the night light (README.md §6.3): a jq MERGE into each file, run by a
# login oneshot bound to noctalia-shell. It (1) sets the plugin enabled in plugins.json and (2) pins
# the bar widget to the far LEFT, immediately before the Launcher (rocket) icon, and ensures it
# appears nowhere else. Idempotent (skips when already correct, so it never clobbers plugin colour
# tweaks made in the GUI), atomic (temp file + rename), and merge-only (every other key survives).
# The repo wins on every login; move the icon here, not in Noctalia's UI. Noctalia watches
# settings.json (watchChanges=true) so the placement applies live; the enable is read at shell
# start, so on a truly fresh machine the widget may only render after the first restart, once
# plugins.json has persisted enabled=true. The widget is a Noctalia NIconButton (Style.capsuleColor,
# capsule height, radiusL), so it matches the Launcher pill by construction, just a keyboard glyph.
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

      # Enable the plugin (plugins.json) and pin its bar widget to the far left (settings.json). Same
      # jq-merge-oneshot shape as niri-nightlight.nix: retries because Noctalia creates these files on
      # first run, idempotent so a restart does not needlessly rewrite, atomic via temp-file rename.
      placeCheatsheet = pkgs.writeShellApplication {
        name = "noctalia-place-cheatsheet";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          plugins="$HOME/.config/noctalia/plugins.json"
          settings="$HOME/.config/noctalia/settings.json"

          # 1. Enable the plugin in plugins.json. Merge-only: preserve any sourceUrl Noctalia wrote.
          for _ in $(seq 1 30); do
            if [ -f "$plugins" ]; then
              if [ "$(jq -r '.states["keybind-cheatsheet"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["keybind-cheatsheet"] = ((.states["keybind-cheatsheet"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done

          # 2. Pin the bar widget to left[0] (just before Launcher) and ensure it is nowhere else.
          #    Preserves the existing widget object (with any GUI colour tweaks) when repositioning.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def cheat: .id == "plugin:keybind-cheatsheet";
                    (.bar.widgets.left[0].id == "plugin:keybind-cheatsheet")
                    and ([.bar.widgets.center[]?, .bar.widgets.right[]?] | any(cheat) | not)
                    and ([.bar.widgets.left[]?] | map(select(cheat)) | length == 1)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def cheat: .id == "plugin:keybind-cheatsheet";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(cheat)) | .[0]) as $found
                    | ($found // {"id": "plugin:keybind-cheatsheet"}) as $w
                    | .bar.widgets.left   = ([$w] + ((.bar.widgets.left   // []) | map(select(cheat | not))))
                    | .bar.widgets.center = ((.bar.widgets.center // []) | map(select(cheat | not)))
                    | .bar.widgets.right  = ((.bar.widgets.right  // []) | map(select(cheat | not)))
                  ' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
                exit 0
              fi
              rm -f "$tmp"
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        # Drop-in: Noctalia scans ~/.config/noctalia/plugins/ and lists whatever it finds. This
        # symlinks the one plugin subdir into that dir (Noctalia keeps managing plugins.json itself).
        xdg.configFile."noctalia/plugins/keybind-cheatsheet".source =
          "${noctaliaPlugins}/keybind-cheatsheet";

        # Login oneshot bound to noctalia-shell (same shape as the wallpaper/colour/nightlight syncs
        # in niri-session.nix / niri-nightlight.nix): runs once the shell is up, re-runs on restart.
        systemd.user.services.noctalia-cheatsheet = {
          Unit = {
            Description = "Enable + place the Noctalia keybind-cheatsheet bar widget (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${placeCheatsheet}/bin/noctalia-place-cheatsheet";
          };
        };
      };
    };
}
