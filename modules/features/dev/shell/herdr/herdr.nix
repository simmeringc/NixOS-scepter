# herdr: a terminal multiplexer built around coding agents (user app). Panes are real
# PTYs held by a background server, so sessions outlive the terminal window and an ssh
# drop, and the sidebar reports each agent as working, blocked, done or idle.
#
# The package comes from upstream's flake input rather than an overlay. `pkgs.herdr` would
# not exist on the standalone Home Manager door (hosts/home.nix), which builds its own
# pkgs with no overlays applied; closing over `inputs` works on both doors.
#
# Gated on the cli role (a terminal tool, wanted on any interactive host); reads it via
# osConfig. See profiles/profiles.nix.
{ inputs, ... }:
let
  herdrFor = pkgs: inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # Claude Code integration hook, taken OUT OF the pinned herdr binary rather than vendored
  # into this repo. `herdr integration install claude` writes its bundled copy into
  # whatever config directory it is handed, so building it against $out keeps script and
  # package on one version: bumping the flake tag rebuilds the hook with it, and there is
  # no second copy here to go stale.
  #
  # The installer also drops a settings.json carrying the absolute path it just used. That
  # path is a store path here and the hook is registered declaratively instead
  # (ai/claude/claude-code.nix), so the file is discarded.
  claudeHookFor =
    pkgs:
    pkgs.runCommand "herdr-claude-hook" { } ''
      mkdir -p "$out"
      CLAUDE_CONFIG_DIR="$out" ${herdrFor pkgs}/bin/herdr integration install claude
      rm -f "$out/settings.json"
    '';
in
{
  flake.modules.homeManager.herdr =
    {
      osConfig,
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        home.packages = [ (herdrFor pkgs) ];

        # Session identity for Claude Code panes. The hook reports Claude's own session id
        # to the herdr socket at session start, which is the ONLY thing that lets herdr
        # bring a pane back as `claude --resume <id>` after a server restart or a reboot:
        # nothing survives a reboot as a process, so restore is a relaunch. Without it a
        # restored pane is a bare shell in the right directory.
        #
        # Silent no-op outside herdr (the script exits unless HERDR_ENV is set), and it
        # needs python3, which the cli role already carries. `herdr integration status`
        # reads the version marker from this file and nothing else, so it reports the
        # integration as current even though Nix, not herdr's installer, owns the path.
        # Being a store symlink also means herdr's own installer cannot overwrite it.
        home.file.".claude/hooks/herdr-agent-state.sh".source =
          "${claudeHookFor pkgs}/hooks/herdr-agent-state.sh";

        # herdr's own config, linked STRAIGHT AT the working-tree file so edits are live and
        # herdr's settings UI can still write it. The header in that file carries the
        # trade-offs that choice brings. Assumes this repo lives at ~/nixos.
        xdg.configFile."herdr/config.toml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/dev/shell/herdr/config.toml";
      };
    };
}
