# Claude Code (Anthropic's CLI): declaratively manage only the authored layer of
# ~/.claude. We capture what we write and want reproducible across machines: the
# package and the global instructions file (CLAUDE.md), which sits beside this file.
#
# We deliberately do not manage settings.json, session state, history, caches, or
# credentials. Those are app-maintained or secret, so they stay mutable or out of Nix.
# Leaving `settings` and `marketplaces` unset means this module does not write
# settings.json, so the app keeps managing theme/model/permissions live.
#
# The package is pinned here (via programs.claude-code), not in the baseline.
#
# Gated on the cli role (a CLI tool wanted on every interactive host); reads it via
# osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.claude =
    {
      config,
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.claude-code = {
          enable = true;
          package = pkgs.claude-code;

          # mcpServers: added when mcp-nixos is wired (build order step 2).

          # NB: we intentionally do NOT set `context = ./CLAUDE.md` here. That would bake a
          # read-only store copy of the instructions, so every edit needs a rebuild. Instead
          # we link the live repo file below, for rebuild-free edits.
        };

        # Global instructions, applied in every project. Linked as an OUT-OF-STORE symlink
        # straight to the live repo file, so ~/.claude/CLAUDE.md -> the working tree and
        # edits take effect immediately, no rebuild. The whole flake is already backed up
        # and reproduced via git, so the file's content reproducibility riding on git
        # (rather than the Nix store closure) matches how everything else here is handled;
        # see the convention in README.md §6.3. Assumes this repo lives at ~/nixos.
        # Project-specific rules live in each repo's own CLAUDE.md (for this repo, README.md).
        home.file.".claude/CLAUDE.md".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/CLAUDE.md";

        # Skills and the statusline script, same out-of-store treatment as CLAUDE.md (authored
        # config we iterate on, README.md §6.3): the whole directory is symlinked to the live
        # repo tree, so adding or editing a skill or the script takes effect with no rebuild.
        # Claude Code discovers skills at ~/.claude/skills/<name>/SKILL.md (flat, the loader
        # does not recurse; see the Skills section in CLAUDE.md). The statusline script is
        # inert until settings.json (app-managed, not declared here) points statusLine at
        # ~/.claude/scripts/statusline.sh.
        home.file.".claude/skills".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/skills";
        home.file.".claude/scripts".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/scripts";
      };
    };
}
