# Airlock suite surface: whole-posture collectors behind `airlock overview`, `airlock
# events`, `airlock config`, and `airlock gui` (the console's data plane; the console
# window itself is plugin-adjacent QML in console/, launched by cmd_gui). Composed by
# airlock.nix between airlock.sh (whose cfg()/die()/g()/branch_json() helpers these
# functions call at runtime) and main.sh (dispatch).
#
# Design rules, deliberate:
#   - Read-only, except `config set` (the one curated write path, gated like apply).
#   - Every collector DEGRADES per surface: a missing daemon, an unreadable log, or a
#     scaffolded-off feature becomes a JSON field saying exactly that, never a dead
#     overview. The GUI renders "unavailable", not a spinner of lies.
#   - `overview` stays fast (single systemctl/property reads, one bounded 24h journal
#     count, no network, no fwupdmgr): it feeds a refresh timer. Heavy scans live in
#     `events`, which is on-demand and capped.
#   - Declared truth comes from /etc/airlock/config.json (the .suite section airlock.nix
#     renders from the my.security.* options); live truth comes from systemd and the
#     logs. The GUI shows both; disagreement is itself a finding.

# ------------------------------------------------------------ suite helpers ----------

# unit_json <unit> <system|user>: one systemd unit's load/active state as JSON.
# LoadState distinguishes "not-found" (feature scaffolded off; its units were never
# generated) from a real unit that is inactive or failed.
unit_json() {
  local unit="$1" scope="$2" args=()
  [ "$scope" = user ] && args=(--user)
  local active load
  active="$(systemctl "${args[@]}" show -p ActiveState --value "$unit" 2>/dev/null || echo unknown)"
  load="$(systemctl "${args[@]}" show -p LoadState --value "$unit" 2>/dev/null || echo unknown)"
  jq -n --arg u "$unit" --arg sc "$scope" --arg a "$active" --arg l "$load" \
    '{unit:$u, scope:$sc, active:$a, load:$l}'
}

# timer_json <timer-unit> <system|user>: last/next fire times (systemd's formatted
# strings, shown verbatim) plus the paired service's last Result. The journal is NOT
# persistent across boots on this host, so timer/service properties are the one
# reliable "when did this last run, did it fail" source.
timer_json() {
  local unit="$1" scope="$2" args=()
  [ "$scope" = user ] && args=(--user)
  local last next active result svc
  svc="${unit%.timer}.service"
  last="$(systemctl "${args[@]}" show -p LastTriggerUSec --value "$unit" 2>/dev/null || true)"
  next="$(systemctl "${args[@]}" show -p NextElapseUSecRealtime --value "$unit" 2>/dev/null || true)"
  active="$(systemctl "${args[@]}" show -p ActiveState --value "$unit" 2>/dev/null || true)"
  result="$(systemctl "${args[@]}" show -p Result --value "$svc" 2>/dev/null || true)"
  jq -n --arg u "$unit" --arg sc "$scope" --arg l "$last" --arg n "$next" \
    --arg a "$active" --arg r "$result" \
    '{unit:$u, scope:$sc, last:$l, next:$n, active:$a, result:$r}'
}

# --------------------------------------------------------- overview collectors -------
# Each col_* prints exactly one JSON object and never exits non-zero.

col_services() {
  jq -s '.' <<EOF
$(unit_json opensnitchd system)
$(unit_json usbguard system)
$(unit_json auditd system)
$(unit_json osqueryd system)
$(unit_json fwupd system)
$(unit_json opensnitch-ui user)
$(unit_json noctalia-shell user)
EOF
}

col_timers() {
  jq -s '.' <<EOF
$(timer_json airlock-pull.timer user)
$(timer_json nix-store-verify.timer system)
$(timer_json dotfile-drift-check.timer user)
$(timer_json fwupd-refresh.timer system)
EOF
}

