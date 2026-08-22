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

  # Agent integration hooks, taken OUT OF the pinned herdr binary rather than vendored into
  # this repo. `herdr integration install <agent>` writes its bundled copy into whatever
  # config directory it is handed, so building against $out keeps hook and package on one
  # version: bumping the flake tag rebuilds the hooks with it, and there is no second copy
  # here to go stale.
  #
  # Each hook reports its agent's own session id to the herdr socket at session start. That
  # is the ONLY thing that lets herdr bring a pane back as `claude --resume <id>` or
  # `grok --resume <id>` after a server restart or a reboot: no process survives a reboot,
  # so restore is a relaunch, and without the id a restored pane is a bare shell in the
  # right directory. Both are silent no-ops outside herdr (they exit unless HERDR_ENV is
  # set), and both need python3, which the cli role already carries.
  #
  # `herdr integration status` reads the version marker out of the script alone and ignores
  # the surrounding config, so it reports each integration as current even though Nix, not
  # herdr's installer, owns the path. Being store symlinks also means herdr's own installer
  # cannot overwrite them.
  hookFor =
    pkgs: agent: env:
    pkgs.runCommand "herdr-${agent}-hook" { } ''
      mkdir -p "$out"
      ${env}="$out" ${herdrFor pkgs}/bin/herdr integration install ${agent}
      # The claude installer also drops a settings.json carrying the path it was handed.
      # That registration is declared elsewhere, so the file is discarded; grok writes no
      # such file, where this is a no-op.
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
    let
      claudeHook = hookFor pkgs "claude" "CLAUDE_CONFIG_DIR";
      grokHook = hookFor pkgs "grok" "GROK_HOME";
    in
    {
      config = lib.mkIf osConfig.my.roles.cli {
        home.packages = [ (herdrFor pkgs) ];

        home.file = {
          # Claude Code: herdr's installer registers its hook in the app-managed
          # settings.json. That half is declared instead in the managed-settings block of
          # ai/claude/claude-code.nix, so only the script is placed here.
          ".claude/hooks/herdr-agent-state.sh".source = "${claudeHook}/hooks/herdr-agent-state.sh";

          # Grok Build (ai/grok-build.nix): grok merges every hooks/*.json in its config
          # directory, so herdr's registration is a self-contained file of its own and both
          # halves can be placed here. herdr.json points at the script's store path, which
          # is the same content this symlink resolves to.
          ".grok/hooks/herdr-agent-state.sh".source = "${grokHook}/hooks/herdr-agent-state.sh";
          ".grok/hooks/herdr.json".source = "${grokHook}/hooks/herdr.json";
        };

        # herdr's own config, linked STRAIGHT AT the working-tree file so edits are live and
        # herdr's settings UI can still write it. The header in that file carries the
        # trade-offs that choice brings. Assumes this repo lives at ~/nixos.
        xdg.configFile."herdr/config.toml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/dev/shell/herdr/config.toml";
      };
    };
}
