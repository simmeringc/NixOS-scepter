# NixOS Manager usage + dispatch. Last file in the nixos-manager.nix composition, so every
# cmd_* is defined by the time the case below executes. New subcommands register here.

usage() {
  cat <<'EOF'
nixos-manager: what this system is made of, and where it has been
  (subsystems/nixos-operations/plans/2026-08-17_nixos-manager-plan.md)

read:
  nixos-manager overview [--json]         the rollup the app's first page renders
  nixos-manager generations [--json] [--sizes] [--limit N]
                                          every generation, newest first. * is the boot
                                          default, b is what you are running right now.
                                          --sizes adds closure sizes and costs ~3s.
  nixos-manager store [--json]            disk, and what a prune would remove
  nixos-manager flake [--json]            locked inputs and how old each pin is
  nixos-manager diff [<from>] <to>        nvd between two generations (from = current)

change (each needs root and asks first):
  nixos-manager rollback <generation>     activate it now and make it the boot default
  nixos-manager set-boot <generation>     make it the boot default without activating
  nixos-manager gc [--dry] [--keep N] [--keep-since DAYS]
                                          prune generations. Deliberately manual: no timer
                                          on this machine ever deletes one (base/nix.nix).

look up:
  nixos-manager search <term>             packages and options (nh search)
  nixos-manager locate <file>             which package provides a file (nix-locate)
  nixos-manager why <path>                why something is in the system closure
  nixos-manager tree [path]               explore the closure (nix-tree)

  nixos-manager gui                       open System Settings at the NixOS section
  nixos-manager barstate [--live-only]    one line for the System Settings rollup; see the function
  nixos-manager record-subjects           (root) capture what each generation was built
                                          from, so a history rewrite cannot orphan it.
                                          Runs itself at every switch and every boot.

Updating the flake lock is NOT here. That is Security Manager's, which puts a candidate branch, a
CVE scan and a quarantine clock in front of it: `security-manager pull`, then `security-manager apply`.
EOF
}

case "${1:-}" in
  overview) shift; cmd_overview "$@" ;;
  generations | gens) shift; cmd_generations "$@" ;;
  store) shift; cmd_store "$@" ;;
  flake) shift; cmd_flake "$@" ;;
  diff) shift; cmd_diff "$@" ;;
  rollback) shift; cmd_rollback "$@" ;;
  set-boot) shift; cmd_set_boot "$@" ;;
  gc) shift; cmd_gc "$@" ;;
  search) shift; cmd_search "$@" ;;
  locate) shift; cmd_locate "$@" ;;
  why) shift; cmd_why "$@" ;;
  tree) shift; cmd_tree "$@" ;;
  gui) shift; cmd_gui "$@" ;;
  barstate) shift; cmd_barstate "$@" ;;
  record-subjects) shift; cmd_record_subjects "$@" ;;
  -h | --help | help | "") usage ;;
  *) usage; die "unknown command: $1" ;;
esac