# USB: declared mode + the daemon's live device table (IPCAllowedUsers lets this user
# query without sudo). Line shape: `13: allow id 1d6b:0002 serial "..." name "..."
# hash "..." parent-hash "..." via-port "usb1" with-interface ... with-connect-type ""`.
col_usb() {
  local mode devices
  mode="$(cfg '.suite.usbguardMode' 'unknown')"
  devices="$(timeout 10 usbguard list-devices 2>/dev/null |
    jq -R -s '[ split("\n")[] | select(length > 0)
      | (capture("^(?<num>[0-9]+): (?<target>\\S+) id (?<id>\\S+) serial \"(?<serial>[^\"]*)\" name \"(?<name>[^\"]*)\"(?:.* via-port \"(?<port>[^\"]*)\")?")? // empty) ]' ||
    echo '[]')"
  jq -n --arg m "$mode" --argjson d "${devices:-[]}" \
    '{mode:$m, devices:$d, blocked:[$d[] | select(.target=="block")]}'
}

# Network: declared mode plus a bounded 24h count of unmatched-connection log lines.
# In log-only mode with no UI attached, each unmatched outbound connection logs one
# "Error while asking for rule" line, so the count reads as "outbound events the last
# day". With the UI attached (prompt mode) those lines stop; 0 then means "the UI is
# answering", not "no traffic". The GUI caption says which.
col_network() {
  local mode daemon ui count
  mode="$(cfg '.suite.opensnitchMode' 'unknown')"
  daemon="$(systemctl show -p ActiveState --value opensnitchd 2>/dev/null || echo unknown)"
  ui="$(systemctl --user show -p ActiveState --value opensnitch-ui 2>/dev/null || echo unknown)"
  count="$(journalctl -u opensnitchd --since '-24h' -o cat --no-pager 2>/dev/null |
    grep -c 'asking for rule' || true)"
  jq -n --arg m "$mode" --arg d "$daemon" --arg u "$ui" --argjson c "${count:-0}" \
    '{mode:$m, daemon:$d, ui:$u, events_24h:$c}'
}

# Audit: LAUREL's enriched JSON log. Readability is declarative (auditd.nix grants the
# operator user an ACL); before that switch lands, or on a misconfigured box, this
# degrades to readable:false and the GUI says so instead of guessing.
col_audit() {
  local f=/var/log/laurel/audit.log enabled size mtime readable=false last=""
  enabled="$(cfg '.suite.laurelEnabled' 'false')"
  size="$(stat -c %s "$f" 2>/dev/null || echo 0)"
  mtime="$(stat -c %Y "$f" 2>/dev/null || echo 0)"
  if [ -r "$f" ]; then
    readable=true
    last="$(tail -c 8000 "$f" 2>/dev/null | tail -n 1 |
      jq -r '.ID // "" | split(":")[0] | split(".")[0]' 2>/dev/null || true)"
  fi
  jq -n --argjson e "$enabled" --argjson s "$size" --argjson mt "$mtime" \
    --argjson r "$readable" --arg last "${last:-}" \
    '{enabled:$e, log_bytes:$s, log_mtime:$mt, readable:$r,
      last_event: (if $last == "" then null else ($last|tonumber) end)}'
}

# Persistence: the KnockKnock split (declared vs undeclared counts, parsed from
# persistence-report's own summary lines so there is exactly one classifier) plus the
# two BlockBlock path-watch units.
col_persistence() {
  local dec="null" undec="null" out=""
  if command -v persistence-report >/dev/null 2>&1; then
    out="$(timeout 20 persistence-report 2>/dev/null || true)"
    dec="$(sed -n 's/^DECLARED.*: \([0-9]*\)$/\1/p' <<<"$out" | head -1)"
    undec="$(sed -n 's/^UNDECLARED.*: \([0-9]*\)$/\1/p' <<<"$out" | head -1)"
    [ -n "$dec" ] || dec=null
    [ -n "$undec" ] || undec=null
  fi
  jq -n --argjson d "$dec" --argjson u "$undec" \
    --argjson wa "$(unit_json persist-autostart.path user)" \
    --argjson wb "$(unit_json persist-local-bin.path user)" \
    '{declared:$d, undeclared:$u, watches:[$wa,$wb]}'
}

