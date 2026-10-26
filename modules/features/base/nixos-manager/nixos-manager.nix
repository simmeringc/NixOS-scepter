# NixOS Manager (subsystems/nixos-operations/plans/2026-08-17_nixos-manager-plan.md): what this
# system is made of, and how to move between the states it has already been in.
#
# The boundary that defines it: Security Manager owns change that has not happened yet (the flake
# lock bump, behind a candidate branch and a quarantine clock). This owns state that already
# exists. A generation is a fact about the past and belongs here; an update candidate never
# does. Neither application imports from the other. They share a design language written
# down in subsystems/app-design/quickshell/2026-08-17_style-guide.md and nothing else.
#
# Two pieces, one concern, foldered together:
#   - nixos-manager.sh + main.sh, the CLI (beside this file): owns every collector and every
#     action; any GUI is a face, not a brain. Installed SYSTEM-wide so it resolves from
#     /run/current-system/sw/bin like security-manager does, which is what a user unit can reach.
#   - this module: options, the declared config at /etc/nixos-manager/config.json, and the
#     weekly nix-index build that makes `nixos-manager locate` answerable.
# The face lives in desktop/system-settings/ (the NixOS section of the one window);
# `nixos-manager gui` lands there, and the bar signal rides that module's gear.
{
  flake.modules.nixos.nixos-manager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.nixos-management;

      nixos-manager = pkgs.writeShellApplication {
        name = "nixos-manager";
        runtimeInputs = [
          config.nix.package # path-info, flake metadata, why-depends
          pkgs.git # the one log call that resolves commit subjects
          pkgs.jq
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.gnused
          pkgs.findutils
          pkgs.nvd # generation diffs
          pkgs.nh # the prune itself; see the plan on why the PREVIEW is ours
          pkgs.nix-tree # closure explorer, launched not reimplemented
        ]
        ++ lib.optional cfg.index.enable pkgs.nix-index;
        # sudo and the user's terminal resolve from the ambient PATH
        # (writeShellApplication prepends, not replaces). sudo is deliberately not a closure
        # dependency: the two commands that need it are interactive by design and the CLI
        # degrades to a clear error without it.
        text =
          builtins.replaceStrings [ "@user@" ] [ config.my.user.name ] (builtins.readFile ./nixos-manager.sh)
          + builtins.readFile ./main.sh;
      };
    in
    {
      options.my.nixos-management = {
        enable = lib.mkEnableOption "NixOS Manager: generations, store and flake inspection";

        flake = lib.mkOption {
          type = lib.types.str;
          default = "${config.my.user.home}/nixos";
          defaultText = lib.literalExpression ''"''${config.my.user.home}/nixos"'';
          description = ''
            Path to the flake repository. Used for two things: resolving each generation's
            recorded revision into a commit subject, and reading the lock file. A wrong path
            costs the commit column and the Flake page, nothing else.
          '';
        };

        gc.keep = lib.mkOption {
          type = lib.types.ints.positive;
          default = 20;
          description = ''
            Generations to keep regardless of age when pruning. This does NOT make pruning
            automatic: base/nix.nix leaves nix.gc.options empty on purpose so no timer ever
            deletes a generation. This is the floor the manual prune uses when you ask for it.
          '';
        };

        gc.keepDays = lib.mkOption {
          type = lib.types.ints.positive;
          default = 30;
          description = "Keep every generation built within this many days, on top of gc.keep.";
        };

        index.enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Build a weekly nix-index so `nixos-manager locate` can answer which package
            provides a given file. This is the only part of the tool that costs anything on a
            timer, which is why it has its own switch.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ nixos-manager ];

        # Capture what this generation was built from, at every switch AND every boot (both
        # run activation). Without this a generation is only a git rev baked into an
        # immutable store path, and rewriting any commit message orphans it permanently:
        # see the long note above cmd_record_subjects for why a tag is the wrong answer.
        #
        # Cannot fail a switch: recording a commit subject is a nicety, and a rebuild that
        # died over one would be a real outage caused by a cosmetic feature. But it SAYS SO
        # when it fails rather than going quiet: the first version sent both streams to
        # /dev/null and a silent failure (git refusing the user-owned repo to root) looked
        # exactly like success for a whole switch cycle.
        system.activationScripts.nixosManagerSubjects = {
          deps = [ "var" ]; # /var/lib has to exist before we write into it
          text = ''
            ${nixos-manager}/bin/nixos-manager record-subjects >/dev/null \
              || echo "nixos-manager: record-subjects failed; generation subjects not captured" >&2
          '';
        };

        # Declared truth for the CLI, rendered from the options above so the tool and the
        # configuration cannot disagree. Same shape as /etc/security-manager/config.json.
        environment.etc."nixos-manager/config.json".text = builtins.toJSON {
          inherit (cfg) flake;
          gcKeep = cfg.gc.keep;
          gcKeepDays = cfg.gc.keepDays;
        };
      };
    };

  flake.modules.homeManager.nixos-manager =
    {
      osConfig,
      pkgs,
      lib,
      ...
    }:
    let
      # Standard `or false` polarity for the standalone HM path.
      enabled = (osConfig.my.nixos-management.enable or false) && osConfig.my.roles.cli;
      indexed = osConfig.my.nixos-management.index.enable or false;
    in
    {
      config = lib.mkIf (enabled && indexed) {
        # nix-locate needs an index, and building it means walking every package in
        # nixpkgs. Weekly, at low priority, with Persistent so a week spent powered off
        # is caught up rather than skipped. Not a system unit: the index lands in the
        # user's cache and only this user queries it.
        systemd.user.services.nix-index = {
          Unit.Description = "Build the nix-index database (nixos-manager locate)";
          Service = {
            Type = "oneshot";
            ExecStart = "${pkgs.nix-index}/bin/nix-index";
            Nice = 19;
            IOSchedulingClass = "idle";
          };
        };
        systemd.user.timers.nix-index = {
          Unit.Description = "Weekly nix-index rebuild";
          Timer = {
            OnCalendar = "weekly";
            Persistent = true;
            RandomizedDelaySec = "2h";
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };
    };
}
