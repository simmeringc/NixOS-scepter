# security-surface: a read-only report of what is exposed on this machine right now.
#
# Four questions, in the order they matter: which kernel controls are actually ON (not
# merely compiled in), which high-value files an arbitrary process running as this user
# can still read, how much of the launchable application set is confined, and who can
# currently watch the keyboard and the screen.
#
# Read-only by construction. Nothing here writes, kills, or changes a setting, so it is
# always safe to run and safe to put on a timer later.
#
# `--json` emits the same data as one object. The app renders that rather than re-deriving
# any of it: two implementations of a security number is two numbers that disagree.
#
# EXEC BUDGET. Every process this spawns is an audit record, and auditd's retention on
# this box is a process budget rather than a duration (security/auditd.nix), so the /proc
# walks below use ONE find and the read builtin rather than a readlink per descriptor.
# The first draft of this file did fork per descriptor, roughly 5,000 of them per run,
# which is the same mistake privacy-indicator.nix already documents having made.

CONFIG="${SECURITY_SURFACE_CONFIG:-/etc/security-manager/surface.json}"

# ---- collection -------------------------------------------------------------------
# Every probe degrades to unknown rather than failing the run: a surface report that dies
# on one unreadable path tells you nothing about the other twenty.

host="?"
read -r host </proc/sys/kernel/hostname 2>/dev/null || host="?"

# Landlock reports its ABI through the syscall itself; there is no file to read. A
# positive number is the version, and the version bounds what a future confinement layer
# can restrict (1 filesystem, 4 network, 5 ioctl, 6 signals).
landlock_abi="$(
  python3 - <<'PY' 2>/dev/null || echo "unknown"
import ctypes
try:
    libc = ctypes.CDLL("libc.so.6", use_errno=True)
    v = libc.syscall(444, None, 0, 1)   # landlock_create_ruleset(NULL, 0, VERSION)
    print(v if v > 0 else "unavailable")
except Exception:
    print("unknown")
PY
)"

ptrace_scope="$(cat /proc/sys/kernel/yama/ptrace_scope 2>/dev/null || echo "unknown")"
lsms="$(cat /sys/kernel/security/lsm 2>/dev/null || echo "unknown")"

store_opts="$(findmnt -no OPTIONS /nix/store 2>/dev/null || echo "")"
store_ro="false"
case ",$store_opts," in
  *,ro,*) store_ro="true" ;;
esac

# Crown jewels. "Exposed" means exactly one thing, and it is worth being precise because
# the word invites overreading: any process running as this user can open the file. It
# does NOT mean the contents are plaintext. The Bitwarden vault is exposed AND encrypted
# at rest; both are true, and conflating them would either cry wolf or give false comfort.
jewel_rows=()
while IFS= read -r raw; do
  [ -n "$raw" ] || continue
  # Stored with a literal $HOME so the option stays host-agnostic; expanded here.
  path="${raw/\$HOME/$HOME}"
  if [ ! -e "$path" ]; then
    jewel_rows+=("$path|absent|-")
  elif [ -r "$path" ]; then
    jewel_rows+=("$path|exposed|$(stat -c '%a' "$path" 2>/dev/null || echo '?')")
  else
    jewel_rows+=("$path|protected|$(stat -c '%a' "$path" 2>/dev/null || echo '?')")
  fi
done < <(jq -r '.jewels[]?' "$CONFIG" 2>/dev/null || true)

jewels_json="$(
  printf '%s\n' "${jewel_rows[@]:-}" |
    jq -Rsc 'split("\n") | map(select(length > 0)) | map(split("|")) |
             map({path: .[0], state: .[1], mode: .[2]})'
)"

# Confinement coverage. The denominator is APPS, and it used to be desktop entries, which
# is not the same population and was wrong by a factor worth caring about: 114 entries on
# this machine are 59 apps. Krita ships 21 "open this filetype" associations, LibreOffice 7
# components of one suite, Brave one entry per web app pinned to it, and the door leaves a
# masked duplicate beside every app it wraps. Counting those one by one both flattered the
# machine (a bigger total to be a small fraction of) and insulted it (wrapped apps showing
# up as unwrapped), so every percentage quoted from it was wrong in an unknown direction.
# CLI tools remain deliberately out of scope: they are the shell's problem and want
# Landlock, not this door.
#
# Three rules, all derived rather than curated, so a newly installed app counts correctly
# without anyone editing a list in here:
#   - the XDG spec's own NoDisplay/Hidden, which is precisely how file associations, KDE
#     config panels and helper entries already mark themselves as not-an-app;
#   - an entry with no Exec starts nothing, which is how the raw entry beside a confined
#     app is masked;
#   - entries whose command resolves into the same store path are ONE app, because one
#     my.apps declaration boxes all of them at once -- which collapses the LibreOffice
#     suite, calibre's four tools and Brave's web apps to one each.
#
# One python3 process for the whole walk, not a pipeline per entry: see the EXEC BUDGET
# note at the top of this file. Both numbers are reported, because a total that silently
# dropped from 114 to 59 with no way to see the raw count is its own kind of dishonesty.
read -r entries_total apps_total <<<"$(
  python3 - "$USER" <<'PY' 2>/dev/null