# Integrity: the two tripwire timers ride col_timers; this adds the live checks that
# the hardened state actually holds: kernel params on the running cmdline (they only
# apply at boot, so this is the "did the reboot happen" truth) and three spot-check
# sysctls. The param list mirrors hardening.nix boot.kernelParams; keep in sync.
col_integrity() {
  local params=(slab_nomerge "page_alloc.shuffle=1" "randomize_kstack_offset=on" "vsyscall=none" "debugfs=off" "init_on_alloc=1")
  local missing=() p
  for p in "${params[@]}"; do
    grep -qw -- "$p" /proc/cmdline 2>/dev/null || missing+=("$p")
  done
  local ptrace bpf dmesg
  ptrace="$(sysctl -n kernel.yama.ptrace_scope 2>/dev/null || echo -1)"
  bpf="$(sysctl -n kernel.unprivileged_bpf_disabled 2>/dev/null || echo -1)"
  dmesg="$(sysctl -n kernel.dmesg_restrict 2>/dev/null || echo -1)"
  local missing_json
  missing_json="$(printf '%s\n' "${missing[@]:-}" | sed '/^$/d' | jq -R . | jq -sc .)"
  jq -n --argjson e "$(cfg '.suite.hardeningEnabled' 'false')" \
    --argjson m "$missing_json" \
    --argjson pt "$ptrace" --argjson bp "$bpf" --argjson dm "$dmesg" \
    --argjson sv "$(unit_json nix-store-verify.service system)" \
    --argjson dd "$(unit_json dotfile-drift-check.service user)" \
    '{hardening_enabled:$e, cmdline_missing:$m,
      sysctl:{ptrace_scope:$pt, unprivileged_bpf_disabled:$bp, dmesg_restrict:$dm},
      store_verify:$sv, dotfile_drift:$dd}'
}

col_privacy() {
  if command -v privacy-status >/dev/null 2>&1; then
    timeout 5 privacy-status 2>/dev/null || jq -n '{unavailable:true}'
  else
    jq -n '{unavailable:true}'
  fi
}

# Secrets + backups: the adjacent layer (sops backbone live; restic/rclone scaffolded
# until B2 credentials land, which reads as load:"not-found" here, honest by design).
col_secrets() {
  local keyfile mounted=false present=false
  keyfile="$(cfg '.suite.ageKeyFile' "$HOME/.config/sops/age/keys.txt")"
  [ -f "$keyfile" ] && present=true
  [ -d /run/secrets ] && mounted=true
  jq -n --argjson e "$(cfg '.suite.sopsEnabled' 'false')" \
    --argjson k "$present" --argjson m "$mounted" \
    '{sops_enabled:$e, age_key_present:$k, secrets_mounted:$m}'
}

col_backups() {
  jq -n \
    --argjson docs "$(timer_json restic-backups-documents.timer system)" \
    --argjson home "$(timer_json restic-backups-home.timer system)" \
    --argjson backrest "$(unit_json backrest.socket system)" \
    --argjson rclone "$(unit_json rclone-media.service user)" \
    '{restic:[$docs,$home], backrest:$backrest, rclone_media:$rclone}'
}

col_firmware() {
  local latest="" pending=0 j=""
  latest="$(latest_candidate)"
  if [ -n "$latest" ]; then
    j="$(branch_json "$latest")"
    [ -n "$j" ] && pending="$(jq -r '.firmware_pending // 0' <<<"$j")"
  fi
  jq -n --argjson p "${pending:-0}" \
    --arg d "$(systemctl show -p ActiveState --value fwupd 2>/dev/null || echo unknown)" \
    '{pending:$p, daemon:$d}'
}

# ---------------------------------------------------------------- overview -----------

