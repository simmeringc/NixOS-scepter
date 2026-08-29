# main.sh - usage and dispatch. Concatenated last so every cmd_* is defined by the
# time the case runs.

usage() {
  cat <<'EOF'
system-settings - every settings and monitoring surface behind one window

  system-settings gui [section]       open the window (idempotent: raises an open one)
                                      section: overview, security, storage, nixos,
                                      devices, workspaces, or a full page key
  system-settings barstate [--json]   one small object for the gear capsule: the
                                      worst-of roll-up across the domain CLIs
EOF
}

case "${1:-}" in
  gui)
    shift
    cmd_gui "$@"
    ;;
  barstate)
    shift
    cmd_barstate "$@"
    ;;
  -h | --help | help | "")
    usage
    ;;
  *)
    usage >&2
    exit 64
    ;;
esac
