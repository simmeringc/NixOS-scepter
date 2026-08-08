# Claude Code (Anthropic's CLI): declaratively manage only the authored layer of
# ~/.claude. We capture what we write and want reproducible across machines: the
# package, the global instructions file (CLAUDE.md, beside this file), and the MCP
# server entries (mcpServers below; URLs only, tokens stay per machine).
#
# We deliberately do not manage the user's settings.json, session state, history, caches, or
# credentials. Those are app-maintained or secret, so they stay mutable or out of Nix.
# Leaving `settings` and `marketplaces` unset means this module does not write the user's
# settings.json, so the app keeps managing theme/model/permissions live.
#
# What we DO fix declaratively are policy bits and the statusline, via Claude Code's system
# "managed settings" file (/etc/claude-code/managed-settings.json, the nixos-class block below):
# no Co-Authored-By trailer, skip the dangerous-mode prompt, and the statusline command. Managed
# settings MERGE and override only the keys they define, so these are pinned by Nix while the
# user's own settings.json (model, theme, permissions) stays app-managed and live. This is a
# cross-layer feature (README.md §5.3): the homeManager block installs the script, the nixos
# block sets the policy.
#
# The package is pinned here (via programs.claude-code), not in the baseline.
#
# Gated on the cli role (a CLI tool wanted on every interactive host); the HM block reads it via
# osConfig, the nixos block via config. See modules/features/profiles/profiles.nix.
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

          # Declared MCP servers. The HM module bakes these into a Nix-store plugin dir
          # (.mcp.json) and wraps `claude` with --plugin-dir; it never touches the
          # app-managed ~/.claude.json (README.md §6.3). Only the server *entry* (URL,
          # transport) is declared: OAuth consent runs in-app per machine via /mcp and the
          # token stays in Claude Code's own state, never in Nix.
          # (mcp-nixos joins this list when build order step 2 lands; see README.md §7.)
          mcpServers = {
            # Fastmail's official hosted MCP (mail, calendar, contacts over JMAP).
            # Remote server, so nothing runs locally and there is nothing to update.
            fastmail = {
              type = "http";
              url = "https://api.fastmail.com/mcp";
            };
          };

          # NB: we intentionally do NOT set `context = ./CLAUDE.md` here. That would bake a
          # read-only store copy of the instructions, so every edit needs a rebuild. Instead
          # we link the live repo file below, for rebuild-free edits.
        };

        # jq is a hard runtime dependency of the statusline script (scripts/statusline.sh
        # parses the session JSON with it; without jq every field is empty). Claude Code runs
        # the statusLine command in the user's session, so a user-profile package is on PATH.
        # git is also used by the script but degrades gracefully when absent.
        home.packages = [ pkgs.jq ];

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
        # activated by the nixos-class managed-settings block below, which points Claude Code's
        # statusLine at $HOME/.claude/scripts/statusline.sh.
        home.file.".claude/skills".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/skills";
        home.file.".claude/scripts".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/scripts";
      };
    };

  # Statusline, declared system-side via Claude Code's "managed settings" policy file. We use
  # the managed file rather than the user's ~/.claude/settings.json on purpose: managed settings
  # MERGE and override only the keys they define (confirmed against the Claude Code docs), so
  # statusLine is fixed by Nix while theme/model/permissions stay app-managed and live in the
  # user's own settings.json (preserving the README §6.3 decision). The command runs via a shell
  # with $HOME set and reads the session JSON on stdin; it targets the out-of-store-symlinked
  # script (homeManager block above), so edits to the repo script take effect with no rebuild.
  # Cross-layer companion to the homeManager block (README.md §5.3).
  flake.modules.nixos.claude =
    {
      config,
      lib,
      ...
    }:
    {
      config = lib.mkIf config.my.roles.cli {
        environment.etc."claude-code/managed-settings.json".text = builtins.toJSON {
          # Only stable "always true, everywhere" policy belongs here, since managed settings
          # override the matching keys for good (the user cannot toggle them live). Volatile
          # preferences (model, theme, permissions) stay out, in the app-managed settings.json,
          # so /model, /config, and permission prompts keep saving.
          includeCoAuthoredBy = false; # enforce the no-AI-attribution commit rule (CLAUDE.md) in-tool
          skipDangerousModePermissionPrompt = true; # stable preference, reproducible on every host
          statusLine = {
            type = "command";
            command = "$HOME/.claude/scripts/statusline.sh";
            padding = 0;
          };
        };
      };
    };
}
