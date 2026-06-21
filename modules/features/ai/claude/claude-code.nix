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
{
  flake.modules.homeManager.claude =
    { pkgs, ... }:
    {
      programs.claude-code = {
        enable = true;
        package = pkgs.claude-code;

        # Global instructions, applied in every project. Source of truth is the
        # CLAUDE.md beside this file; Home Manager installs it (read-only) to
        # ~/.claude/CLAUDE.md, so edit it in the repo and rebuild. Project-specific
        # rules live in each repo's own CLAUDE.md instead (for this repo, ~/nixos/CLAUDE.md).
        context = ./CLAUDE.md;

        # mcpServers: added when mcp-nixos is wired (build order step 2).
      };
    };
}
