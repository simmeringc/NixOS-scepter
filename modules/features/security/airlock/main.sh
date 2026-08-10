# Airlock usage + dispatch. Last file in the airlock.nix composition (after airlock.sh,
# the update pipeline, and suite.sh, the whole-posture surface), so every cmd_* function
# is defined by the time the case below executes. New subcommands register here.

usage() {
  cat <<'EOF'
airlock: the security suite console (docs/security/, both plans)

update pipeline (Part 2):
  airlock pull [--notify]            candidate branch: update, build, scan, triage
  airlock status [--json]            quarantine clocks and verdicts
  airlock report [date]              the committed review (default: latest)
  airlock apply [date] [--expedite] [--yes]
                                     merge gate: rescan, merge, switch (the only accept)
  airlock rollback                   previous generation, with confirmation
  airlock discard <date>             drop a candidate
  airlock firmware-apply             the separate firmware door (fwupdmgr update)

suite (Part 1 + Part 2, the console's data plane):
  airlock overview [--json]          whole-posture snapshot: pipeline, services, timers,
                                     USB, network, audit, persistence, integrity,
                                     privacy, secrets, backups
  airlock events [--json] [--days N] recent security records from the journal + audit
                                     log (default: last 7 days)
  airlock generations [--json]       system generations, newest first (rollback targets)
  airlock config get                 active vs declared values of the curated toggles
  airlock config set <key> <value> [--yes]
                                     edit the declared toggle in the host config, show
                                     the diff, confirm, commit, switch. Keys:
                                       opensnitch.mode        prompt | log-only
                                       usbguard.mode          observe | block-soak | block
                                       quarantine.trustedDays <days>
  airlock gui                        open the Airlock console window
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
  generations) shift; cmd_generations "$@" ;;
  config) shift; cmd_config "$@" ;;
  gui) shift; cmd_gui "$@" ;;
  -h | --help | help | "") usage ;;
  *) usage; die "unknown command: $1" ;;
esac
