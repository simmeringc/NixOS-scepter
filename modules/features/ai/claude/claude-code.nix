# Claude Code (Anthropic's CLI). Declares only the authored layer of ~/.claude: the
# package, CLAUDE.md, the slash commands, the skills and the statusline script (all beside
# this file), and the MCP server entries (URLs only, tokens stay per machine).
# settings.json, session state, history, and credentials are left app-managed or out of Nix
# entirely.
#
# Policy bits ride the system managed-settings file instead
# (/etc/claude-code/managed-settings.json, nixos block below): it MERGES over the user's
# settings.json, so Nix pins the policy without freezing model/theme/permissions. That
# split is why this is a cross-layer feature.
#
# Gated on the cli role; HM reads it via osConfig, nixos via config.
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

          # nixpkgs lags Claude Code releases by enough that the packaged version predates
          # Fable 5.1 (added in 2.1.257), so the version is pulled forward through the
          # package's own `manifest` argument rather than by pinning a second nixpkgs. The
          # derivation reads only `version` and the checksum of the platform it is building,
          # so the file beside this one carries linux-x64 alone; add a platform there before
          # building this on another one.
          #
          # DELETE the override and that file once nixpkgs ships >= 2.1.257. Upstream has
          # since moved releases to zstd-compressed binaries at a different URL, and once
          # nixpkgs follows, a local manifest naming the uncompressed one fails the build.
          package = pkgs.claude-code.override {
            manifest = lib.importJSON ./claude-code-manifest.json;
          };

          # Declared MCP servers. The HM module bakes these into a generated plugin
          # (claude-code-home-manager) and links it into ~/.claude/skills/, where current
          # Claude Code discovers personal plugins; it never touches the app-managed
          # ~/.claude.json. That link is also why the skills entries below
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

            # Live NixOS/HM/nixpkgs option and package lookup: the agent queries real
            # option names before writing them instead of building the system to
            # spell-check its memory. Local stdio server, version-pinned from nixpkgs.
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
        # (rather than the Nix store closure) matches how everything else here is handled.
        # Assumes this repo lives at ~/nixos.
        # Project-specific rules live in each repo's own CLAUDE.md (for this repo, README.md).
        # (home.file is defined once below: attribute paths and a computed attrset cannot
        # both define home.file in one literal, so the static entries and the generated
        # per-skill entries merge into a single definition.)
        home.file = {
          ".claude/CLAUDE.md".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/CLAUDE.md";

          # The statusline script, whole-directory out-of-store symlink (nothing else
          # installs into ~/.claude/scripts, so the symlinked-parent restriction below does
          # not bite). It is activated by the nixos-class managed-settings block below,
          # which points Claude Code's statusLine at $HOME/.claude/scripts/statusline.sh.
          ".claude/scripts".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/scripts";

          # Custom slash commands (/scr, /eli, /foc, /ref): one markdown file per command in
          # commands/ beside this file, the basename being the command name. Same out-of-store
          # treatment as CLAUDE.md, and a WHOLE-DIRECTORY symlink like scripts above, so both
          # editing a command and ADDING one are rebuild-free (nothing here is read at eval
          # time, unlike the per-skill listing below). Nothing else installs into
          # ~/.claude/commands, so the symlinked-parent restriction described below does not
          # bite; the whole-directory form is also the safe one because Claude Code's command
          # scanner takes only regular files, so per-command symlinks risk being skipped.
          #
          # Deliberately NOT the HM module's own `commands`/`commandsDir` options: both copy
          # into the store, so every wording tweak would need a rebuild, which is exactly what
          # the CLAUDE.md note above rejects. `commandsDir` would also claim
          # this same path, so the two cannot coexist.
          ".claude/commands".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/claude/commands";
        }

        # Skills, same out-of-store treatment as CLAUDE.md (authored config we iterate on),
        # but linked PER SKILL, not as one whole-directory symlink. The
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
  # user's own settings.json (preserving that split). The command runs via a shell
  # with $HOME set and reads the session JSON on stdin; it targets the out-of-store-symlinked
  # script (homeManager block above), so edits to the repo script take effect with no rebuild.
  # Cross-layer companion to the homeManager block.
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
          # override the matching keys for good (the user cannot toggle them live). The
          # startup model, permission mode and global permission grants are on that list:
          # every session starts as Opus 5 (1M context) in auto mode, and changing that
          # default is an edit here plus a rebuild. Theme and the remaining live preferences
          # stay app-managed in the user's settings.json, so /config keeps saving.
          includeCoAuthoredBy = false; # enforce the no-AI-attribution commit rule (CLAUDE.md) in-tool
          skipDangerousModePermissionPrompt = true; # stable preference, reproducible on every host
          model = "opus[1m]"; # every new session starts as Opus 5 (1M context)
          permissions = {
            defaultMode = "auto"; # every new session starts in auto mode
            # Global permission grants. Permission rules union across settings files, so
            # these only ever add to what the user's own settings.json allows. Holding
            # them here is what keeps per-project .claude/settings.local.json files from
            # appearing at session launch directories: a grant worth keeping is promoted
            # into this list instead (the repo's pre-commit hook refuses a .claude/
            # inside ~/nixos).
            #
            # Two of these forms read like typos and are not. `Bash(perl *)` is the
            # trailing-wildcard form the permission dialog itself writes, and `perl:*` is
            # the identical rule; the DOUBLE slash in `Read(//etc/nixos/**)` is what
            # anchors a path at the filesystem root, where one slash would anchor it at
            # this settings file. `Skill(<name>)` is missing from the published docs but
            # real: the shipped binary builds and renders exactly that form.
            allow = [
              "Bash(nixos-version)"
              "Bash(perl *)"
              "Read(//etc/nixos/**)"
              "Skill(keybindings-help)"
            ];
          };
          statusLine = {
            type = "command";
            command = "$HOME/.claude/scripts/statusline.sh";
            padding = 0;
          };
        };
      };
    };
}
