# Security Manager usage + dispatch. Last file in the update-pipeline.nix composition (after update-pipeline.sh,
# the update pipeline, and suite.sh, the whole-posture surface), so every cmd_* function
# is defined by the time the case below executes. New subcommands register here.

usage() {
  cat <<'EOF'
security-manager: the security suite (security/, both plans)

update pipeline (Part 2):
  security-manager pull [--notify]            candidate branch: update, build, scan, triage
  security-manager status [--json]            quarantine clocks and verdicts
  security-manager report [date]              the committed review (default: latest)
  security-manager apply [date] [--expedite] [--yes]
                                     merge gate: rescan, merge, switch (the only accept)
  security-manager rollback                   previous generation, with confirmation
  security-manager discard <date>             drop a candidate
  security-manager firmware-apply             the separate firmware door (fwupdmgr update)

suite (Part 1 + Part 2, the app's data plane):
  security-manager overview [--json]          whole-posture snapshot: pipeline, services, timers,
                                     USB, network, audit, persistence, integrity,
                                     privacy, secrets, backups
  security-manager events [--json] [--days N] recent security records from the journal + audit
  security-manager logs --since <date>        read the flight recorder across the live
                        [--until <date>]      window and the vault archive; --list shows
                        [--grep P] [--list]   which tier covers each day
                                     log (default: last 7 days)
  security-manager generations [--json]       system generations, newest first (rollback targets)
  security-manager config get                 active vs declared values of the curated toggles
  security-manager config set <key> <value> [--yes]
                                     edit the declared toggle in the host config, show
                                     the diff, confirm, commit, switch. Keys:
                                       opensnitch.mode        prompt | log-only
                                       usbguard.mode          observe | block-soak | block
                                       quarantine.trustedDays <days>
  security-manager gui                        open System Settings at the Security section
EOF
}

case "${1:-}" in
  pull) shift; cmd_pull "$@" ;;
  status) shift; cmd_status "$@" ;;
  report) shift; cmd_report "$@" ;;
  apply) shift; cmd_apply "$@" ;;
  rollback) shift; cmd_rollback "$@" ;;
  discard) shift; cmd_discard "$@" ;;
  firmware-apply) shift; cmd_firmware_apply "$@" ;;
  overview) shift; cmd_overview "$@" ;;
  events) shift; cmd_events "$@" ;;
  logs) shift; cmd_logs "$@" ;;
  generations) shift; cmd_generations "$@" ;;
  config) shift; cmd_config "$@" ;;
  gui) shift; cmd_gui "$@" ;;
  -h | --help | help | "") usage ;;
  *) usage; die "unknown command: $1" ;;
esac