import os, shlex, shutil, sys, glob

user = sys.argv[1]
dirs = [f"/etc/profiles/per-user/{user}/share/applications",
        "/run/current-system/sw/share/applications"]
binpath = os.pathsep.join([f"/etc/profiles/per-user/{user}/bin",
                           "/run/current-system/sw/bin"])

def entry(path):
    """Keys of the [Desktop Entry] group only. NoDisplay in an action group is not ours."""
    keys, current = {}, None
    with open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            if line.startswith("["):
                current = line
            elif current == "[Desktop Entry]" and "=" in line and not line.startswith("#"):
                k, _, v = line.partition("=")
                keys.setdefault(k.strip(), v.strip())
    return keys

def command(argv):
    """The binary an Exec line runs: the first token that is not `env` or VAR=value."""
    for tok in argv:
        if tok != "env" and "=" not in tok.split("/")[0]:
            return tok
    return None

def package(cmd):
    """/nix/store/<hash>-<name>/bin/x -> <name>; the unit one my.apps declaration covers."""
    if not cmd:
        return None
    target = cmd if cmd.startswith("/") else shutil.which(cmd, path=binpath)
    if not target:
        return None
    real = os.path.realpath(target)
    if not real.startswith("/nix/store/"):
        return None
    return real[len("/nix/store/"):].split("/")[0].split("-", 1)[-1]

seen, apps, entries = set(), set(), 0
for d in dirs:
    for path in sorted(glob.glob(os.path.join(d, "*.desktop"))):
        base = os.path.basename(path)[: -len(".desktop")]
        if base in seen:          # the user profile is read first and outranks the
            continue              # system copy, exactly as XDG_DATA_DIRS ranks them
        seen.add(base)
        entries += 1
        try:
            keys = entry(path)
        except OSError:
            continue
        if keys.get("NoDisplay", "").lower() == "true":
            continue
        if keys.get("Hidden", "").lower() == "true":
            continue
        line = keys.get("Exec", "")
        if not line:
            continue
        try:
            argv = shlex.split(line)
        except ValueError:
            argv = line.split()
        cmd = command(argv)
        pkg = package(cmd)
        # focus-app is ours: `focus-app [--no-relaunch] <app-id> <the real command...>`.
        # Unwrapped, or every app behind a focus keybind counts as one app named focus-app.
        if pkg == "focus-app":
            rest = argv[1:]
            while rest and rest[0].startswith("-"):
                rest = rest[1:]
            cmd = command(rest[1:])          # past the app-id
            pkg = package(cmd)
        apps.add(pkg or base)

print(entries, len(apps))
PY
)"
if [ -z "${apps_total:-}" ]; then
  entries_total=0
  apps_total=0
fi

# Confirmed, not just counted. confinement-verify (security/confinement/) starts each
# declared box around a probe at login and after every switch and writes its verdicts
# here; this report reads them rather than re-running them, because a verification
# spawns a proxy, pasta and bwrap per app and this report is meant to be cheap enough
# for a timer. Absent file means never verified this session, which is reported as
# such rather than as a pass.
verify_file="${XDG_STATE_HOME:-$HOME/.local/state}/confinement/verify.json"
verified_json='{"at":null,"ok":0,"total":0,"failing":[]}'
if [ -r "$verify_file" ]; then
  verified_json="$(jq -c '{at: .at,
                            ok: ([.apps[] | select(.ok)] | length),
                            total: (.apps | length),
                            failing: [.apps[] | select(.ok | not) | .name]}' "$verify_file" 2>/dev/null ||
    echo "$verified_json")"
fi

confined_json="$(jq -c '.confined // []' "$CONFIG" 2>/dev/null || echo '[]')"
confined_n="$(jq -r 'length' <<<"$confined_json" 2>/dev/null || echo 0)"
coverage=0
[ "$apps_total" -gt 0 ] && coverage=$((confined_n * 100 / apps_total))

# Keyboard readers: the keylogging surface. Found by open descriptor rather than by name,
# so an unexpected reader appears as itself instead of being missed by an allowlist. On
# Wayland an app cannot read another app's keystrokes, but /dev/input bypasses that
# entirely and any process in the `input` group may open it, which is why this is measured
# rather than assumed.
input_rows=()
while IFS= read -r fd; do
  [ -n "$fd" ] || continue
  pid="${fd#/proc/}"
  pid="${pid%%/*}"
  comm="?"
  read -r comm <"/proc/$pid/comm" 2>/dev/null || comm="?"
  input_rows+=("$comm")
