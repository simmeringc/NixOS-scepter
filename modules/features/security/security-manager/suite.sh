# Security Manager suite surface: whole-posture collectors behind `security-manager overview`, `security-manager
# events`, `security-manager config`, and `security-manager gui` (the app's data plane; the app
# window itself is QML in app/, launched by cmd_gui). Composed by update-pipeline.nix
# between security-manager.sh (whose cfg()/die()/g()/branch_json() helpers these call at
# runtime) and main.sh (dispatch).
#
# Design rules, deliberate:
#   - Read-only, except `config set` (the one curated write path, gated like apply).
#   - Every collector DEGRADES per surface: a missing daemon, an unreadable log, or a
#     scaffolded-off feature becomes a field saying exactly that, never a dead
#     overview. Each section is also FAILSAFE: it can never emit invalid JSON, because
#     one empty collector would otherwise take the whole snapshot down with it.
#   - CHEAP, because this is the observability tool for an execve flight recorder and
#     every process it spawns is a record that pushes real evidence out of the log
#     (auditd records failed execs too, so even a PATH miss costs a line). Measured
#     with strace 2026-08-09: the first cut cost 258 execve syscalls per `overview` and
#     was itself a top continuous noise source in /var/log/laurel. Now ~180 for the
#     full snapshot and ~35 for the fast tier the app actually polls. Hence: the
#     whole systemd surface in two batched `systemctl show` calls, config parsed in
#     one jq, /proc read with shell builtins (no cat/grep/sysctl forks), no
#     revalidation pass per section, and ONE jq assembling the snapshot.
#   - Tiered, so the app can poll the live surfaces hard and the slow ones rarely:
#     `--only <sections>` emits just those keys and the app merges them into what
#     it already has.
#
# Declared truth comes from /etc/security-manager/config.json (the .suite section update-pipeline.nix
# renders from the my.security.* options); live truth comes from systemd and the logs.
# The app shows both; disagreement is itself a finding.

# All sections, in render order. `--only` takes any comma-separated subset.
SUITE_SECTIONS="pipeline services timers usb network firewall audit persistence integrity privacy secrets backups firmware"

# The units the suite reports on, queried in ONE `systemctl show` per scope. Adding a
# surface means adding its units here, not adding another systemctl call.
# ydotoold is on this list for what it CAN do, not because it is suspect: it holds a
# virtual keyboard on /dev/uinput and types into whatever has focus, which is exactly
# the sort of capability the Services surface exists to keep visible. It is load-bearing
# for voxtype dictation, so it is expected to be active; the point is that a change in
# that state should be seen rather than discovered.
SUITE_SYS_UNITS="firewall.service opensnitchd.service usbguard.service auditd.service osqueryd.service fwupd.service ydotoold.service nix-store-verify.service nix-store-verify.timer fwupd-refresh.timer fwupd-refresh.service restic-backups-ssd1.timer restic-backups-ssd1.service restic-backups-hdd1.timer restic-backups-hdd1.service"
# A watched unit that does not exist reads exactly like a service that is down, which is
# the worst way for a monitor to be wrong. So this list is pruned when a service is
# removed, not left to report "not-found" forever (backrest-proxy.socket came off it
# when Backrest went).
SUITE_USER_UNITS="opensnitch-ui.service noctalia-shell.service security-manager-pull.timer security-manager-pull.service dotfile-drift-check.timer dotfile-drift-check.service persist-autostart.path persist-local-bin.path"