cmd_overview() {
  local as_json=false
  [ "${1:-}" = "--json" ] && as_json=true
  ensure_repo

  local pipeline
  pipeline="$(cmd_status --json 2>/dev/null || echo '{}')"

  local snapshot
  snapshot="$(jq -n \
    --argjson generated_at "$(date +%s)" \
    --argjson pipeline "$pipeline" \
    --argjson services "$(col_services)" \
    --argjson timers "$(col_timers)" \
    --argjson usb "$(col_usb)" \
    --argjson network "$(col_network)" \
    --argjson audit "$(col_audit)" \
    --argjson persistence "$(col_persistence)" \
    --argjson integrity "$(col_integrity)" \
    --argjson privacy "$(col_privacy)" \
    --argjson secrets "$(col_secrets)" \
    --argjson backups "$(col_backups)" \
    --argjson firmware "$(col_firmware)" \
    '{generated_at:$generated_at, pipeline:$pipeline, services:$services,
      timers:$timers, usb:$usb, network:$network, audit:$audit,
      persistence:$persistence, integrity:$integrity, privacy:$privacy,
      secrets:$secrets, backups:$backups, firmware:$firmware}')"

  if $as_json; then
    printf '%s\n' "$snapshot"
    return 0
  fi

  # Terminal rendering: the same snapshot, one line per surface, worst news first.
  jq -r '
    def state(u): u.active + (if u.load == "not-found" then " (absent)" else "" end);
    "airlock overview",
    "  pipeline:    " + .pipeline.state + " (" + (.pipeline.candidates|length|tostring) + " candidate(s))",
    "  services:    " + ([.services[] | .unit + "=" + state(.)] | join("  ")),
    "  usb:         mode=" + .usb.mode + "  devices=" + (.usb.devices|length|tostring) + "  blocked=" + (.usb.blocked|length|tostring),
    "  network:     mode=" + .network.mode + "  events_24h=" + (.network.events_24h|tostring),
    "  audit:       enabled=" + (.audit.enabled|tostring) + "  readable=" + (.audit.readable|tostring) + "  log=" + (.audit.log_bytes|tostring) + "B",
    "  persistence: declared=" + (.persistence.declared|tostring) + "  undeclared=" + (.persistence.undeclared|tostring),
    "  integrity:   cmdline_missing=" + (.integrity.cmdline_missing|length|tostring) + "  store_verify=" + .integrity.store_verify.active + "/" + (.integrity.store_verify.load // "?"),
    "  privacy:     mic=" + (.privacy.mic.active | if . == null then "?" else tostring end) + "  cam=" + (.privacy.cam.active | if . == null then "?" else tostring end),
    "  secrets:     sops=" + (.secrets.sops_enabled|tostring) + "  key=" + (.secrets.age_key_present|tostring) + "  mounted=" + (.secrets.secrets_mounted|tostring),
    "  firmware:    pending=" + (.firmware.pending|tostring)
  ' <<<"$snapshot"
}

# ---------------------------------------------------------------- events -------------

