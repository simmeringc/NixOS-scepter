# Security Manager (update security plan Part 2, subsystems/security/plans/2026-08-08_os-update-security-plan.md):
# the update lifecycle. Nothing on this system updates itself; the OS changes at exactly
# one moment, the flake.lock bump, and Security Manager is the vetting gate in front of it:
# weekly candidate branches (build-not-switch), nvd/nix-diff manifest, vulnxscan CVE
# scan, a headless-Claude triage pass, per-input quarantine clocks enforced at apply,
# and fwupd firmware as a second door that never shares the apply button.
#
# Three pieces, one concern, foldered together:
#   - update-pipeline.sh, the CLI (beside this file): owns the whole pipeline; the GUI is a
#     face, not a brain. Installed SYSTEM-wide like privacy-status, because the
#     Noctalia bar (a systemd user service) resolves /run/current-system/sw/bin.
#   - this module: options, the declared policy as /etc/security-manager/config.json, the
#     weekly Home Manager pull timer, fwupd.
# The face lives in desktop/system-settings/ (the Security section of the one window);
# `security-manager gui` lands there, and the bar signal rides that module's gear.
{
  flake.modules.nixos.security-manager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.security.manager.updates;

      security-manager = pkgs.writeShellApplication {
        name = "security-manager";
        runtimeInputs = [
          config.nix.package # nix build / flake update / path-info / diff-closures
          pkgs.git
          pkgs.jq
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.gnused
          pkgs.findutils # find -newermt + xargs: the mtime-bounded audit-log scan
          pkgs.nvd # version manifest
          pkgs.nix-diff # recipe-layer diff (the two-line-rule surface)
          pkgs.sbomnix # vulnxscan + sbomnix
          pkgs.vulnix # vulnxscan backend: NixOS-native CVE feed
          pkgs.grype # vulnxscan backend: Anchore feed
          pkgs.osv-scanner # vulnxscan backend: OSV feed
          pkgs.libnotify # timer-run completion notifications
          pkgs.fwupd # fwupdmgr client (daemon comes from services.fwupd below)
          pkgs.procps # sysctl, for the suite's hardening spot-checks
          pkgs.iproute2 # ss, for the inbound surface's listening-socket table
          pkgs.zstd # `logs` reads the vault's compressed day archives
          pkgs.gawk # `logs` slices LAUREL timestamps out of the live window
        ];
        # sudo, nixos-rebuild and the user's `claude` CLI resolve from the ambient PATH
        # (writeShellApplication prepends, not replaces); claude is deliberately not a
        # closure dependency, and the CLI degrades to agent=skipped without it. The
        # suite collectors resolve usbguard / persistence-report / privacy-status / qs
        # the same ambient way: each is optional and its surface degrades honestly.
        # Composition order matters: security-manager.sh (pipeline) + suite.sh (whole-posture
        # collectors) + main.sh (usage + dispatch, which must come last).
        text =
          builtins.readFile ./update-pipeline.sh
          + builtins.replaceStrings [ "@home@" ] [ config.my.user.home ] (builtins.readFile ./suite.sh)
          + builtins.readFile ./main.sh;
      };
    in
    {
      options.my.security.manager.updates = {
        enable = lib.mkEnableOption "Security Manager update pipeline (update security plan Part 2)";

        flakeHost = lib.mkOption {
          type = lib.types.str;
          default = config.networking.hostName;
          description = ''
            nixosConfigurations attribute the pipeline builds and applies.

            Follows the hostname rather than naming one host, because this defaulted to the
            literal `nixos` until 2026-09-16 and the rename to `nixos-scepter` would have
            pointed the weekly unattended `security-manager pull` at an attribute that had
            stopped existing - a failure on a timer, not in front of anyone. Override it only
            where the attribute name and the hostname genuinely differ.
          '';
        };

        mainBranch = lib.mkOption {
          type = lib.types.str;
          default = "main";
          description = "Branch candidates fork from and merge back into (the deployed baseline).";
        };

        schedule = lib.mkOption {
          type = lib.types.str;
          default = "weekly";
          description = "systemd OnCalendar expression for the unattended `security-manager pull` timer.";
        };

        autoPull = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Arm the unattended weekly `security-manager pull` timer. Off leaves the whole
            pipeline hand-callable (`security-manager pull`) with nothing firing on its own;
            a host flips this off while the system is still being set up.
          '';
        };

        agent.enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Run the headless-Claude triage pass on every candidate (U2). The agent
            writes a verdict into the report; it never merges. Degrades to
            agent=skipped when the claude CLI is missing.
          '';
        };

        firmware.enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Enable fwupd and fold pending firmware into pull/status/report. Applying
            stays a separate deliberate door (security-manager firmware-apply), because a
            generation rollback cannot roll back a BIOS.
          '';
        };

        quarantine = {
          trustedDays = lib.mkOption {
            type = lib.types.ints.unsigned;
            default = 7;
            description = ''
              Quarantine days for the trusted, heavily-watched inputs. 7 by decision
              (see the update-security plan): documented worm yank-latency is hours to days, so a week
              keeps nearly all the protection at half the staleness.
            '';
          };
          unknownDays = lib.mkOption {
            type = lib.types.ints.unsigned;
            default = 30;
            description = ''
              Quarantine days for any input NOT in trustedInputs/inputDays. Long on
              purpose: an unrecognized input is exactly the small-project,
              few-eyes, AUR-attack-shaped case.
            '';
          };
          trustedInputs = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [
              "nixpkgs"
              "home-manager"
              "flake-parts"
              "import-tree"
              "sops-nix"
            ];
            description = "Inputs that get trustedDays; everything else gets unknownDays.";
          };
          inputDays = lib.mkOption {
            type = lib.types.attrsOf lib.types.ints.unsigned;
            default = { };
            description = "Explicit per-input day overrides; wins over both defaults.";
          };
        };
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [
          security-manager
          # Muscle-memory alias: `airlock` was this CLI's name until 2026-08-23, and the
          # dated records legitimately say so. Silent exec so scripts keep working; retire
          # it once nothing reaches for the old name.
          (pkgs.writeShellScriptBin "airlock" ''exec security-manager "$@"'')
        ];

        # The declared quarantine policy the CLI enforces at apply time (U3). The CLI
        # falls back to $HOME/nixos for the repo path; everything else is pinned here.
        # The .suite section is the whole-posture declared truth for `security-manager
        # overview`/`config` and the app: what the RUNNING system was configured
        # as, rendered at build from the sibling my.security.* options (attrByPath, so
        # a host without some sibling module still evaluates).
        environment.etc."security-manager/config.json".text = builtins.toJSON {
          inherit (cfg) flakeHost mainBranch;
          # Repo-relative by requirement, not preference: reports are committed on
          # updates/<date> branches and addressed as `git show <branch>:<path>`, so they
          # must live inside the repo. Scoped to this feature directory (2026-08-23)
          # rather than the subsystems/ record, which holds the humans' investigation
          # runs; the leading underscore is for import-tree, which skips _-prefixed
          # paths, so nothing written here can ever enter the module eval.
          reportDir = "modules/features/security/security-manager/_outputs";
          agent = cfg.agent.enable;
          firmware = cfg.firmware.enable; # gates the CLI's fwupd queries (the client binary is always in its closure)
          whitelist = "modules/features/security/security-manager/_outputs/whitelist.csv"; # vulnxscan false-positive list, repo-relative
          quarantine = {
            unknownDays = cfg.quarantine.unknownDays;
            inputs =
              (lib.genAttrs cfg.quarantine.trustedInputs (_: cfg.quarantine.trustedDays))
              // cfg.quarantine.inputDays;
          };
          suite = {
            opensnitchMode = lib.attrByPath [ "my" "security" "opensnitch" "mode" ] "unknown" config;
            usbguardMode = lib.attrByPath [ "my" "security" "usbguard" "mode" ] "unknown" config;
            hardeningEnabled = lib.attrByPath [ "my" "security" "hardening" "enable" ] false config;
            laurelEnabled = lib.attrByPath [ "my" "security" "auditd" "laurel" "enable" ] false config;
            sopsEnabled = lib.attrByPath [ "my" "security" "sops" "enable" ] false config;
            ageKeyFile = lib.attrByPath [ "sops" "age" "keyFile" ] "" config;
            trustedDays = toString cfg.quarantine.trustedDays;
            # The inbound half of the network surface. Read straight from
            # networking.firewall rather than through attrByPath: unlike the my.security.*
            # siblings it is core NixOS and always evaluates. This is the declared opening
            # list; sec_firewall pairs it with the live listening sockets, and a port open
            # with nothing behind it (or a listener the firewall is covering) is exactly
            # the disagreement the app exists to show.
            firewall = {
              enabled = config.networking.firewall.enable;
              # Which backend actually carries the rules, so the app can name it
              # instead of hardcoding a label that goes stale the day this flips.
              backend = if config.networking.nftables.enable then "nftables" else "iptables";
              tcp = config.networking.firewall.allowedTCPPorts;
              udp = config.networking.firewall.allowedUDPPorts;
              trusted = config.networking.firewall.trustedInterfaces;
              ranges =
                map (r: {
                  inherit (r) from to;
                  proto = "tcp";
                }) config.networking.firewall.allowedTCPPortRanges
                ++ map (r: {
                  inherit (r) from to;
                  proto = "udp";
                }) config.networking.firewall.allowedUDPPortRanges;
            };
          };
        };

        # The firmware channel's daemon, owned HERE and not by Part 1: fwupd is an
        # update channel, so it rides the Security Manager doors (the plan records the amendment).
        services.fwupd.enable = cfg.firmware.enable;
      };
    };

  flake.modules.homeManager.security-manager =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      # Standard `or false` polarity for the standalone HM path.
      enabled = (osConfig.my.security.manager.updates.enable or false) && osConfig.my.roles.cli;
      schedule = osConfig.my.security.manager.updates.schedule or "weekly";
      autoPull = osConfig.my.security.manager.updates.autoPull or true;

    in
    {
      config = lib.mkIf enabled {
        # U3 scheduler: unattended weekly pull as a user unit. User-level on purpose:
        # builds run fine as the user, and the agent pass needs the user's claude
        # credentials. By review day the candidate is already built, scanned, triaged,
        # and aging; the human part is reading and one button.
        # /run/current-system/sw/bin path because the CLI is a SYSTEM package the HM
        # layer cannot reference as a derivation.
        systemd.user.services.security-manager-pull = {
          Unit.Description = "Security Manager weekly update pull (candidate + build + scan + triage)";
          Service = {
            Type = "oneshot";
            ExecStart = "/run/current-system/sw/bin/security-manager pull --notify";
            # Builds and scans; keep it out of the foreground's way like the
            # store-verify timer.
            Nice = 19;
            IOSchedulingClass = "idle";
          };
        };
        systemd.user.timers.security-manager-pull = lib.mkIf autoPull {
          Unit.Description = "Security Manager weekly update pull";
          Timer = {
            OnCalendar = schedule;
            Persistent = true; # catch up a cycle missed while powered off
            RandomizedDelaySec = "1h";
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };
    };
}
