# Security Manager (endpoint security plan Part 4): the confinement half of the security
# suite, and the future home of the whole thing.
#
# NAMING. This was Airlock until 2026-08-23, renamed to join the manager family
# (nixos-manager, disk-manager, device-manager, file-manager) whose shape it already
# copied: a CLI, a Quickshell app, a Noctalia plugin. The merge landed the same day this
# confinement module did: update-pipeline.nix/.sh (the former airlock.nix/.sh), suite.sh,
# main.sh, ingest-scan.nix, app/ and plugin/ all live here now. What deliberately kept
# the old name: the `airlock` CLI alias (muscle memory and recorded procedures), the
# dated records under subsystems/ (history is not renamed), and the existing ingest data
# under /var/lib/airlock/ingest (new runs land in /var/lib/security-manager/ingest; the
# 2026-08-23 sweep SUMMARY points at the old path and stays true).
#
# WHAT THIS SHIPS TODAY. `security-surface`, a read-only report of the machine's security
# surface: the kernel controls that are actually on, which high-value files any process
# running as this user can still read, how much of the GUI application set is confined,
# and who is currently able to watch the keyboard and the screen. It answers "what is the
# exposure right now" in one command, and emits the same data as JSON so the app can
# render it without a second implementation.
#
# It measures rather than enforces, deliberately and in this order: confinement coverage
# is currently 0% and the number only means something if it is measured the same way
# before and after each stage of the plan lands. This is the baseline that later stages
# move.
{
  flake.modules.nixos.security-manager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.security.manager;

      # The declared confinement registry, rendered to /etc so the reporter reads Nix's
      # truth rather than re-deriving it. Empty today; the per-application door (S4) adds
      # entries here, and coverage in the report moves off zero on its own as it does.
      # Same shape of contract as security-manager's /etc/security-manager/config.json.
      surfaceConfig = pkgs.writeText "security-surface.json" (
        builtins.toJSON {
          jewels = cfg.jewels;
          confined = cfg.confined;
        }
      );

      securitySurface = pkgs.writeShellApplication {
        name = "security-surface";
        runtimeInputs = [
          pkgs.coreutils # stat, cat, wc
          pkgs.jq
          pkgs.findutils # find, for the single-pass /proc walks
          pkgs.util-linux # findmnt, for the store mount options
          pkgs.python3 # the Landlock ABI probe (a syscall, no file to read) and the
          # desktop-entry walk, which is one process by budget
        ];
        text = builtins.readFile ./security-surface.sh;
      };
    in
    {
      options.my.security.manager = {
        enable = lib.mkEnableOption "Security Manager: confinement and the surface report";

        jewels = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            "$HOME/.ssh"
            "$HOME/.config/sops/age/keys.txt"
            "$HOME/.config/Bitwarden/data.json"
            "$HOME/.config/google-chrome"
            "$HOME/.config/BraveSoftware"
            "$HOME/.cache/cliphist/db"
          ];
          description = ''
            The high-value paths whose exposure the surface report tracks: the files worth
            stealing from this account. Written with a literal $HOME, expanded by the
            reporter at run time, so the list stays host-agnostic.

            The report states, for each, whether an arbitrary process running as this user
            can still read it. Every entry reads EXPOSED until confinement lands, which is
            the honest baseline rather than a defect.
          '';
        };

        confined = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            Applications currently launched under confinement, by desktop-entry name. The
            per-application door populates this; until then it is empty and the report
            says 0% coverage, which is true.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ securitySurface ];
        environment.etc."security-manager/surface.json".source = surfaceConfig;
      };
    };
}
