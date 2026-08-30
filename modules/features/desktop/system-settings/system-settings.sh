# system-settings.sh - the aggregate face over the domain CLIs. This file computes no
# domain policy: each section below maps one CLI's own bar state into the shared phase
# vocabulary (ok / warn / bad / off) and the roll-up takes the worst. The domain CLIs
# (security-manager, disk-manager, nixos-manager, device-manager, wslayout) resolve from
# the ambient PATH on purpose: each is installed by its own feature, and a missing or
# silent one renders as "off" with a reason, never as a guess (never a false green).

die() {
  printf 'system-settings: %s\n' "$*" >&2
  exit 1
}

# ---------------------------------------------------------------- sections
# Each prints exactly one {phase, summary} object and is independently failsafe.

section_security() {
  # Pipeline states are intents, not health: attention/expedite need a human now (bad),
  # ready is a reviewed update waiting on a decision (warn), aging and idle are the
  # expected quiet states (ok).
  local raw out
  raw="$(security-manager status --json 2>/dev/null || true)"
  out="$(jq -c '
        {phase: (if .state == "expedite" or .state == "attention" then "bad"
                 elif .state == "ready" then "warn"
                 elif .state == "aging" or .state == "idle" then "ok"
                 else "off" end),
         summary: ("update pipeline " + (.state // "unknown")
           + (if (.firmware // 0) > 0
              then " · " + ((.firmware | tostring)) + " firmware pending" else "" end))}
      ' <<<"$raw" 2>/dev/null || true)"
  if [ -z "$out" ]; then
    out='{"phase":"off","summary":"security-manager did not answer"}'
  fi
  printf '%s' "$out"
}

section_storage() {
  # disk-manager already speaks this phase vocabulary; pass its verdict through.
  local raw out
  raw="$(disk-manager barstate --json 2>/dev/null || true)"
  out="$(jq -c '
        {phase: (if .state == "ok" or .state == "warn" or .state == "bad" then .state
                 else "off" end),
         summary: (((.disks // 0) | tostring) + " disks · vault "
           + (if (.vault // "") == "" then "?" else .vault end)
           + (if ((.failing // []) | length) > 0
              then " · FAILING: " + (.failing | join(", ")) else "" end)
           + (if .reason then " · " + .reason else "" end))}
      ' <<<"$raw" 2>/dev/null || true)"
  if [ -z "$out" ]; then
    out='{"phase":"off","summary":"disk-manager did not answer"}'
  fi
  printf '%s' "$out"
}

section_nixos() {
  # One tab-separated line: running, then total/current/booted/missing/prunable/free%.
  # The grading mirrors the retired bar capsule: a missing rollback target or a nearly
  # full /nix is failing now (bad); a pending reboot wants a decision eventually (warn).
  local raw out
  raw="$(nixos-manager barstate 2>/dev/null || true)"
  out="$(awk -F'\t' '
    NF >= 7 {
      total = $2; current = $3; booted = $4; missing = $5; pct = $7
      phase = "ok"
      note = "generation " current " · " total " on the system"
      if (booted > 0 && current != booted) { phase = "warn"; note = note " · reboot pending" }
      if (missing > 0) { phase = "bad"; note = note " · " missing " missing from the store" }
      if (pct >= 0 && pct < 10) { phase = "bad"; note = note " · /nix " pct "% free" }
      printf "{\"phase\":\"%s\",\"summary\":\"%s\"}", phase, note
    }' <<<"$raw")"
  if [ -z "$out" ]; then
    out='{"phase":"off","summary":"nixos-manager did not answer"}'
  fi
  printf '%s' "$out"
}

section_devices() {
  local raw out
  raw="$(device-manager barstate --json 2>/dev/null || true)"
  out="$(jq -c '
        {phase: (if .phase == "bad" then "bad"
                 elif .phase == "attention" then "warn"
                 elif .phase == "streaming" or .phase == "idle" then "ok"
                 else "off" end),
         summary: (((.count // 0) | tostring) + " outputs"
           + (if .sessionActive then " · streaming" else "" end)
           + (if ((.unknown // []) | length) > 0
              then " · unknown: " + (.unknown | join(", ")) else "" end)
           + (if ((.fallback // []) | length) > 0
              then " · fallback: " + (.fallback | join(", ")) else "" end))}
      ' <<<"$raw" 2>/dev/null || true)"
  if [ -z "$out" ]; then
    out='{"phase":"off","summary":"device-manager did not answer"}'
  fi
  printf '%s' "$out"
}

section_workspaces() {
  # One tab-separated line: running, then desktops/lanes/windows/parked/sets/recovery/display.
  # A short line means niri is not answering IPC, which is "off" here: the window's own
  # Store grades a dead event stream, this roll-up only reports that nothing was read.
  local raw out
  raw="$(wslayout barstate 2>/dev/null || true)"
  # House terminology: the model's "desktops" are workspaces on this desktop, and
  # niri workspaces are lanes. The section's own pages speak that language; the
  # rollup must not contradict them.
  out="$(awk -F'\t' '
    function s(n) { return n == 1 ? "" : "s" }
    NF >= 8 {
      printf "{\"phase\":\"ok\",\"summary\":\"%s workspace%s · %s lane%s · %s window%s\"}", \
        $2, s($2), $3, s($3), $4, s($4)
    }' <<<"$raw")"
  if [ -z "$out" ]; then
    out='{"phase":"off","summary":"wslayout (niri) did not answer"}'
  fi
  printf '%s' "$out"
}

# ---------------------------------------------------------------- barstate

# One small object for the gear capsule and the Overview page. Rank for the roll-up:
# bad > warn > off > ok, so a section with no data can never read healthy.
cmd_barstate() {
  local sec sto nix dev wsp out
  sec="$(section_security)"
  sto="$(section_storage)"
  nix="$(section_nixos)"
  dev="$(section_devices)"
  wsp="$(section_workspaces)"
  out="$(jq -cn \
    --argjson security "$sec" --argjson storage "$sto" --argjson nixos "$nix" \
    --argjson devices "$dev" --argjson workspaces "$wsp" '
      def rank: {bad: 3, warn: 2, off: 1, ok: 0}[.phase // "off"] // 1;
      {sections: {security: $security, storage: $storage, nixos: $nixos,
                  devices: $devices, workspaces: $workspaces}}
      | .state = ([.sections[] | rank] | max
          | if . == 3 then "bad" elif . == 2 then "warn"
            elif . == 1 then "off" else "ok" end)
      | .generated = (now | floor)')"
  case "${1:-}" in
    --json) printf '%s\n' "$out" ;;
    *) jq . <<<"$out" ;;
  esac
}

# ---------------------------------------------------------------- gui

# Idempotent: an already-registered instance is raised, never doubled. The optional
# section argument lands on a page through the window's IPC nav handler; on a cold
# launch the handler needs a moment to register, hence the bounded retry.
cmd_gui() {
  command -v qs >/dev/null 2>&1 || die "quickshell (qs) not on PATH; is this feature switched in?"
  local target="${1:-}"
  case "$target" in
    "" | *:* | overview) ;;
    security | storage | nixos | devices) target="$target:overview" ;;
    workspaces) target="workspaces:layouts" ;;
    *) die "unknown section: $target" ;;
  esac
  # `qs ipc` exits 0 even with no running instance, so success is judged by the
  # handler's printed reply ("ok"), never by the exit code. "unknown" means the key
  # failed the handler's validation: terminal, warn and stop retrying.
  local reply
  if qs -c system-settings list 2>/dev/null | grep -q 'Process ID:'; then
    local id=""
    if command -v niri >/dev/null 2>&1; then
      id=$(niri msg --json windows 2>/dev/null \
        | jq -r 'first(.[] | select(.app_id == "org.quickshell" and .title == "System Settings") | .id) // empty' 2>/dev/null || true)
    fi
    if [ -n "$id" ]; then
      niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
    fi
    if [ -n "$target" ]; then
      reply=$(qs -c system-settings ipc call nav open "$target" 2>/dev/null || true)
      if [ "$reply" != "ok" ]; then
        echo "system-settings: window did not accept '$target' (reply: ${reply:-none})" >&2
      fi
    fi
    echo "system-settings: already open (raised)"
    return 0
  fi
  # No output redirect: if shell.qml dies on launch, quickshell's own error text is
  # the only diagnostic there is.
  qs -c system-settings -d || die "quickshell failed to launch"
  if [ -n "$target" ]; then
    for _ in $(seq 1 20); do
      reply=$(qs -c system-settings ipc call nav open "$target" 2>/dev/null || true)
      if [ "$reply" = "ok" ]; then
        return 0
      fi
      if [ "$reply" = "unknown" ]; then
        echo "system-settings: window did not accept '$target'" >&2
        return 0
      fi
      sleep 0.3
    done
    echo "system-settings: window never answered the '$target' navigation" >&2
  fi
}