# Suite policy, read in one jq instead of one per value (cfg() forks a jq per call;
# these are read on every invocation). Separated by US (0x1f), NOT a tab: tab is IFS
# whitespace, so `read` would collapse runs of them and shift values past empty fields.
suite_load_config() {
  local line
  line="$(jq -r '
    [ (.suite.opensnitchMode // ""), (.suite.usbguardMode // ""),
      (.suite.hardeningEnabled // false | tostring),
      (.suite.laurelEnabled // false | tostring),
      (.suite.sopsEnabled // false | tostring),
      (.suite.ageKeyFile // ""), (.suite.trustedDays // "" | tostring) ] | join("\u001f")
  ' "$CONFIG_FILE" 2>/dev/null || true)"
  IFS=$'\x1f' read -r SUITE_OPENSNITCH SUITE_USBGUARD SUITE_HARDENING SUITE_LAUREL \
    SUITE_SOPS SUITE_AGEKEY SUITE_TRUSTED_DAYS <<<"$line"
  : "${SUITE_OPENSNITCH:=unknown}"
  : "${SUITE_USBGUARD:=unknown}"
  : "${SUITE_HARDENING:=false}"
  : "${SUITE_LAUREL:=false}"
  : "${SUITE_SOPS:=false}"
  : "${SUITE_AGEKEY:=$HOME/.config/sops/age/keys.txt}"
  : "${SUITE_TRUSTED_DAYS:=7}"
  # Where the privacy dot lives, for the indicator check in sec_privacy. Not from
  # CONFIG_FILE (nothing declares it), just an overridable default like the age key.
  : "${SUITE_NOCTALIA_PLUGINS:=$HOME/.config/noctalia/plugins.json}"
  : "${SUITE_PRIVACY_PLUGIN:=$HOME/.config/noctalia/plugins/sc-privacy-dot/Main.qml}"
}

# The whole systemd surface as one JSON object keyed by unit name:
#   {"auditd.service": {load, active, result, last, next, scope}, ...}
# Two `systemctl show` calls (system + user) and one jq. A unit that does not exist
# still answers, with load="not-found": the honest "this feature is scaffolded off"
# signal the app renders as absent.
suite_systemd_snapshot() {
  local props=(-p Id -p LoadState -p ActiveState -p Result -p LastTriggerUSec -p NextElapseUSecRealtime)
  {
    # No scope marker on the lines: `systemctl show` separates unit blocks with a BLANK
    # line, and appending anything to every line (even a tab) fills those blanks in, so
    # the split below would see one giant block and keep only the last unit. The two
    # unit lists share no names, so scope needs no tagging; the bare printf supplies
    # the blank line that separates the system run from the user run.
    # shellcheck disable=SC2086 # word splitting is the point: unit lists are plain names
    systemctl show "${props[@]}" $SUITE_SYS_UNITS 2>/dev/null
    printf '\n'
    # shellcheck disable=SC2086
    systemctl --user show "${props[@]}" $SUITE_USER_UNITS 2>/dev/null
  } | jq -R -s '
      [ splits("\n\n")
        | select(test("Id="))
        | [ splits("\n") | select(test("=")) as $l
            | ($l | index("=")) as $i
            | {(($l[0:$i])): ($l[$i+1:])} ] | add
      ]
      | INDEX(.Id)
      | map_values({
          load: (.LoadState // "unknown"),
          active: (.ActiveState // "unknown"),
          result: (.Result // ""),
          last: (.LastTriggerUSec // ""),
          next: (.NextElapseUSecRealtime // "")
        })' 2>/dev/null || printf '{}'
}

# ------------------------------------------------------------ section gatherers ------
# Each emits ONE JSON value on stdout and can never emit nothing (callers wrap with
# json_or). Unit state comes from $SYSD (the batched snapshot), never a fresh call.

# json_or <default>: pass stdin through if it is valid JSON, else the default. Used
# ONLY where the input comes from a foreign program (privacy-status, a usbguard table
# reshaped by jq): those can emit anything. The sec_* functions below are trusted to
# emit valid JSON or nothing at all, so the dispatch in cmd_overview does the cheaper
# empty-check instead of paying a cat + jq revalidation per section.
json_or() {
  local v
  v="$(cat)"
  if [ -n "$v" ] && jq -e . >/dev/null 2>&1 <<<"$v"; then
    printf '%s' "$v"
  else
    printf '%s' "$1"
  fi
}

sec_services() {
  jq -c --argjson s "$SYSD" '
    [ "opensnitchd.service","usbguard.service","auditd.service","osqueryd.service",
      "fwupd.service","ydotoold.service","opensnitch-ui.service","noctalia-shell.service" ]
    | map({unit: ., load: ($s[.].load // "unknown"), active: ($s[.].active // "unknown")})
  ' <<<'{}'
}

sec_timers() {
  jq -c --argjson s "$SYSD" '
    [ {unit:"security-manager-pull.timer", svc:"security-manager-pull.service"},
      {unit:"nix-store-verify.timer", svc:"nix-store-verify.service"},
      {unit:"dotfile-drift-check.timer", svc:"dotfile-drift-check.service"},
      {unit:"fwupd-refresh.timer", svc:"fwupd-refresh.service"} ]
    | map({ unit: .unit,
            load: ($s[.unit].load // "unknown"),
            active: ($s[.unit].active // "unknown"),
            last: ($s[.unit].last // ""),
            next: ($s[.unit].next // ""),
            result: ($s[.svc].result // "") })
  ' <<<'{}'
}

# USB: declared mode + the daemon's live device table (IPCAllowedUsers lets this user
# query without sudo). Line shape: `13: allow id 1d6b:0002 serial "..." name "..."
# hash "..." parent-hash "..." via-port "usb1" with-interface ... with-connect-type ""`.
sec_usb() {
  local devices
  devices="$(timeout 10 usbguard list-devices 2>/dev/null |
    jq -R -s '[ splits("\n") | select(length > 0)
      | (capture("^(?<num>[0-9]+): (?<target>\\S+) id (?<id>\\S+) serial \"(?<serial>[^\"]*)\" name \"(?<name>[^\"]*)\"(?:.* via-port \"(?<port>[^\"]*)\")?")? // empty) ]' 2>/dev/null |
    json_or '[]')"
  jq -c -n --arg m "$SUITE_USBGUARD" --argjson d "$devices" \
    '{mode:$m, devices:$d, blocked:[$d[] | select(.target=="block")]}'
}

# Network: declared mode plus a bounded 24h count of unmatched-connection log lines.
# In log-only mode with no UI attached, each unmatched outbound connection logs one
# "Error while asking for rule" line, so the count reads as "outbound events the last
# day". With the UI attached (prompt mode) those lines stop; 0 then means "the UI is
# answering", not "no traffic". The app's caption says which.
sec_network() {
  local count observe=false
  count="$(journalctl -u opensnitchd --since '-24h' -o cat --no-pager 2>/dev/null |
    grep -c 'asking for rule' || true)"
  # log-only declares a catch-all allow rule, so nothing is ever unmatched and the count
  # above is structurally zero rather than quiet. Say which, instead of reporting a 0 the
  # app would render as "no outbound traffic" (security/opensnitch.nix).
  [ "$SUITE_OPENSNITCH" = "log-only" ] && observe=true
  jq -c -n --arg m "$SUITE_OPENSNITCH" --argjson s "$SYSD" --argjson c "${count:-0}" \
    --argjson o "$observe" \
    '{mode:$m,
      daemon: ($s["opensnitchd.service"].active // "unknown"),
      ui: ($s["opensnitch-ui.service"].active // "unknown"),
      observe:$o,
      events_24h: (if $o then null else $c end)}'
}

# Firewall: the INBOUND half of the network surface. Declared openings come from
# .suite.firewall (rendered from networking.firewall at build); live truth is the
# listening-socket table. The interesting fields are the two derived ones:
#   reachable: an opening with something actually behind it: the real inbound surface
#   idle:      an opening with nothing listening: a hole doing no work
#   shielded:  a socket bound beyond loopback that no opening covers, so the firewall is
#               the only thing between it and the LAN
# `shielded` is about the LAN specifically. Trusted interfaces bypass the opening list
# entirely, so anything on the tailnet still reaches those ports; the app says so.
# One ss call, parsed in the same jq that assembles the section: this collector is on the
# slow tier, but the execve budget is the whole point of the file (see the header).
sec_firewall() {
  local declared listen
  declared="$(jq -c '.suite.firewall // {}' "$CONFIG_FILE" 2>/dev/null | json_or '{}')"
  # Local address column is field 5 for both tcp and udp rows; the port is whatever
  # follows the last colon, which keeps [::]:x and [fe80::1%if]:x parsing correctly.
  listen="$(ss -tulnH 2>/dev/null |
    jq -R -s '[ splits("\n") | select(length > 0)
      | (capture("^(?<proto>[a-z]+)\\s+\\S+\\s+\\S+\\s+\\S+\\s+(?<local>\\S+)")? // empty)
      | { proto: .proto,
          addr: (.local | split(":")[:-1] | join(":")),
          port: (.local | split(":") | last | tonumber? // empty) }
      | select(.addr | test("^127\\.|^\\[::1\\]$") | not)
      | { proto, port } ] | unique' 2>/dev/null | json_or '[]')"
  jq -c -n --argjson d "$declared" --argjson l "$listen" --argjson s "$SYSD" '
    (($d.tcp // []) | map({proto:"tcp", port:.})) as $t
    | (($d.udp // []) | map({proto:"udp", port:.})) as $u
    | ($t + $u) as $open
    | {enabled: ($d.enabled // false),
       backend: ($d.backend // "unknown"),
       daemon: ($s["firewall.service"].active // "unknown"),
       tcp: ($d.tcp // []), udp: ($d.udp // []),
       ranges: ($d.ranges // []), trusted: ($d.trusted // []),
       reachable: [ $open[] | select(. as $o | $l | any(.proto == $o.proto and .port == $o.port)) ],
       idle:      [ $open[] | select(. as $o | ($l | any(.proto == $o.proto and .port == $o.port)) | not) ],
       shielded:  [ $l[]   | select(. as $x | ($open | any(.proto == $x.proto and .port == $x.port)) | not) ]}'
}

# Audit: LAUREL's enriched JSON log. Readability is declarative (auditd.nix grants the
# operator a read ACL); without it this degrades to readable:false and the app says
# so instead of guessing. retention_min is the honest window the flight recorder holds:
# the execve stream rotates it fast, and a feed that claims 7 days over a 6-minute log
# would be theatre.
sec_audit() {
  local f=/var/log/laurel/audit.log readable=false size=0 mtime=0 last="" oldest=0 span=0
  # One stat for both fields, not two: this collector is in the fast tier.
  read -r size mtime < <(stat -c '%s %Y' "$f" 2>/dev/null || echo "0 0")
  if [ -r "$f" ]; then
    readable=true
    # tail -n 1 seeks from the end; no need to pipe a byte-tail into it.
    last="$(tail -n 1 "$f" 2>/dev/null |
      jq -r 'try (.ID | split(":")[0] | split(".")[0]) catch empty' 2>/dev/null || true)"
    # Oldest surviving generation: laurel rotates audit.log -> .1 -> ... -> .N.
    oldest="$(stat -c %Y /var/log/laurel/audit.log.* 2>/dev/null | sort -n | head -1 || true)"
    [ -n "$oldest" ] || oldest=0
    if [ "$oldest" -gt 0 ] && [ "$mtime" -gt "$oldest" ]; then
      span=$(((mtime - oldest) / 60))
    fi
  fi
  case "$last" in
    '' | *[!0-9]*) last="" ;;
  esac
  jq -c -n --argjson e "$SUITE_LAUREL" --argjson s "$size" --argjson mt "$mtime" \
    --argjson r "$readable" --arg last "$last" --argjson span "$span" \
    --argjson sy "$SYSD" \
    '{enabled:$e, log_bytes:$s, log_mtime:$mt, readable:$r, retention_min:$span,
      daemon: ($sy["auditd.service"].active // "unknown"),
      last_event: (if $last == "" then null else ($last|tonumber) end)}'
}

# Persistence: the KnockKnock split, parsed from persistence-report's own summary lines
# so there is exactly one classifier. The most expensive collector on the list (it
# walks the surfaces and lists user units), so it belongs to the slow tier only.
sec_persistence() {
  local dec=null undec=null out=""
  if command -v persistence-report >/dev/null 2>&1; then
    out="$(timeout 20 persistence-report 2>/dev/null || true)"
    dec="$(sed -n 's/^DECLARED.*: \([0-9]*\)$/\1/p' <<<"$out" | head -1)"
    undec="$(sed -n 's/^UNDECLARED.*: \([0-9]*\)$/\1/p' <<<"$out" | head -1)"
    [ -n "$dec" ] || dec=null
    [ -n "$undec" ] || undec=null
  fi
  jq -c -n --argjson d "$dec" --argjson u "$undec" --argjson s "$SYSD" \
    '{declared:$d, undeclared:$u,
      watches: [ "persist-autostart.path","persist-local-bin.path"
                 | {unit: ., load: ($s[.].load // "unknown"), active: ($s[.].active // "unknown")} ]}'
}

# Integrity: the hardened state as it actually holds. Kernel params apply only at boot,
# so the cmdline check is the "did the reboot happen" truth. /proc is read with shell
# builtins: no cat, no grep, no sysctl forks (a naive version forks 9 processes).
sec_integrity() {
  local cmdline="" missing=() p ptrace=-1 bpf=-1 dmesg=-1
  read -r cmdline </proc/cmdline 2>/dev/null || true
  # Mirrors hardening.nix boot.kernelParams; keep in sync.
  for p in slab_nomerge "page_alloc.shuffle=1" "randomize_kstack_offset=on" \
    "vsyscall=none" "debugfs=off" "init_on_alloc=1"; do
    case " $cmdline " in
      *" $p "*) ;;
      *) missing+=("$p") ;;
    esac
  done
  read -r ptrace </proc/sys/kernel/yama/ptrace_scope 2>/dev/null || ptrace=-1
  read -r bpf </proc/sys/kernel/unprivileged_bpf_disabled 2>/dev/null || bpf=-1
  read -r dmesg </proc/sys/kernel/dmesg_restrict 2>/dev/null || dmesg=-1
  local missing_json="[]"
  if [ ${#missing[@]} -gt 0 ]; then
    missing_json="$(printf '%s\n' "${missing[@]}" | jq -R . | jq -sc .)"
  fi
  jq -c -n --argjson e "$SUITE_HARDENING" --argjson m "$missing_json" \
    --argjson pt "${ptrace:--1}" --argjson bp "${bpf:--1}" --argjson dm "${dmesg:--1}" \
    --argjson s "$SYSD" \
    '{hardening_enabled:$e, cmdline_missing:$m,
      sysctl:{ptrace_scope:$pt, unprivileged_bpf_disabled:$bp, dmesg_restrict:$dm},
      store_verify: ($s["nix-store-verify.service"] // {}),
      dotfile_drift: ($s["dotfile-drift-check.service"] // {})}'
}

# privacy-status answers "who is capturing right now", which is only half the layer.
# The half that actually warns you is the bar dot, because these pages only speak when
# you come looking. An app reporting privacy green while the dot is switched off is
# reporting on the wrong thing, so the section carries the indicator's own state.
#
# Watching needs three things at once: the shell is up, the plugin is enabled, and its
# files resolve. A plugin that loads and then throws a QML error still reads as watching.
# That is the one hole, and it is not visible from out here (the plugin registers no
# IPC handler to probe). The docs entry says so rather than implying proof.
sec_privacy() {
  local base='{"unavailable":true}'
  if command -v privacy-status >/dev/null 2>&1; then
    base="$(timeout 5 privacy-status 2>/dev/null | json_or '{"unavailable":true}')"
  fi
  local enabled=false installed=false
  if [ -e "$SUITE_PRIVACY_PLUGIN" ]; then installed=true; fi
  if [ -f "$SUITE_NOCTALIA_PLUGINS" ] && [ "$(jq -r '.states["sc-privacy-dot"].enabled // false' \
       "$SUITE_NOCTALIA_PLUGINS" 2>/dev/null)" = "true" ]; then enabled=true; fi
  jq -c -n --argjson b "$base" --argjson en "$enabled" --argjson inst "$installed" \
    --argjson s "$SYSD" '
    (($s["noctalia-shell.service"] // {}).active // "unknown") as $shell
    | $b + {indicator: {enabled: $en, installed: $inst, shell: $shell,
                        watching: ($en and $inst and ($shell == "active"))}}' \
    | json_or "$base"
}

sec_secrets() {
  local present=false mounted=false
  [ -f "$SUITE_AGEKEY" ] && present=true
  [ -d /run/secrets ] && mounted=true
  jq -c -n --argjson e "$SUITE_SOPS" --argjson k "$present" --argjson m "$mounted" \
    '{sops_enabled:$e, age_key_present:$k, secrets_mounted:$m}'
}

sec_backups() {
  jq -c -n --argjson s "$SYSD" '
    def t($u; $svc): { unit: $u, load: ($s[$u].load // "unknown"),
                       active: ($s[$u].active // "unknown"),
                       last: ($s[$u].last // ""), result: ($s[$svc].result // "") };
    { restic: [ t("restic-backups-ssd1.timer"; "restic-backups-ssd1.service"),
                t("restic-backups-hdd1.timer"; "restic-backups-hdd1.service") ] }'
}

sec_firmware() {
  local latest pending=0 j=""
  latest="$(latest_candidate)"
  if [ -n "$latest" ]; then
    j="$(branch_json "$latest")"
    [ -n "$j" ] && pending="$(jq -r '.firmware_pending // 0' <<<"$j" 2>/dev/null || echo 0)"
  fi
  jq -c -n --argjson p "${pending:-0}" --argjson s "$SYSD" \
    '{pending:$p, daemon: ($s["fwupd.service"].active // "unknown")}'
}

# ---------------------------------------------------------------- overview -----------

cmd_overview() {
  local as_json=false only="" a next_is_only=false
  for a in "$@"; do
    if $next_is_only; then
      only="$a"
      next_is_only=false
      continue
    fi
    case "$a" in
      --json) as_json=true ;;
      --only) next_is_only=true ;;
      --only=*) only="${a#--only=}" ;;
      *) die "overview: unknown argument $a" ;;
    esac
  done

  want() {
    [ -z "$only" ] && return 0
    case ",$only," in
      *",$1,"*) return 0 ;;
      *) return 1 ;;
    esac
  }

  suite_load_config
  SYSD="$(suite_systemd_snapshot)"

  # Gather only the requested sections; a partial snapshot OMITS the rest so the
  # app merges instead of blanking them.
  local parts=() name val empty
  for name in $SUITE_SECTIONS; do
    want "$name" || continue
    empty='{}'
    case "$name" in
      pipeline)
        ensure_repo
        val="$(cmd_status --json 2>/dev/null || true)"
        ;;
      services)
        empty='[]'
        val="$(sec_services 2>/dev/null || true)"
        ;;
      timers)
        empty='[]'
        val="$(sec_timers 2>/dev/null || true)"
        ;;
      usb) val="$(sec_usb 2>/dev/null || true)" ;;
      network) val="$(sec_network 2>/dev/null || true)" ;;
      firewall) val="$(sec_firewall 2>/dev/null || true)" ;;
      audit) val="$(sec_audit 2>/dev/null || true)" ;;
      persistence) val="$(sec_persistence 2>/dev/null || true)" ;;
      integrity) val="$(sec_integrity 2>/dev/null || true)" ;;
      privacy) val="$(sec_privacy 2>/dev/null || true)" ;;
      secrets) val="$(sec_secrets 2>/dev/null || true)" ;;
      backups) val="$(sec_backups 2>/dev/null || true)" ;;
      firmware) val="$(sec_firmware 2>/dev/null || true)" ;;
      *) die "overview: unknown section '$name' (have: $SUITE_SECTIONS)" ;;
    esac
    [ -n "$val" ] || val="$empty"
    parts+=(--argjson "$name" "$val")
  done

  # $gen and $<section> are jq variables bound by --argjson below, not shell ones, so
  # the single quotes here are deliberate.
  # shellcheck disable=SC2016
  local filter='{generated_at: $gen}'
  for name in $SUITE_SECTIONS; do
    want "$name" && filter="$filter + {$name: \$$name}"
  done

  # The single validity gate: if any section slipped through malformed, --argjson
  # rejects it and the whole assembly fails. Answer with a snapshot that SAYS so
  # rather than printing nothing, which the app would read as a dead collector.
  local snapshot
  if ! snapshot="$(jq -c -n --argjson gen "$(date +%s)" "${parts[@]}" "$filter" 2>/dev/null)"; then
    snapshot="$(jq -c -n --argjson gen "$(date +%s)" \
      '{generated_at:$gen, error:"a collector emitted malformed JSON"}')"
  fi

  if $as_json; then
    printf '%s\n' "$snapshot"
    return 0
  fi

  jq -r '
    def sv(u): (.services // [] | map(select(.unit == u)) | .[0] // {});
    "security-manager overview",
    (if .pipeline then "  pipeline:    " + (.pipeline.state // "?") + " (" + ((.pipeline.candidates // [])|length|tostring) + " candidate(s))" else empty end),
    (if .services then "  services:    " + ([.services[] | .unit + "=" + .active + (if .load == "not-found" then "(absent)" else "" end)] | join("  ")) else empty end),
    (if .usb then "  usb:         mode=" + .usb.mode + "  devices=" + (.usb.devices|length|tostring) + "  blocked=" + (.usb.blocked|length|tostring) else empty end),
    (if .network then "  network:     mode=" + .network.mode + "  unmatched_24h=" + (if .network.observe then "n/a (observe)" else (.network.events_24h|tostring) end) else empty end),
    (if .firewall then "  firewall:    " + (if .firewall.enabled then .firewall.daemon else "disabled" end) + "  reachable=" + (.firewall.reachable|length|tostring) + "  idle=" + (.firewall.idle|length|tostring) + "  shielded=" + (.firewall.shielded|length|tostring) + "  trusted=" + ((.firewall.trusted // [])|join(",")) else empty end),
    (if .audit then "  audit:       enabled=" + (.audit.enabled|tostring) + "  readable=" + (.audit.readable|tostring) + "  retention=" + (.audit.retention_min|tostring) + "min" else empty end),
    (if .persistence then "  persistence: declared=" + (.persistence.declared|tostring) + "  undeclared=" + (.persistence.undeclared|tostring) else empty end),
    (if .integrity then "  integrity:   cmdline_missing=" + (.integrity.cmdline_missing|length|tostring) + "  store_verify=" + (.integrity.store_verify.result // "?") else empty end),
    (if .privacy then "  privacy:     mic=" + (.privacy.mic.active | if . == null then "?" else tostring end) + "  cam=" + (.privacy.cam.active | if . == null then "?" else tostring end) else empty end),
    (if .secrets then "  secrets:     sops=" + (.secrets.sops_enabled|tostring) + "  key=" + (.secrets.age_key_present|tostring) + "  mounted=" + (.secrets.secrets_mounted|tostring) else empty end),
    (if .firmware then "  firmware:    pending=" + (.firmware.pending|tostring) else empty end)
  ' <<<"$snapshot"
}

# ---------------------------------------------------------------- events -------------

# Recent security records, merged and time-sorted: USB device arrivals (and blocks),
# outbound connections OpenSnitch had no rule for, persistence-alert firings, integrity
# failures, and audit-flagged persistence/module events from LAUREL. Journal scans are
# bounded by --days; capped at 300 rows, newest first.
cmd_events() {
  local as_json=false days=7 a next_is_days=false
  for a in "$@"; do
    if $next_is_days; then
      days="$a"
      next_is_days=false
      continue
    fi
    case "$a" in
      --json) as_json=true ;;
      --days) next_is_days=true ;;
      --days=*) days="${a#--days=}" ;;
      [0-9]*) days="$a" ;;
      *) die "events: unknown argument $a" ;;
    esac
  done
  case "$days" in
    '' | *[!0-9]*) die "events: --days takes a number" ;;
  esac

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

  # Outbound connections without a rule (log-only mode's event stream; see sec_network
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

  # LAUREL: audit-flagged writes to persistence surfaces and module loads (the exec
  # firehose is deliberately excluded; that is forensics, not a feed). GREP-prefiltered,
  # not a byte tail of the newest file: execve records outnumber these ~13000:1
  # (measured 2026-08-09), so a tail large enough to contain one would have to parse
  # the whole log. grep picks the needles first and jq only ever sees them.
  #
  # Rotated generations are immutable, so their needles are grepped ONCE and cached;
  # each collect re-greps only the live file. The cache invalidates whenever the
  # rotation set changes (a new .1 appears, old generations age out) (roughly hourly
  # at current volume) and only that rebuild pays the full scan. The bare glob was
  # scanned per collect once: 27 GB across 114 generations, ~30s of disk each time
  # (measured 2026-08-30), with every generation inside the 7-day window. The
  # -newermt bound still applies at rebuild for when retention outlives the window.
  if [ -r /var/log/laurel/audit.log ]; then
    audit_cutoff=$(($(date +%s) - days * 86400))
    audit_cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/security-manager"
    mkdir -p "$audit_cache_dir"
    rotated_stamp="$(stat -c '%n %Y %s' /var/log/laurel/audit.log.* 2>/dev/null | sha256sum | cut -d' ' -f1)"
    if [ "$(cat "$audit_cache_dir/audit-needles.stamp" 2>/dev/null)" != "$rotated_stamp" ]; then
      find /var/log/laurel -maxdepth 1 -name 'audit.log.*' -newermt "@$audit_cutoff" -print0 2>/dev/null |
        xargs -0 -r grep -h -F -e '"key":"persist"' -e '"key":"modules"' \
          -e '"key":["persist"' -e '"key":["modules"' \
          >"$audit_cache_dir/audit-needles.jsonl" 2>/dev/null || true
      printf '%s' "$rotated_stamp" >"$audit_cache_dir/audit-needles.stamp"
    fi
    {
      cat "$audit_cache_dir/audit-needles.jsonl" 2>/dev/null || true
      grep -h -F -e '"key":"persist"' -e '"key":"modules"' \
        -e '"key":["persist"' -e '"key":["modules"' \
        /var/log/laurel/audit.log 2>/dev/null || true
    } | tail -n 500 |
      jq -c --argjson cutoff "$audit_cutoff" '
        ((.ID // "0.0:0") | split(":")[0] | split(".")[0] | tonumber) as $ts |
        select($ts >= $cutoff) |
        ((.SYSCALL.key // "?") | if type == "array" then .[0] else . end) as $k |
        # What was touched matters more than what touched it. Audit names the file
        # relative to a directory descriptor it frequently cannot resolve, so the
        # honest rendering is the entry created or removed plus whatever parent audit
        # did record. Joining a dirfd-relative name onto the working directory was
        # tried and rejected: it invents absolute paths that were never written.
        ([.PATH? // [] | .[] | select((.nametype? // "") == "CREATE") | .name?] | last) as $created |
        ([.PATH? // [] | .[] | select((.nametype? // "") == "DELETE") | .name?] | last) as $deleted |
        ([.PATH? // [] | .[] | select((.nametype? // "") == "PARENT") | .name?] | first) as $parent |
        ([.PATH? // [] | .[] | .name? | select(type == "string")] | max_by(length)) as $any |
        (($created // $deleted // $any) // "unknown path") as $target |
        # comm before exe: on this system most tools are multi-call binaries, so exe
        # reads "coreutils" where comm reads "touch".
        ((.SYSCALL.comm // .SYSCALL.exe // "?") | tostring | sub("^/nix/store/[a-z0-9]+-"; "") | split("/") | last) as $actor |
        # Severity: this recorder is a black box, not an alarm (endpoint plan, Layer
        # 4), and a single rebuild writes hundreds of these. Marking them critical
        # buried the actual alarms, which are the persistence path units and the
        # undeclared count. A kernel module load is the exception: rare, and worth a
        # second look.
        {ts: $ts, source: "audit",
         severity: (if $k == "modules" then "critical" else "info" end),
         text: ($k + ": " + $target
                + (if $parent != null and $parent != $target then " in " + $parent else "" end)
                + "  by " + $actor)}
      ' >"$scratch/audit.jsonl" 2>/dev/null || true
  fi

  local merged
  merged="$(cat "$scratch"/*.jsonl 2>/dev/null | jq -s 'sort_by(-.ts) | .[0:300]' 2>/dev/null | json_or '[]')"

  if $as_json; then
    printf '%s\n' "$merged"
    return 0
  fi
  if [ "$(jq 'length' <<<"$merged")" = 0 ]; then
    echo "security-manager: no security events in the last ${days}d (journald is volatile; this covers the current boot)"
    return 0
  fi
  jq -r '.[] | [(.ts|strflocaltime("%m-%d %H:%M")), .source, .severity, .text] | @tsv' <<<"$merged" |
    while IFS=$'\t' read -r ts src sev text; do
      printf '%-12s %-12s %-9s %s\n' "$ts" "$src" "$sev" "$text"
    done
}

# ------------------------------------------------------------- generations -----------

# The recovery surface: every past system generation is a boot-menu entry and a
# rollback target, which is the whole reason this posture leans on recovery over
# detection. Read from the profile symlinks rather than `nixos-rebuild
# list-generations`, which wants a lock on the system profile and so needs root for a
# read-only question.
cmd_generations() {
  local as_json=false
  [ "${1:-}" = "--json" ] && as_json=true
  local cur=""
  cur="$(readlink /nix/var/nix/profiles/system 2>/dev/null || true)"

  local rows
  rows="$(
    for link in /nix/var/nix/profiles/system-*-link; do
      [ -e "$link" ] || continue
      local base num target when
      base="${link##*/}"
      num="${base#system-}"
      num="${num%-link}"
      target="$(readlink -f "$link" 2>/dev/null || true)"
      when="$(stat -c %Y "$link" 2>/dev/null || echo 0)"
      printf '%s\t%s\t%s\t%s\n' "$num" "$when" "${target##*/}" "$base"
    done | jq -R -s --arg cur "$cur" '
      [ splits("\n") | select(length > 0) | split("\t")
        | { number: (.[0] | tonumber), built: (.[1] | tonumber),
            store: .[2], current: (.[3] == $cur) } ]
      | sort_by(-.number)'
  )"
  [ -n "$rows" ] || rows='[]'

  if $as_json; then
    jq -c -n --argjson g "$rows" '{generations:$g}'
    return 0
  fi
  jq -r '.[] | [(if .current then "*" else " " end), .number,
                (.built | strflocaltime("%Y-%m-%d %H:%M")), .store] | @tsv' <<<"$rows" |
    while IFS=$'\t' read -r mark num when store; do
      printf '%s %-5s %-18s %s\n' "$mark" "$num" "$when" "$store"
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
quarantine.trustedDays|my.security.manager.updates.quarantine.trustedDays|my.security.manager.updates.enable|uint
'

config_row() {
  grep -F "$1|" <<<"$CONFIG_KEYS" | head -1
}

# The host file the toggles live in, repo-relative (single-host repo today; becomes a
# config key the day a second host exists).
HOSTS_REL="modules/hosts/nixos-scepter.nix"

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
      suite_load_config
      local rows="[]" key attr
      while IFS='|' read -r key attr _; do
        [ -n "$key" ] || continue
        rows="$(jq -c --arg k "$key" --arg d "$(declared_value "$attr")" \
          '. + [{key:$k, declared:(if $d == "" then null else ($d|gsub("\"";"")) end)}]' <<<"$rows")"
      done <<<"$(sed '/^$/d' <<<"$CONFIG_KEYS")"
      # Active values come from the rendered suite config: what the RUNNING system
      # believes, vs the repo's declared line (null = module default). A disagreement
      # means the repo has been edited but not switched.
      jq -n --argjson rows "$rows" \
        --arg osm "$SUITE_OPENSNITCH" --arg ubm "$SUITE_USBGUARD" \
        --arg td "$SUITE_TRUSTED_DAYS" \
        '{keys: [ $rows[]
          | .active = (if .key == "opensnitch.mode" then $osm
                       elif .key == "usbguard.mode" then $ubm
                       else $td end)
          | .active = (if .active == "" then null else .active end) ]}'
      ;;
    set)
      local key="${1:-}" val="${2:-}" yes=false
      [ "${3:-}" = "--yes" ] && yes=true
      [ -n "$key" ] && [ -n "$val" ] || die "usage: security-manager config set <key> <value>"
      ensure_repo
      local row attr anchor kind
      row="$(config_row "$key")"
      [ -n "$row" ] || die "config: unknown key '$key' (see security-manager --help for the curated set)"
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
        echo "security-manager: $key already set to $val"
        return 0
      fi
      if grep -q "^[[:space:]]*${attr//./\\.} = " "$f"; then
        sed -i "s|^\([[:space:]]*\)${attr//./\\.} = [^;]*;|\1${attr} = ${lit};|" "$f"
      else
        # First explicit set: land the line right after the feature's enable line,
        # matching the host file's option indentation.
        sed -i "/^[[:space:]]*${anchor//./\\.} = /a\\        ${attr} = ${lit}; # set via security-manager config" "$f"
      fi

      echo "security-manager: declared change:"
      git -C "$REPO" --no-pager diff -- "$HOSTS_REL"
      if ! $yes; then
        local ok=""
        read -r -p "security-manager: switch to this configuration? [y/N] " ok
        case "$ok" in
          y | Y | yes) ;;
          *)
            git -C "$REPO" checkout -- "$HOSTS_REL"
            die "aborted; edit reverted"
            ;;
        esac
      fi

      # Switch BEFORE committing: a broken eval must not land in history. The edit is
      # machine-generated and one line, so reverting on failure loses nothing.
      if ! sudo nixos-rebuild switch --flake "$REPO#$HOST"; then
        git -C "$REPO" checkout -- "$HOSTS_REL"
        die "switch failed; edit reverted (nothing committed)"
      fi
      # Commit by pathspec WITHOUT staging: parallel sessions share this repo's index,
      # and `git add` here would let another session's commit sweep the file up.
      if ! git -C "$REPO" commit -q -m "chore(security-manager): set $key = $val" -- "$HOSTS_REL"; then
        echo "security-manager: WARNING: switch succeeded but the commit failed; $HOSTS_REL is live but uncommitted" >&2
        return 1
      fi
      if ! git -C "$REPO" push -q; then
        echo "security-manager: WARNING: push failed; commit is local only" >&2
      fi
      echo "security-manager: $key = $val is live"
      notify "Security Manager" "$key set to $val"
      ;;
    *) die "usage: security-manager config get | set <key> <value>" ;;
  esac
}

# ---------------------------------------------------------------- gui ----------------

# The app window (app/ beside this file, symlinked to
# ~/.config/quickshell/security-manager by update-pipeline.nix). qs resolves from the ambient
# PATH: the quickshell package rides the Home Manager side of the security-manager module.
#
# Idempotent on purpose: a second instance would be a second window polling the same
# data, indistinguishable from the first and impossible to tell apart when closing one.
# Already running -> raise the existing window and return.
cmd_gui() {
  # The window merged into System Settings (desktop/system-settings/); the verb
  # survives so muscle memory and scripts keep working, landing on this tool's
  # section of the one window.
  command -v system-settings >/dev/null 2>&1 ||
    die "system-settings not on PATH; is my.desktop.systemSettings wired and switched?"
  exec system-settings gui security
}

# ---------------------------------------------------------------------------
# logs: read the flight recorder across the live window AND the archive.
#
# The recorder now has two tiers -- roughly two weeks uncompressed on the SSD, then
# one compressed file per day in ~/nixos-logs, forever (the vault holds the days
# before 2026-09-03; see
# subsystems/security/plans/2026-08-25_log-retention-plan.md). Without this verb
# that split is the user's problem: knowing which tier a date lives in, finding
# the right YYYY/MM folder, and remembering to zstd -dc it. An archive nobody can
# search is an archive nobody reads, so this makes the seam invisible.
#
# Resolution rule per day, and it matters: the ARCHIVE WINS wherever it exists.
# The two tiers overlap (a day can be both archived and still live), and the
# archived copy was written when that day sat fully inside the live window, so it
# cannot be less complete than what the live files hold now. Same "older wins"
# principle the archiver itself uses when placing files.
# ---------------------------------------------------------------------------
# Pass stdin through, filtered when a pattern was given. `grep` returns 1 on no
# match, and writeShellApplication runs everything under `set -euo pipefail`, so
# a day with no hits would abort the whole range without the `|| true`.
_logs_filter() {
  if [ -n "${1:-}" ]; then
    grep -a -- "$1" || true
  else
    cat
  fi
}

# Unix seconds of the OLDEST event each live tier still holds, or empty when that
# cannot be determined. Without these, a day that is neither archived nor still
# live reports as "live" and returns nothing, which reads as "I looked and the
# system was quiet" when the truth is "that day is gone". For a forensic tool
# those are opposite answers, so the distinction is worth the two extra reads.
_logs_oldest_audit() {
  local dir="$1" gen='' first='' f n
  # LAUREL shifts generations up on rotate, so the HIGHEST number is the oldest.
  for f in "$dir"/audit.log.*; do
    [ -e "$f" ] || continue
    n="${f##*.}"
    case "$n" in
      '' | *[!0-9]*) continue ;;
    esac
    if [ -z "$gen" ] || [ "$n" -gt "$gen" ]; then gen="$n"; fi
  done
  if [ -n "$gen" ] && [ -r "$dir/audit.log.$gen" ]; then
    first="$(head -1 "$dir/audit.log.$gen" 2>/dev/null | cut -c8-17)" || true
  elif [ -r "$dir/audit.log" ]; then
    first="$(head -1 "$dir/audit.log" 2>/dev/null | cut -c8-17)" || true
  fi
  case "$first" in
    '' | *[!0-9]*) return 0 ;;
    *) printf '%s' "$first" ;;
  esac
}

_logs_oldest_journal() {
  local ts=''
  # journalctl streams oldest-first, so head stops it after one record.
  ts="$(journalctl --no-pager -o json 2>/dev/null | head -1 |
    sed -n 's/.*"__REALTIME_TIMESTAMP"[[:space:]]*:[[:space:]]*"\([0-9]*\)".*/\1/p')" || true
  case "$ts" in
    '' | *[!0-9]*) return 0 ;;
    *) printf '%s' "$((ts / 1000000))" ;;
  esac
}

cmd_logs() {
  local since='' until='' pattern='' stream=all list_only=false a next=''
  for a in "$@"; do
    if [ -n "$next" ]; then
      case "$next" in
        since) since="$a" ;;
        until) until="$a" ;;
        pattern) pattern="$a" ;;
        stream) stream="$a" ;;
      esac
      next=''
      continue
    fi
    case "$a" in
      --since) next='since' ;;
      --since=*) since="${a#--since=}" ;;
      --until) next='until' ;;
      --until=*) until="${a#--until=}" ;;
      --grep) next='pattern' ;;
      --grep=*) pattern="${a#--grep=}" ;;
      --stream) next='stream' ;;
      --stream=*) stream="${a#--stream=}" ;;
      --list) list_only=true ;;
      -h | --help) cmd_logs_usage; return 0 ;;
      *) die "logs: unknown argument $a" ;;
    esac
  done
  [ -n "$next" ] && die "logs: --$next needs a value"
  [ -n "$since" ] || die "logs: --since is required (YYYY-MM-DD)"
  until="${until:-$since}"
  case "$stream" in
    audit | journal | all) ;;
    *) die "logs: --stream takes audit, journal or all" ;;
  esac

  # Must match log-archive.nix's `destination` default; that option's description
  # says the same in the other direction. Home on the root SSD since 2026-09-03, so
  # reading the archive never waits on the vault.
  local archive_root="${LOG_ARCHIVE_DEST:-/home/simmeringc/nixos-logs}"
  local laurel_dir="${LOG_ARCHIVE_LAUREL_DIR:-/var/log/laurel}"

  local start_s end_s
  start_s="$(date -d "$since 00:00:00" +%s 2>/dev/null)" || die "logs: cannot parse --since $since"
  end_s="$(date -d "$until 00:00:00" +%s 2>/dev/null)" || die "logs: cannot parse --until $until"
  [ "$start_s" -le "$end_s" ] || die "logs: --since is after --until"

  local oldest_audit oldest_journal
  oldest_audit="$(_logs_oldest_audit "$laurel_dir")"
  oldest_journal="$(_logs_oldest_journal)"

  local day day_s day_end tier archive found_any=false
  day_s="$start_s"
  while [ "$day_s" -le "$end_s" ]; do
    day="$(date -d "@$day_s" +%Y-%m-%d)"
    # NOT day_s + 86400. A local day is 23 or 25 hours across a DST transition,
    # so fixed arithmetic lands at 23:00 of the same day every November here and
    # would both mislabel an hour and emit the same date twice. Ask date.
    day_end="$(date -d "$day +1 day 00:00:00" +%s)"

    if [ "$stream" = audit ] || [ "$stream" = all ]; then
      archive="$archive_root/audit/$(date -d "@$day_s" +%Y/%m)/$day.jsonl.zst"
      if [ -f "$archive" ]; then
        tier=archive
      elif [ -n "$oldest_audit" ] && [ "$day_end" -gt "$oldest_audit" ]; then
        tier=live
      else
        tier=gone
      fi
      $list_only && printf '%s  audit    %s\n' "$day" "$tier"
      if ! $list_only && [ "$tier" != gone ]; then
        found_any=true
        {
          if [ "$tier" = archive ]; then
            zstd -dc -- "$archive" 2>/dev/null
          else
            # The live files are not split by day, so filter on LAUREL's own
            # timestamp. Its ID is the first key, so the unix seconds always sit
            # at a fixed offset -- slicing beats parsing JSON across tens of GB.
            # `|| true`: under `set -euo pipefail` a vanished generation (LAUREL
            # rotates while this reads) would otherwise abort the whole range
            # instead of skipping one file.
            { cat -- "$laurel_dir"/audit.log* 2>/dev/null || true; } |
              awk -v s="$day_s" -v e="$day_end" 'substr($0,8,10)+0 >= s && substr($0,8,10)+0 < e'
          fi
        } | _logs_filter "$pattern"
      fi
    fi

    if [ "$stream" = journal ] || [ "$stream" = all ]; then
      archive="$archive_root/journal/$(date -d "@$day_s" +%Y/%m)/$day.export.zst"
      if [ -f "$archive" ]; then
        tier=archive
      elif [ -n "$oldest_journal" ] && [ "$day_end" -gt "$oldest_journal" ]; then
        tier=live
      else
        tier=gone
      fi
      $list_only && printf '%s  journal  %s\n' "$day" "$tier"
      if ! $list_only && [ "$tier" != gone ]; then
        found_any=true
        {
          if [ "$tier" = archive ]; then
            zstd -dc -- "$archive" 2>/dev/null
          else
            journalctl --no-pager -o short-iso \
              --since "$day 00:00:00" \
              --until "$(date -d "@$day_end" +%Y-%m-%d) 00:00:00" 2>/dev/null
          fi
        } | _logs_filter "$pattern"
      fi
    fi

    day_s="$day_end"
  done

  if ! $list_only && ! $found_any; then
    printf 'security-manager: no log tier covers %s..%s\n' "$since" "$until" >&2
    return 1
  fi
  return 0
}

cmd_logs_usage() {
  cat <<'EOF'
security-manager logs --since <YYYY-MM-DD> [options]

  Read the flight recorder across both tiers. Days archived to the vault are read
  from there; days still only in the live window are read from LAUREL/journald.
  Where a day exists in both, the archive wins: it was written while that day was
  fully inside the live window, so it cannot be less complete.

  --since <date>    first day (required)
  --until <date>    last day (default: same as --since)
  --grep <pattern>  only lines matching
  --stream <what>   audit | journal | all   (default: all)
  --list            show which tier covers each day, read nothing

  --list reports one of: archive (the archive directory, ~/nixos-logs on the SSD
  since 2026-09-03; the vault holds the days before that), live (still in the
  uncompressed window), or gone (neither -- that day predates both, and no
  answer about it is available). "gone" is the one worth noticing: a search that
  silently covered nothing would otherwise read as a quiet day.

Examples:
  security-manager logs --since 2026-08-22 --grep tmog --stream audit
  security-manager logs --since 2026-08-01 --until 2026-08-31 --list
EOF
}
