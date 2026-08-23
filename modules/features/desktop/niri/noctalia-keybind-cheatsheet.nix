# Keybind cheatsheet: a sectioned, searchable "how do I drive this system" popup for the niri
# session, shipped as a Noctalia plugin (keybind-cheatsheet by blacku, from the noctalia-dev/
# noctalia-plugins repo). It auto-detects niri, parses THIS repo's config.kdl (following include
# directives), and renders the binds grouped into sections, themed with the active color scheme.
#
# It parses a SECOND file, and that file exists only because of how the sheet is built. Sections
# come from binds{} blocks, so a key that is not a niri bind cannot appear at all: Right Ctrl and
# middle-mouse dictation (below the compositor), the whole xremap mac layer (rewritten before niri
# sees it) and the fullscreen-only exits (in a config swapped in at runtime) were all missing.
# keybinds-below-niri.kdl documents them as ordinary binds that niri never reads, deployed below
# under keybindings.common.kdl because the plugin looks for that name beside config.kdl of its own
# accord. Its header holds the reasoning and the rule for keeping it honest; the alternative,
# no-op binds in config.kdl, would have changed real behavior to win a listing.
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
# Enable + bar presence (concern 2): the plugin's ON state lives in ~/.config/noctalia/plugins.json
# and its bar widget lives in settings.json, both app-managed files Noctalia rewrites. Rather than
# leave those as a manual "enable it once in the GUI" step, we drive them from the repo the same way
# noctalia-nightlight.nix drives the night light: a jq MERGE into each file, run by a
# login oneshot bound to noctalia-shell. It (1) sets the plugin enabled in plugins.json and (2)
# ensures the bar widget exists in the right cluster exactly once and appears nowhere else.
# Idempotent (skips when already correct, so it never clobbers plugin color tweaks made in the GUI),
# atomic (temp file + rename), and merge-only (every other key survives).
#
# No position pin of its own: the cheatsheet is the second of the five in
# noctalia-bar-order.nix's applications
# group (security-manager, this, launcher, Workspace Layout, NixOS Manager), so the ORDER is declared once
# there and none of the five asserts a position of its own. The neighbour on the bar is the same one
# it always had; what changed is that a single file now decides it.
#
# The repo wins on every login; move the icon in noctalia-bar-order.nix, not in Noctalia's UI.
# Noctalia watches settings.json (watchChanges=true) so the placement applies live; the enable is read at shell
# start, so on a truly fresh machine the widget may only render after the first restart, once
# plugins.json has persisted enabled=true. The widget is a Noctalia NIconButton (Style.capsuleColor,
# capsule height, radiusL), so it matches the Launcher pill by construction, just a keyboard glyph.
#
# Gated to niri like the other Noctalia pieces; merges into flake.modules.homeManager.niri. The
# osConfig read uses an `or` default for the standalone Home Manager path.
{
  flake.modules.homeManager.niri =
    {
      config,
      osConfig,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # Pinned plugin source. Requires Noctalia >= 3.6.0 (this host runs 4.7.7). rev is the
      # noctalia-plugins repo commit; hash covers the whole repo, we use only keybind-cheatsheet/.
      #
      # After a rev bump, OPEN THE PANEL AND LOOK. Two things this repo depends on are the
      # plugin's behavior rather than its contract, and both fail silently: the contrast
      # patch below stops applying loudly (a failed build), but the auto-discovery of
      # keybindings.common.kdl beside config.kdl just takes the Dictation, Mac Keys and
      # Fullscreen sections out of the sheet with no error at all.
      pluginsSrc = pkgs.fetchFromGitHub {
        owner = "noctalia-dev";
        repo = "noctalia-plugins";
        rev = "3ec1f1b5c65815bd675cd8ddf088a81bda9d55d8";
        hash = "sha256-Qy9p4HT0ZOcVyhKMzBgNCr51YMhpVM3ml+Uj/ogB4lA=";
      };

      # Ctrl rendered as an EMPTY WHITE BOX, which is what this patch fixes. The plugin
      # paints the Ctrl pill with Color.mSecondary and its label with keyLabelColor
      # (#FFFFFF), and never checks the two against each other. noctalia-colorschemes.nix
      # sets Gunmetal's mSecondary to pure white deliberately, because that is what makes
      # the lane pills read right, so white pill met white label and every Hyper chord
      # in the sheet showed a blank gap where Ctrl belongs.
      #
      # The patch computes the fallback from luminance rather than pinning a color, and
      # the patch header records why: the per-key setting (keyTextCtrl) would fix whichever
      # scheme it was tuned against and be a guess for the other one this repo ships. It
      # only overrides labels that are genuinely invisible, so Super-on-goldenrod and
      # Shift-on-steel keep the colors the theme gave them.
      #
      # A SETTINGS-FILE FIX WAS NOT AVAILABLE, which is worth knowing before reaching for
      # one. Noctalia stores per-plugin settings at <pluginDir>/settings.json, INSIDE the
      # plugin directory, and the drop-in below symlinks that directory out of the Nix
      # store. It is read-only, so the plugin's own writes fail silently and no color set
      # in Noctalia's GUI can ever persist for this plugin. Patching the source is the only
      # lever that actually holds.
      #
      # Patched with applyPatches rather than an overlay, unlike the noctalia-shell patches:
      # this is a fetched source consumed directly, not a nixpkgs package to override. A rev
      # bump that moves the hunks fails the build loudly. Gated behind an option and flipped
      # by the host, the convention for every patch in this repo.
      #
      # Both patches edit Panel.qml, and the order below is the order they apply. It does
      # not matter which comes first: patch(1) locates a hunk by its context rather than by
      # line number, and neither patch touches the other's context, so the second one lands
      # with an offset and no fuzz. Verified in both orders.
      cheatsheetPatches =
        lib.optional (
          osConfig.my.desktop.niri.cheatsheetContrast.enable or false
        ) ./keybind-cheatsheet-key-contrast.patch
        ++ lib.optional (
          osConfig.my.desktop.niri.cheatsheetKeyProbe.enable or false
        ) ./keybind-cheatsheet-key-probe.patch;

      noctaliaPlugins =
        if cheatsheetPatches == [ ] then
          pluginsSrc
        else
          pkgs.applyPatches {
            name = "noctalia-plugins-cheatsheet";
            src = pluginsSrc;
            patches = cheatsheetPatches;
          };

      # Enable the plugin (plugins.json) and ensure its bar widget exists (settings.json). Same
      # jq-merge-oneshot shape as noctalia-nightlight.nix: retries because Noctalia creates these
      # files on first run, idempotent so a restart does not needlessly rewrite, atomic via
      # temp-file rename. Position is noctalia-bar-order.nix's, not this file's.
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

          # 2. Ensure the widget is in the right cluster exactly once, and nowhere else.
          #    PRESENCE only: noctalia-bar-order.nix declares where in that cluster it
          #    sits, and runs After= this unit to put it there. Appending rather than
          #    prepending keeps the two writes adjacent, so a login does not visibly
          #    shuffle the bar. The existing widget object is carried across rather than
          #    replaced, so plugin color tweaks made in the GUI survive.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def cheat: .id == "plugin:keybind-cheatsheet";
                    ([.bar.widgets.right[]?] | map(select(cheat)) | length == 1)
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(cheat) | not)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def cheat: .id == "plugin:keybind-cheatsheet";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(cheat)) | .[0]) as $found
                    | ($found // {"id": "plugin:keybind-cheatsheet"}) as $w
                    | .bar.widgets.right  = (((.bar.widgets.right  // []) | map(select(cheat | not))) + [$w])
                    | .bar.widgets.left   = ((.bar.widgets.left   // []) | map(select(cheat | not)))
                    | .bar.widgets.center = ((.bar.widgets.center // []) | map(select(cheat | not)))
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

        # The keys the sheet cannot see, as documentation-only binds (see header). The name
        # is the plugin's, not ours: it tries <config.kdl's dir>/keybindings.common.kdl after
        # config.kdl and skips it silently when absent, so this needs no include and no line
        # in config.kdl. Out-of-store like config.kdl itself, so an edit is live and shows up
        # on `noctalia-shell ipc call plugin:keybind-cheatsheet refresh`, with no rebuild.
        xdg.configFile."niri/keybindings.common.kdl".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/keybinds-below-niri.kdl";

        # Login oneshot bound to noctalia-shell (same shape as the wallpaper/color/nightlight syncs
        # in niri-session.nix / noctalia-nightlight.nix): runs once the shell is up, re-runs on restart.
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

  # The option the Home Manager side above reads. Declared here rather than in its own
  # feature directory because it toggles one behavior of this plugin and nothing else.
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      options.my.desktop.niri.cheatsheetContrast.enable =
        lib.mkEnableOption "keep every keybind-cheatsheet key label legible against its own pill, which Gunmetal's white mSecondary otherwise breaks for Ctrl (patches the cheatsheet plugin)";

      options.my.desktop.niri.cheatsheetKeyProbe.enable =
        lib.mkEnableOption "read the keybind cheatsheet by pressing a chord instead of searching for its name: niri stands down over the keyboard-shortcuts-inhibit protocol so the key is reported rather than run (patches the cheatsheet plugin)";
    };
}