done < <(find /proc/[0-9]*/fd -lname '/dev/input/event*' 2>/dev/null || true)

inputs_json="$(
  printf '%s\n' "${input_rows[@]:-}" |
    jq -Rsc 'split("\n") | map(select(length > 0)) | unique'
)"

# Screen, microphone and camera reuse the privacy indicator's backend rather than
# re-deriving them: it is already the tested implementation, and a second copy here would
# be a second answer to the same question.
capture_json='{"mic":null,"cam":null,"screen":null}'
if command -v privacy-status >/dev/null 2>&1; then
  capture_json="$(privacy-status 2>/dev/null || echo "$capture_json")"
fi

report="$(jq -cn \
  --arg host "$host" \
  --arg abi "$landlock_abi" \
  --arg ptrace "$ptrace_scope" \
  --arg lsms "$lsms" \
  --argjson store_ro "$store_ro" \
  --argjson jewels "$jewels_json" \
  --argjson entries_total "$entries_total" \
  --argjson apps_total "$apps_total" \
  --argjson confined_n "$confined_n" \
  --argjson confined "$confined_json" \
  --argjson coverage "$coverage" \
  --argjson verified "$verified_json" \
  --argjson inputs "$inputs_json" \
  --argjson capture "$capture_json" \
  '{
     host: $host,
     kernel: {landlock_abi: $abi, ptrace_scope: $ptrace, lsms: $lsms, store_readonly: $store_ro},
     jewels: $jewels,
     confinement: {desktop_entries: $entries_total, applications: $apps_total, confined_count: $confined_n, confined: $confined, coverage_pct: $coverage, verified: $verified},
     capture: {keyboard: $inputs, av: $capture}
   }')"

if [ "${1:-}" = "--json" ]; then
  printf '%s\n' "$report"
  exit 0
fi

# ---- presentation -----------------------------------------------------------------

printf 'SECURITY SURFACE  ·  %s\n\n' "$(jq -r '.host' <<<"$report")"

printf 'KERNEL CONTROLS\n'
printf '  %-24s %s\n' "Landlock ABI" "$(jq -r '.kernel.landlock_abi' <<<"$report")"
ps_val="$(jq -r '.kernel.ptrace_scope' <<<"$report")"
case "$ps_val" in
  0) ps_note="ANY process running as you can read any other's memory" ;;
  1) ps_note="a process may read only its own children's memory" ;;
  2 | 3) ps_note="restricted beyond the default" ;;
  *) ps_note="unknown" ;;
esac
printf '  %-24s %-8s %s\n' "ptrace_scope" "$ps_val" "$ps_note"
printf '  %-24s %s\n' "/nix/store read-only" "$(jq -r '.kernel.store_readonly' <<<"$report")"
printf '  %-24s %s\n\n' "active LSMs" "$(jq -r '.kernel.lsms' <<<"$report")"

printf 'HIGH-VALUE FILES  (exposed = any process running as you can open it)\n'
while IFS='|' read -r p state mode; do
  [ -n "$p" ] || continue
  printf '  %-46s %-10s %s\n' "$p" "$state" "$mode"
done < <(jq -r '.jewels[] | "\(.path)|\(.state)|\(.mode)"' <<<"$report")
printf '\n'

printf 'CONFINEMENT\n'
printf '  %-24s %s\n' "desktop entries" "$(jq -r '.confinement.desktop_entries' <<<"$report")"
printf '  %-24s %s\n' "launchable apps" "$(jq -r '.confinement.applications' <<<"$report")"
printf '  %-24s %s\n' "confined" "$(jq -r '.confinement.confined_count' <<<"$report")"
printf '  %-24s %s\n' "confirmed" "$(jq -r '.confinement.verified |
  if .at == null then "never this session (run confinement-verify)"
  elif (.failing | length) > 0 then "\(.ok)/\(.total)  FAILING: \(.failing | join(", "))  (\(.at))"
  else "\(.ok)/\(.total)  (\(.at))" end' <<<"$report")"
printf '  %-24s %s%%\n\n' "coverage" "$(jq -r '.confinement.coverage_pct' <<<"$report")"

printf 'CAPTURE SURFACE  (who can watch you right now)\n'
printf '  %-24s %s\n' "keyboard readers" "$(jq -r '.capture.keyboard | if length == 0 then "none" else join(", ") end' <<<"$report")"
for k in screen mic cam; do
  label="$k"
  [ "$k" = "mic" ] && label="microphone"
  [ "$k" = "cam" ] && label="camera"
  printf '  %-24s %s\n' "$label" \
    "$(jq -r --arg k "$k" '(.capture.av[$k].apps // []) | if length == 0 then "idle" else join(", ") end' <<<"$report")"
done
