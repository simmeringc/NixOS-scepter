# Disk Manager usage + dispatch. Last file in the disk-manager.nix composition, so every
# cmd_* is defined by the time the case below executes. New subcommands register here.

usage() {
  cat <<'EOF'
disk-manager: is my data okay?
  (subsystems/storage/2026-08-16_storage-health-plan.md)

read (no root; these read the collector's file):
  disk-manager overview [--json] [--only a,b]   everything, or named sections
  disk-manager disks [--json]                   every drive, SMART verdict, fill level
  disk-manager vault [--json]                   LUKS state, mount state, last scrub
  disk-manager scrubs [--json]                 every completed scrub, oldest first
  disk-manager repos [--json]                   restic jobs: last run, result, next run
  disk-manager keys [--json]                    key material: present or not (stat, never read)
  disk-manager snapshots [--json]               the cached snapshot list
  disk-manager tools [--json]                   which disk utilities this machine has
  disk-manager smart <device>                   the drive's full record (root; smartctl -x)

collect (root; these are what the timers run):
  disk-manager collect [--quiet]                write /run/disk-manager/health.json
  disk-manager snapshots --refresh              fetch snapshot lists from B2 (network)

restore (root; this is what replaced Backrest):
  disk-manager browse <repo>                    mount the repo read-only, open it in
                                                Dolphin, unmount on Ctrl+C
  disk-manager ls <repo> [snapshot]             list what is inside a snapshot
  disk-manager mountpath <repo>                 where a browse mount lands (no root)
  disk-manager restore-test [--deep 50G] [--repo n] [--keep n]
                                                prove a repo gives the data back (root)
  disk-manager restore-tests [--json]           every restore test this machine has run
  disk-manager restore <repo> <snapshot|latest> <path> <target>
                                                pull one path out without mounting

change (root; each says what it will do first):
  disk-manager backup <repo>                    run a backup now, off-schedule
  disk-manager verify <repo>                    deep-verify a repo now (costs egress)
  disk-manager scrub                            scrub the vault now (hours; safe on SMR)
  disk-manager selftest <device> [short|long]   ask a drive to test itself
  disk-manager unlock                           unlock and mount the vault
  disk-manager lock                             unmount and lock it

  disk-manager gui                              open System Settings at the Storage section
  disk-manager barstate [--json]                one small object for the System Settings rollup

Formatting and partitioning are deliberately NOT here, and will not be added. The vault was
formatted by hand for the reason media-vault.nix states at its header: nothing in this repo
should be able to reformat a disk holding terabytes as a side effect of a rebuild.
EOF
}

case "${1:-}" in
  overview) shift; cmd_overview "$@" ;;
  disks) shift; cmd_disks "$@" ;;
  vault) shift; cmd_vault "$@" ;;
  scrubs) shift; cmd_scrubs "$@" ;;
  repos) shift; cmd_repos "$@" ;;
  keys) shift; cmd_keys "$@" ;;
  snapshots | snaps) shift; cmd_snapshots "$@" ;;
  tools) shift; cmd_tools "$@" ;;
  smart) shift; cmd_smart "$@" ;;
  collect) shift; cmd_collect "$@" ;;
  browse) shift; cmd_browse "$@" ;;
  ls) shift; cmd_ls "$@" ;;
  mountpath) shift; cmd_mountpath "$@" ;;
  restore) shift; cmd_restore "$@" ;;
  restore-test) shift; cmd_restore_test "$@" ;;
  restore-tests) shift; cmd_restore_tests "$@" ;;
  backup) shift; cmd_backup "$@" ;;
  verify) shift; cmd_verify "$@" ;;
  scrub) shift; cmd_scrub "$@" ;;
  selftest) shift; cmd_selftest "$@" ;;
  unlock) shift; cmd_unlock "$@" ;;
  lock) shift; cmd_lock "$@" ;;
  gui) shift; cmd_gui "$@" ;;
  barstate) shift; cmd_barstate "$@" ;;
  -h | --help | help | "") usage ;;
  *) usage; die "unknown command: $1" ;;
esac