# Recent security records, merged and time-sorted: USB device arrivals (and blocks),
# outbound connections OpenSnitch had no rule for, persistence-alert firings, integrity
# failures, and audit-flagged persistence/module events from LAUREL. Journal scans are
# bounded by --days; LAUREL by a 2 MB tail. Capped at 300 rows, newest first.
cmd_events() {
  local as_json=false days=7 a
  for a in "$@"; do
    case "$a" in
      --json) as_json=true ;;
      --days) ;; # value handled below
      [0-9]*) days="$a" ;;
      *) die "events: unknown argument $a" ;;
    esac
  done

  local scratch
  scratch="$(mktemp -d)"
  trap 'rm -rf "$scratch"' RETURN

  # journald exports MESSAGE as a byte ARRAY (not a string) whenever the line carries
  # ANSI color codes, which OpenSnitch's logger always does; msg() normalizes both
  # shapes to a plain string and strips the escapes. Shared by every journal scan here.
  local jq_msg='def msg: (.MESSAGE | if type == "array" then implode else . end) | gsub("\\u001b\\[[0-9;]*m"; "");'

  # USB arrivals. severity=critical when the daemon blocked the device: in block modes
  # that is the BadUSB alarm actually firing.
  journalctl -u usbguard -o json --since "-${days}d" --no-pager 2>/dev/null |
    jq -c "$jq_msg"'
      select(msg | test("type=.Device\\.Insert")) |
      msg as $m |
      {ts: ((.__REALTIME_TIMESTAMP|tonumber)/1000000|floor),
       source: "usb",
       severity: (if ($m|test("target.new=.block")) then "critical" else "info" end),
       text: ("USB inserted: "
              + (($m|capture("name \"(?<n>[^\"]*)\"")? // {n:"?"}).n)
              + " [" + (($m|capture(" id (?<i>[0-9a-f]{4}:[0-9a-f]{4})")? // {i:"?"}).i) + "]"
              + (if ($m|test("target.new=.block")) then " BLOCKED" else " allowed" end))}
    ' >"$scratch/usb.jsonl" 2>/dev/null || true

  # Outbound connections without a rule (log-only mode's event stream; see col_network
  # for why this goes quiet in prompt mode).
  journalctl -u opensnitchd -o json --since "-${days}d" --no-pager 2>/dev/null |
    jq -c "$jq_msg"'
      select(msg | test("Error while asking for rule")) |
      msg as $m |
      {ts: ((.__REALTIME_TIMESTAMP|tonumber)/1000000|floor),
       source: "network",
       severity: "info",
       text: (($m|capture(" - (?<b>/[^ ]+) \\((?<p>[0-9]+)\\) -> (?<d>[^ ]+) \\(proto:(?<pr>[^ )]+)")? // null) as $c |
              if $c then "outbound: " + ($c.b|split("/")|last) + " -> " + $c.d + " (" + $c.pr + ")"
              else "outbound connection (unparsed)" end)}
    ' >"$scratch/net.jsonl" 2>/dev/null || true

  # Persistence alerts: each Finished record of the notify oneshot is one firing of a
  # BlockBlock path watch.
  journalctl --user -u persist-autostart.service -u persist-local-bin.service \
    -o json --since "-${days}d" --no-pager 2>/dev/null |
    jq -c "$jq_msg"'
      select(msg | test("^Finished")) |
      {ts: ((.__REALTIME_TIMESTAMP|tonumber)/1000000|floor),
       source: "persistence",
       severity: "critical",
       text: ("persistence alert: " + ((.USER_UNIT // .UNIT // "?")|sub("\\.service$";"")))}
    ' >"$scratch/persist.jsonl" 2>/dev/null || true

  # Integrity: error-priority lines from the two tripwires (a failed store verify or a
  # dotfile drift finding is exactly what must never scroll away unseen).
  journalctl -u nix-store-verify -p err -o json --since "-${days}d" --no-pager 2>/dev/null |
    jq -c "$jq_msg"'{ts: ((.__REALTIME_TIMESTAMP|tonumber)/1000000|floor), source:"integrity",
            severity:"critical", text:("store-verify: " + msg)}' \
      >"$scratch/integ.jsonl" 2>/dev/null || true
  journalctl --user -u dotfile-drift-check -p err -o json --since "-${days}d" --no-pager 2>/dev/null |
    jq -c "$jq_msg"'{ts: ((.__REALTIME_TIMESTAMP|tonumber)/1000000|floor), source:"integrity",
            severity:"critical", text:("dotfile-drift: " + msg)}' \
      >>"$scratch/integ.jsonl" 2>/dev/null || true

  # LAUREL: audit-flagged writes to persistence surfaces and kernel module loads (the
  # exec firehose is deliberately excluded; that is forensics, not a feed). Requires
  # the declarative read ACL from auditd.nix.
  local lf=/var/log/laurel/audit.log cutoff
  cutoff="$(( $(date +%s) - days * 86400 ))"
  if [ -r "$lf" ]; then
    # Byte-capped tail starts mid-line; the truncated first record would abort jq's
    # whole stream, so drop it (one event of slack, bounded memory).
    tail -c 2000000 "$lf" 2>/dev/null | tail -n +2 |
      jq -c --argjson cutoff "$cutoff" '
        (try (.SYSCALL.key | if type=="array" then .[0] else . end) catch null) as $k |
        select($k == "persist" or $k == "modules") |
        ((.ID // "0.0:0") | split(":")[0] | split(".")[0] | tonumber) as $ts |
        select($ts >= $cutoff) |
        {ts: $ts, source: "audit", severity: "critical",
         text: ("audit " + $k + ": "
                + ((.SYSCALL.exe // .SYSCALL.comm // "?") | tostring)
                + ((.PATH? // [] | map(.name) | first) as $p | if $p then " -> " + $p else "" end))}
      ' >"$scratch/audit.jsonl" 2>/dev/null || true
  fi

  local merged
  merged="$(cat "$scratch"/*.jsonl 2>/dev/null | jq -s 'sort_by(-.ts) | .[0:300]' || echo '[]')"

  if $as_json; then
    printf '%s\n' "$merged"
    return 0
  fi
  if [ "$(jq 'length' <<<"$merged")" = 0 ]; then
    echo "airlock: no security events in the last ${days}d (journal is volatile; this covers the current boot)"
    return 0
  fi
  jq -r '.[] | [(.ts|strflocaltime("%m-%d %H:%M")), .source, .severity, .text] | @tsv' <<<"$merged" |
    while IFS=$'\t' read -r ts src sev text; do
      printf '%-12s %-12s %-9s %s\n' "$ts" "$src" "$sev" "$text"
    done
}

# ---------------------------------------------------------------- config -------------

# The curated toggle set: the ONLY settings the suite will edit on your behalf, each a
# single declarative line in the host config. Everything else stays a deliberate edit
# in the repo. `set` is gated like apply: show the diff, confirm on a tty, switch,
# commit, push. key -> "attr|anchor|kind|allowed..." (anchor = the enable line the
# attr line is inserted after when not yet present).
CONFIG_KEYS='
opensnitch.mode|my.security.opensnitch.mode|my.security.opensnitch.enable|enum|prompt|log-only
usbguard.mode|my.security.usbguard.mode|my.security.usbguard.enable|enum|observe|block-soak|block
quarantine.trustedDays|my.security.airlock.quarantine.trustedDays|my.security.airlock.enable|uint
'

config_row() {
  grep -F "$1|" <<<"$CONFIG_KEYS" | head -1
}

# The host file the toggles live in, repo-relative (single-host repo today; becomes a
# config key the day a second host exists).
HOSTS_REL="modules/hosts/nixos.nix"

declared_value() {
  # declared_value <attr>: the value literal on the attr's line in the host file, or
  # empty when unset (module default applies).
  sed -n "s/^[[:space:]]*${1//./\\.} = \([^;]*\);.*/\1/p" "$REPO/$HOSTS_REL" | head -1
}

cmd_config() {
  local sub="${1:-get}"
  shift || true
  case "$sub" in
    get)
      ensure_repo
      local rows="[]" key attr
      while IFS='|' read -r key attr _; do
        [ -n "$key" ] || continue
        rows="$(jq -c --arg k "$key" --arg d "$(declared_value "$attr")" \
          '. + [{key:$k, declared:(if $d == "" then null else ($d|gsub("\"";"")) end)}]' <<<"$rows")"
      done <<<"$(sed '/^$/d' <<<"$CONFIG_KEYS")"
      # Active values come from the rendered suite config: what the RUNNING system
      # believes, vs the repo's declared line (null = module default).
      jq -n --argjson rows "$rows" \
        --arg osm "$(cfg '.suite.opensnitchMode' '')" \
        --arg ubm "$(cfg '.suite.usbguardMode' '')" \
        --arg td "$(cfg '.suite.trustedDays' '')" \
        '{keys: [ $rows[]
          | .active = (if .key == "opensnitch.mode" then $osm
                       elif .key == "usbguard.mode" then $ubm
                       else $td end)
          | .active = (if .active == "" then null else .active end) ]}'
      ;;
    set)
      local key="${1:-}" val="${2:-}" yes=false
      [ "${3:-}" = "--yes" ] && yes=true
      [ -n "$key" ] && [ -n "$val" ] || die "usage: airlock config set <key> <value>"
      ensure_repo
      local row attr anchor kind
      row="$(config_row "$key")"
      [ -n "$row" ] || die "config: unknown key '$key' (see airlock --help for the curated set)"
      attr="$(cut -d'|' -f2 <<<"$row")"
      anchor="$(cut -d'|' -f3 <<<"$row")"
      kind="$(cut -d'|' -f4 <<<"$row")"

      # Validate the value against the key's contract before touching anything.
      local lit
      if [ "$kind" = enum ]; then
        cut -d'|' -f5- <<<"$row" | tr '|' '\n' | grep -qx -- "$val" ||
          die "config: '$val' is not a valid $key (allowed: $(cut -d'|' -f5- <<<"$row" | tr '|' ', '))"
        lit="\"$val\""
      else
        [[ "$val" =~ ^[0-9]+$ ]] || die "config: $key takes a non-negative integer"
        lit="$val"
      fi

      # The one file this command may write. Refuse when it already has local edits:
      # this repo hosts concurrent sessions, and the commit below must contain exactly
      # this change.
      local f="$REPO/$HOSTS_REL"
      [ -f "$f" ] || die "config: $HOSTS_REL not found"
      if ! { git -C "$REPO" diff --quiet -- "$HOSTS_REL" && git -C "$REPO" diff --cached --quiet -- "$HOSTS_REL"; }; then
        die "config: $HOSTS_REL has uncommitted changes; commit or revert them first"
      fi

      local cur
      cur="$(declared_value "$attr")"
      if [ "$cur" = "$lit" ]; then
        echo "airlock: $key already set to $val"
        return 0
      fi
      if grep -q "^[[:space:]]*${attr//./\\.} = " "$f"; then
        sed -i "s|^\([[:space:]]*\)${attr//./\\.} = [^;]*;|\1${attr} = ${lit};|" "$f"
      else
        # First explicit set: land the line right after the feature's enable line,
        # matching its indentation.
        sed -i "/^\([[:space:]]*\)${anchor//./\\.} = /a\\        ${attr} = ${lit}; # set via airlock config" "$f"
      fi

      echo "airlock: declared change:"
      git -C "$REPO" --no-pager diff -- "$HOSTS_REL"
      if ! $yes; then
        local ok=""
        read -r -p "airlock: switch to this configuration? [y/N] " ok
        case "$ok" in y | Y | yes) ;; *)
          git -C "$REPO" checkout -- "$HOSTS_REL"
          die "aborted; edit reverted" ;;
        esac
      fi

      # Switch BEFORE committing: a broken eval must not land in history. The edit is
      # machine-generated and one line, so reverting on failure loses nothing.
      if ! sudo nixos-rebuild switch --flake "$REPO#$HOST"; then
        git -C "$REPO" checkout -- "$HOSTS_REL"
        die "switch failed; edit reverted (nothing committed)"
      fi
      git -C "$REPO" add -- "$HOSTS_REL"
      git -C "$REPO" commit -q -m "chore(airlock): set $key = $val" -- "$HOSTS_REL"
      if ! git -C "$REPO" push -q; then
        echo "airlock: WARNING: push failed; commit is local only" >&2
      fi
      echo "airlock: $key = $val is live"
      notify "Airlock" "$key set to $val"
      ;;
    *) die "usage: airlock config get | set <key> <value>" ;;
  esac
}

# ---------------------------------------------------------------- gui ----------------

# The console window (console/ beside this file, symlinked to
# ~/.config/quickshell/airlock-console by airlock.nix). qs resolves from the ambient
# PATH: the quickshell package rides the Home Manager side of the airlock module.
cmd_gui() {
  command -v qs >/dev/null 2>&1 ||
    die "quickshell (qs) not on PATH; is my.security.airlock wired and switched?"
  exec qs -c airlock-console
}
