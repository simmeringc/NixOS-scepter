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

          # Declared MCP servers. The HM module bakes these into a generated plugin
          # (claude-code-home-manager) and links it into ~/.claude/skills/, where current
          # Claude Code discovers personal plugins; it never touches the app-managed
          # ~/.claude.json (README.md §6.3). That link is also why the skills entries below
          # are per-skill symlinks, not one directory symlink. Only the server *entry* (URL,
          # transport) is declared: OAuth consent runs in-app per machine via /mcp and the
          # token stays in Claude Code's own state, never in Nix.
          mcpServers = {
            # Fastmail's official hosted MCP (mail, calendar, contacts over JMAP).
            # Remote server, so nothing runs locally and there is nothing to update.
            fastmail = {
              type = "http";
              url = "https://api.fastmail.com/mcp";
            };

            # Live NixOS/HM/nixpkgs option and package lookup (README.md §7 step 2,
            # landed 08-08-26): the agent queries real option names before writing
            # them instead of building the system to spell-check its memory. Local
            # stdio server from nixpkgs, version-pinned like everything else.
            mcp-nixos = {
              type = "stdio";
              command = lib.getExe pkgs.mcp-nixos;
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
        # (home.file is defined once below: attribute paths and a computed attrset cannot
        # both define home.file in one literal, so the static entries and the generated
        # per-skill entries merge into a single definition.)
        home.file = {
          # SOUL.md (beside this file) needs no link of its own: CLAUDE.md pulls it in
          # with an @-import by absolute repo path, so it is live-editable like this
          # file but invisible to the module. Documented here so it is not "missing".
          ".claude/CLAUDE.md".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/CLAUDE.md";

          # The statusline script, whole-directory out-of-store symlink (nothing else
          # installs into ~/.claude/scripts, so the symlinked-parent restriction below does
          # not bite). It is activated by the nixos-class managed-settings block below,
          # which points Claude Code's statusLine at $HOME/.claude/scripts/statusline.sh.
          ".claude/scripts".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/scripts";
        }

        # Skills, same out-of-store treatment as CLAUDE.md (authored config we iterate on,
        # README.md §6.3), but linked PER SKILL, not as one whole-directory symlink. The
        # home-manager claude-code module (with claude-code >= 2.1.157) delivers each managed
        # plugin, including the generated claude-code-home-manager plugin that carries the
        # mcpServers above, as its own entry inside ~/.claude/skills/. A child entry cannot be
        # installed under a parent that is itself a symlink (home-manager-files fails with
        # "outside $HOME"), so ~/.claude/skills must be a real directory. Consequence: EDITING
        # a skill still takes effect immediately with no rebuild (each link points at the live
        # repo tree), but ADDING or REMOVING a skill needs a git add plus a rebuild, because
        # this listing is read at eval time. Claude Code discovers skills at
        # ~/.claude/skills/<name>/SKILL.md (flat, the loader does not recurse; see the Skills
        # section in CLAUDE.md).
        // lib.mapAttrs' (
          name: _:
          lib.nameValuePair ".claude/skills/${name}" {
            source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/skills/${name}";
          }
        ) (lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./skills));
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
