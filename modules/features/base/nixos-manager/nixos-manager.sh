# NixOS Manager: collectors and actions. The brain behind the app
# (subsystems/app-design/quickshell/2026-08-17_style-guide.md: the CLI owns everything, the GUI is a
# face). Composed by nixos-manager.nix with main.sh (usage + dispatch) appended last, so
# every cmd_* below is defined by the time its case runs.
#
# Scope, and the boundary that matters: this tool answers "what is my system made of, and
# where has it been". It never updates anything. Bumping the flake lock belongs to Security Manager,
# which puts a candidate branch, a CVE scan and a quarantine clock in front of that moment.
# See subsystems/nixos-operations/plans/2026-08-17_nixos-manager-plan.md.
#
# Cost, measured on this machine 2026-08-17 with 338 generations:
#   generation list, everything but sizes    ~12 forks, under 100ms
#   closure sizes for all 338, batched       ONE fork, 2.76s   <- --sizes only, never default
# Every process here is an execve record in the LAUREL flight recorder that Security Manager
# displays, so the rule is batch or do not spawn. The naive shape of this collector is one
# `git log -1` and one `readlink` per generation, which is 676 processes to render a list.
# Everything below is written as one pass per FIELD across all generations, never one pass
# per generation.
#
# Read-only except gc/rollback/set-boot, which shell out to sudo and ask first.

PROFILES=/nix/var/nix/profiles
SYSTEM_PROFILE="$PROFILES/system"
CONFIG=/etc/nixos-manager/config.json
# Durable rev -> subject record. Machine state, deliberately NOT in the repo: it describes
# this machine's generations, so a re-clone must not change what they say. See
# cmd_record_subjects for why it exists at all.
SUBJECTS=/var/lib/nixos-manager/subjects.tsv

die() {
  echo "nixos-manager: $*" >&2
  exit 1
}

# Declared config, rendered by nixos-manager.nix. Absent config is not fatal: the defaults
# below are correct for this machine and the tool stays usable from a rescue shell.
cfg() {
  local key="$1" fallback="$2" v=""
  if [ -r "$CONFIG" ]; then
    v="$(jq -r --arg k "$key" '.[$k] // empty' "$CONFIG" 2>/dev/null || true)"
  fi
  [ -n "$v" ] && printf '%s' "$v" || printf '%s' "$fallback"
}

# The fallback is only reached when /etc/nixos-manager/config.json is missing, but the
# argument is evaluated either way: so a bare $HOME aborts the whole run under `set -u`
# (writeShellApplication) anywhere HOME is unset. The activation script is exactly that
# place, and record-subjects died there on every switch until this default was added.
flake_path() { cfg flake "${HOME:-}/nixos"; }

# ----------------------------------------------------------------- generations --------

# One pass per field across every generation, joined by generation number in a single jq.
#
# Fields and where each comes from, all root-free (`nixos-rebuild list-generations` wants a
# write lock on the system profile and so needs root to answer a read-only question):
#   number, store path, built   find -printf over the profile symlinks
#   label                       <gen>/nixos-version, batched into one grep
#   kernel                      <gen>/kernel symlink target, batched into one find
#   revision                    embedded in <gen>/sw/bin/nixos-version by
#                               system.configurationRevision (base/generations.nix)
#   subject                     that revision, from the durable record first (see
#                               cmd_record_subjects) and one `git log` of the flake second
#   size                        --sizes only; see the cost note in the header
#
# A generation whose store path was collected has no label, no kernel and no revision. It
# is reported with exists:false rather than dropped, because a boot menu entry you cannot
# boot is precisely the row you want to see.
gens_json() {
  local want_sizes="${1:-false}"
  local cur curnum booted links labels kernels revs subjects_file recorded_file sizes flake

  cur="$(readlink "$SYSTEM_PROFILE" 2>/dev/null || true)"   # system-<N>-link
  curnum="${cur#system-}"
  curnum="${curnum%-link}"
  # What is actually running, which is NOT the same as the profile default after a
  # `nixos-rebuild boot` or a switch that has not been rebooted into.
  booted="$(readlink -f /run/booted-system 2>/dev/null || true)"

  links="$(find "$PROFILES" -maxdepth 1 -name 'system-*-link' -printf '%f\t%l\t%T@\n' 2>/dev/null |
    sed -E 's|^system-([0-9]+)-link\t|\1\t|' || true)"

  labels="$(grep -a -H '.' "$PROFILES"/system-*-link/nixos-version 2>/dev/null |
    sed -E "s|^$PROFILES/system-([0-9]+)-link/nixos-version:|\1\t|" || true)"

  kernels="$(find "$PROFILES"/system-*-link/kernel -maxdepth 0 -printf '%p\t%l\n' 2>/dev/null |
    sed -E "s|^$PROFILES/system-([0-9]+)-link/kernel\t|\1\t|" |
    sed -E 's|\t.*-linux-([^/]+)/.*$|\t\1|' || true)"

  revs="$(grep -a -o -H 'configurationRevision":"[^"]*"' "$PROFILES"/system-*-link/sw/bin/nixos-version 2>/dev/null |
    sed -E "s|^$PROFILES/system-([0-9]+)-link/sw/bin/nixos-version:configurationRevision\":\"([^\"]*)\"\$|\1\t\2|" || true)"

  # The whole repo history in one call, --all so a generation built on an Security Manager candidate
  # branch still resolves. 660 commits cost 7ms; the per-generation shape costs 338 forks.
  #
  # This is the FALLBACK, not the source of truth. $SUBJECTS answers first (see
  # cmd_record_subjects); git only fills in revs that were never recorded.
  #
  # Written to a file and read back with --rawfile, NOT passed as --arg. Linux caps a single
  # argv entry at MAX_ARG_STRLEN (128 KiB) no matter how high ARG_MAX is, and this string is
  # the one input here that grows without bound: it scales with total history, and --all
  # multiplies it by every ref. Two archive tags took it from ~40 KiB to over the cap and
  # every generations call died with "Argument list too long": the whole page, not one row.
  flake="$(flake_path)"
  subjects_file="$(mktemp)"
  trap 'rm -f "$subjects_file"' RETURN
  git -C "$flake" log --all --format='%H%x09%s' >"$subjects_file" 2>/dev/null || true

  recorded_file="$SUBJECTS"
  [ -f "$recorded_file" ] || recorded_file=/dev/null

  sizes=""
  if [ "$want_sizes" = true ]; then
    sizes="$(nix path-info -S "$PROFILES"/system-*-link 2>/dev/null || true)"
  fi

  jq -n \
    --arg links "$links" \
    --arg labels "$labels" \
    --arg kernels "$kernels" \
    --arg revs "$revs" \
    --rawfile subjects "$subjects_file" \
    --rawfile recorded "$recorded_file" \
    --arg sizes "$sizes" \
    --arg curnum "$curnum" \
    --arg booted "$booted" '
    def rows($s): [$s | splits("\n") | select(length > 0) | split("\t")];
    def lookup($s): rows($s) | map(select(length >= 2) | {key: .[0], value: .[1]}) | from_entries;

    lookup($labels)   as $L |
    lookup($kernels)  as $K |
    lookup($revs)     as $R |
    lookup($subjects) as $S |
    lookup($recorded) as $Rec |
    lookup($sizes)    as $Z |
    { generations:
      ( [ rows($links)[]
          | select(length >= 3)
          | . as $r
          | ($R[$r[0]] // "") as $rev
          | ($rev | sub("-dirty$"; "")) as $bare
          | { number:  ($r[0] | tonumber),
              store:   $r[1],
              built:   ($r[2] | tonumber | floor),
              label:   ($L[$r[0]] // null),
              kernel:  ($K[$r[0]] // null),
              # The full revision, its short form, and whether the tree was dirty when it
              # was built. A dirty build is not reproducible from the commit alone and the
              # list says so rather than implying the commit describes it.
              rev:     (if $rev == "" then null else $bare end),
              dirty:   ($rev | endswith("-dirty")),
              # Record first, git second: git is fresher where it still has the commit,
              # and the record covers every rev git can no longer resolve at all.
              subject: (if $bare == "" then null else (($Rec + $S)[$bare] // null) end),
              size:    (if ($Z[$r[1]] // "") == "" then null else ($Z[$r[1]] | tonumber) end),
              # No label means the store path is gone: nothing under it can be read.
              exists:  (($L[$r[0]] // null) != null),
              current: ($r[0] == $curnum),
              booted:  ($booted != "" and $r[1] == $booted)
            } ]
        | sort_by(-.number) ) }'
}

# Record what each generation was built from, so a history rewrite cannot orphan it.
#
# THE PROBLEM. system.configurationRevision bakes a git rev into <gen>/sw/bin/nixos-version,
# which is an immutable store path. That makes every generation a POINTER INTO MUTABLE
# HISTORY. Rewrite one commit message and every rev from that point on dangles, the git join
# above finds nothing, and the whole list degrades to "(no commit recorded)". The store path
# cannot be edited to fix it, ever.
#
# WHY NOT A TAG. Keeping the pre-rewrite commits reachable under an archive tag does work,
# and it is what this machine did first. It is a bad trade: the tag is local-only, so the
# thing it protects dies on a re-clone; it inflates `git log --all` for every reader forever
# (that is what blew the MAX_ARG_STRLEN cap above); it needs a new name per rewrite or
# `git tag -f` silently destroys the mapping; and it pins a duplicate copy of history
# against GC. All of that to keep a pointer valid.
#
# THE FIX. Denormalize once. The subject is the thing anyone actually reads, and git is only
# the lookup table, so store the answer instead of the pointer. After a rev is recorded here
# nothing has to resolve, history can be rewritten freely, and the tags can be deleted.
#
# WHERE IT LIVES. /var/lib, not the repo. This describes THIS MACHINE's generations, so
# re-cloning the flake must not change what they say. Same shape as Disk Manager's health
# JSON: root writes it, the unprivileged app reads it.
#
# Sweeps every generation rather than only the newest, which makes it self-healing: a
# generation missed once is picked up on the next switch or boot, for as long as its commit
# still resolves. That window is the one real limit: a generation built and then orphaned by
# a rewrite before this ever ran cannot be recovered.
cmd_record_subjects() {
  [ "$(id -u)" = 0 ] || die "record-subjects writes $SUBJECTS and needs root"
  local flake tmp want known missing rev subj new=0

  flake="$(flake_path)"
  mkdir -p "$(dirname "$SUBJECTS")"
  tmp="$(mktemp)"
  trap 'rm -f "$tmp"' RETURN
  : >"$tmp"
  if [ -f "$SUBJECTS" ]; then cat "$SUBJECTS" >"$tmp"; fi

  # Every rev any generation claims, dirty suffix stripped: the commit is the same either
  # way, and the dirty flag is carried separately on the row.
  want="$(grep -a -o -h 'configurationRevision":"[^"]*"' \
            "$PROFILES"/system-*-link/sw/bin/nixos-version 2>/dev/null |
          sed -E 's/.*:"([^"]*)"$/\1/; s/-dirty$//' | sort -u || true)"
  known="$(cut -f1 "$tmp" | sort -u)"
  missing="$(comm -23 <(printf '%s\n' "$want") <(printf '%s\n' "$known"))"

  # safe.directory is required, not defensive: this runs as root from activation against a
  # repo owned by simmeringc, and git has refused that since 2.35.2 as "dubious ownership".
  # Without it every lookup below fails and the sweep records nothing at all.
  while read -r rev; do
    [ -n "$rev" ] || continue
    subj="$(git -C "$flake" -c safe.directory="$flake" log -1 --format=%s "${rev}^{commit}" 2>/dev/null)" || continue
    [ -n "$subj" ] || continue
    printf '%s\t%s\n' "$rev" "$subj" >>"$tmp"
    new=$((new + 1))
  done <<<"$missing"

  sort -o "$tmp" "$tmp"
  install -m 0644 "$tmp" "$SUBJECTS"
  printf 'recorded %d new, %d total in %s\n' "$new" "$(wc -l <"$SUBJECTS")" "$SUBJECTS"
}

cmd_generations() {
  local as_json=false want_sizes=false limit=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --json) as_json=true ;;
      --sizes) want_sizes=true ;;
      --limit) shift; limit="${1:-0}" ;;
      *) die "generations: unknown option $1" ;;
    esac
    shift
  done

  local out
  out="$(gens_json "$want_sizes")"
  [ "$limit" -gt 0 ] && out="$(jq --argjson n "$limit" '{generations: (.generations | .[0:$n])}' <<<"$out")"

  if $as_json; then
    jq -c . <<<"$out"
    return 0
  fi

  jq -r '.generations[]
    | [ (if .current then "*" else (if .booted then "b" else " " end) end),
        .number,
        (.built | strflocaltime("%Y-%m-%d %H:%M")),
        (.kernel // "-"),
        (if .exists then "" else "MISSING " end) + ((.subject // (.rev // "-")) + (if .dirty then " (dirty)" else "" end))
      ] | @tsv' <<<"$out" |
    while IFS=$'\t' read -r mark num when kern subj; do
      printf '%s %-5s %-17s %-9s %s\n' "$mark" "$num" "$when" "$kern" "$subj"
    done
}

# ----------------------------------------------------------------- store --------------

# Disk, and what a prune would take. The preview is computed HERE rather than shelled out
# to `nh clean --dry`, because nh needs root even to preview and a preview that prompts for
# a password is not a preview. The keep policy is replicated exactly (keep the newest N,
# and keep anything newer than the cutoff regardless), so the list shown is the list nh
# would remove when the button is pressed.
gc_preview() {
  local keep="$1" days="$2"
  local cutoff
  cutoff=$(( $(date +%s) - days * 86400 ))
  # Both floors apply, exactly as nh applies them: a generation survives if it is among the
  # newest `keep`, OR it was built inside the window, OR it is the current one. Only what
  # fails all three is doomed.
  gens_json false | jq -c --argjson keep "$keep" --argjson cutoff "$cutoff" --argjson days "$days" '
    (.generations | sort_by(-.number)) as $g
    | [ $g | to_entries[]
        | select(.key >= $keep)
        | .value
        | select(.built < $cutoff)
        | select(.current | not)
        | select(.booted | not) ] as $doomed
    | { total: ($g | length),
        keep: $keep,
        keep_since_days: $days,
        cutoff: $cutoff,
        remove: ($doomed | length),
        remove_list: [ $doomed[] | {number, built, label, subject} ] }'
}

# One df per filesystem rather than one for both: `df /nix /boot` collapses to a single row
# when they share a device, and a store page that silently drops /boot is worse than a
# second fork. Tagged by the path asked about, not by the mount point, because /nix is
# usually just `/`.
disk_json() {
  local path="$1" row
  row="$(df -B1 --output=size,used,avail,target "$path" 2>/dev/null | tail -n 1 || true)"
  jq -c -n --arg path "$path" --arg row "$row" '
    ($row | split(" +"; "") | map(select(length > 0))) as $f
    | if ($f | length) >= 4
      then { path: $path, mount: $f[3], size: ($f[0] | tonumber),
             used: ($f[1] | tonumber), avail: ($f[2] | tonumber) }
      else { path: $path, mount: null, size: null, used: null, avail: null }
      end'
}

cmd_store() {
  local as_json=false keep days
  [ "${1:-}" = "--json" ] && as_json=true
  keep="$(cfg gcKeep 20)"
  days="$(cfg gcKeepDays 30)"

  local nixdisk bootdisk preview out
  nixdisk="$(disk_json /nix 2>/dev/null || echo '{}')"
  bootdisk="$(disk_json /boot 2>/dev/null || echo '{}')"
  preview="$(gc_preview "$keep" "$days" 2>/dev/null || echo '{}')"

  out="$(jq -n --argjson nix "$nixdisk" --argjson boot "$bootdisk" --argjson gc "$preview" \
    '{ disks: [$nix, $boot], gc: $gc }')"

  if $as_json; then
    jq -c . <<<"$out"
    return 0
  fi
  # /boot is a 1 GB partition, so integer GB rounds it to "0 GB used of 0 GB". Switch units
  # below 10 GB rather than printing a number that says the ESP does not exist.
  jq -r 'def human:
           if . == null then "?"
           elif . >= 10737418240 then ((. / 1073741824) | floor | tostring) + " GB"
           elif . >= 1073741824  then (((. / 107374182) | floor) / 10 | tostring) + " GB"
           else ((. / 1048576) | floor | tostring) + " MB" end;
         .disks[] | select(.size != null)
         | "\(.path)\t\(.used | human) used of \(.size | human)"' <<<"$out"
  jq -r '"gc preview: keep \(.gc.keep // "?") newest and anything under \(.gc.keep_since_days // "?") days, would remove \(.gc.remove // 0) of \(.gc.total // 0)"' <<<"$out"
}

# ----------------------------------------------------------------- flake --------------

# The lock, not the world: this reads what is pinned and how old the pin is. It does NOT
# offer to update. A lock bump that skips Security Manager's candidate branch, CVE scan and
# quarantine clock defeats the whole update security model, so the app links there
# instead of growing a button (see the plan).
cmd_flake() {
  local as_json=false flake
  [ "${1:-}" = "--json" ] && as_json=true
  flake="$(flake_path)"

  local meta out
  meta="$(nix flake metadata --json "$flake" 2>/dev/null || echo '{}')"
  # `$roots | index(.key)` looks right and is not: inside index(), `.` is $roots, so .key
  # indexes an array with a string and the whole collector dies. Bind the entry first.
  out="$(jq -c --argjson now "$(date +%s)" '
    (.locks.nodes // {}) as $n
    | ($n.root.inputs // {} | keys) as $roots
    | { revision: (.revision // .dirtyRevision // null),
        inputs: [ $n | to_entries[]
                  | select(.key != "root")
                  | select(.value.locked != null)
                  | . as $e
                  | { name: .key,
                      direct: (($roots | index($e.key)) != null),
                      type: (.value.locked.type // "?"),
                      owner: (.value.original.owner // null),
                      repo: (.value.original.repo // null),
                      ref: (.value.original.ref // null),
                      rev: (.value.locked.rev // .value.locked.narHash // null),
                      last_modified: (.value.locked.lastModified // null),
                      age_days: (if .value.locked.lastModified
                                 then (($now - .value.locked.lastModified) / 86400 | floor)
                                 else null end) } ]
                | sort_by(.name) }' <<<"$meta" 2>/dev/null || echo '{"inputs":[]}')"

  if $as_json; then
    printf '%s\n' "$out"
    return 0
  fi
  jq -r '.inputs[] | [(if .direct then "*" else " " end), .name, (.rev // "?" | .[0:12]),
                      ((.age_days | tostring) + "d")] | @tsv' <<<"$out" |
    while IFS=$'\t' read -r mark name rev age; do
      printf '%s %-16s %-14s %s\n' "$mark" "$name" "$rev" "$age"
    done
}

# ----------------------------------------------------------------- overview -----------

# The rollup the app's first page renders. Cheap on purpose: no closure sizes, no
# flake evaluation beyond reading the lock.
cmd_overview() {
  local as_json=false
  [ "${1:-}" = "--json" ] && as_json=true

  local store flake out
  store="$(cmd_store --json 2>/dev/null || echo '{}')"
  flake="$(cmd_flake --json 2>/dev/null || echo '{}')"

  # The generation list arrives on STDIN, never as --argjson. 333 generations is roughly
  # 90 KB of JSON and passing that as an argument blows ARG_MAX: `jq: Argument list too
  # long`. Only the small collectors go in as arguments.
  out="$(gens_json false 2>/dev/null | jq --argjson s "$store" --argjson f "$flake" '
    (.generations // []) as $gens
    | { generations: { total: ($gens | length),
                       current: ($gens | map(select(.current)) | first),
                       booted:  ($gens | map(select(.booted))  | first),
                       missing: ($gens | map(select(.exists | not)) | length),
                       oldest_built: ($gens | map(.built) | min),
                       newest_built: ($gens | map(.built) | max) },
        store: ($s.disks // []),
        gc: ($s.gc // {}),
        flake: { revision: ($f.revision // null),
                 inputs: (($f.inputs // []) | length),
                 stalest: (($f.inputs // []) | map(select(.age_days != null))
                           | sort_by(-.age_days) | first) },
        # The app never asks whether an update is due. Security Manager owns that question, and
        # this field exists only so the Flake page can say where to go.
        updates_owner: "security-manager" }')"

  if $as_json; then
    jq -c . <<<"$out"
    return 0
  fi
  jq -r '"generations: \(.generations.total) (current \(.generations.current.number // "?"), \(.generations.missing) missing)",
         "flake:       \(.flake.inputs) inputs, stalest \(.flake.stalest.name // "?") at \(.flake.stalest.age_days // "?")d",
         "gc preview:  would remove \(.gc.remove // 0)"' <<<"$out"
}

# ----------------------------------------------------------------- actions ------------

link_for() {
  local n="$1"
  [ -e "$PROFILES/system-$n-link" ] || die "no such generation: $n"
  printf '%s' "$PROFILES/system-$n-link"
}

current_num() {
  local c
  c="$(readlink "$SYSTEM_PROFILE" 2>/dev/null || true)"
  c="${c#system-}"
  printf '%s' "${c%-link}"
}

# nvd against the current generation by default, which is the comparison anyone actually
# wants. Two arguments compare any pair.
cmd_diff() {
  local a b
  if [ $# -eq 1 ]; then
    a="$(current_num)"
    b="$1"
  elif [ $# -eq 2 ]; then
    a="$1"
    b="$2"
  else
    die "usage: nixos-manager diff [<from>] <to>"
  fi
  [ -n "$a" ] || die "cannot resolve the current generation"
  nvd diff "$(link_for "$a")" "$(link_for "$b")"
}

# Both of these need root and both change what the machine boots into, so both confirm.
# The app routes them through a terminal rather than running them itself, for exactly
# this reason (2026-08-17_style-guide.md).
switch_to() {
  local n="$1" mode="$2" verb="$3"
  local link
  link="$(link_for "$n")"
  echo "nixos-manager: generation $n"
  echo "  $(readlink -f "$link")"
  echo
  printf 'This will %s. Type the generation number to confirm: ' "$verb"
  local answer=""
  read -r answer
  [ "$answer" = "$n" ] || die "not confirmed (expected $n, got '${answer:-}')"

  sudo nix-env -p "$SYSTEM_PROFILE" --switch-generation "$n"
  sudo "$SYSTEM_PROFILE/bin/switch-to-configuration" "$mode"
  echo "nixos-manager: done."
}

cmd_rollback() {
  [ $# -eq 1 ] || die "usage: nixos-manager rollback <generation>"
  switch_to "$1" switch "activate generation $1 now and make it the boot default"
}

cmd_set_boot() {
  [ $# -eq 1 ] || die "usage: nixos-manager set-boot <generation>"
  switch_to "$1" boot "make generation $1 the boot default WITHOUT activating it now"
}

# Pruning stays a deliberate manual act (base/nix.nix: nix.gc.options is empty on purpose,
# so no timer ever deletes a generation). This does not change that policy, it just makes
# the manual act one command with the consequence shown first.
cmd_gc() {
  local keep days dry=false
  keep="$(cfg gcKeep 20)"
  days="$(cfg gcKeepDays 30)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry) dry=true ;;
      --keep) shift; keep="${1:-20}" ;;
      --keep-since) shift; days="${1:-30}" ;;
      *) die "gc: unknown option $1" ;;
    esac
    shift
  done

  local preview n
  preview="$(gc_preview "$keep" "$days")"
  n="$(jq -r '.remove' <<<"$preview")"

  echo "nixos-manager: keep the $keep newest, and keep anything built in the last $days days."
  jq -r '.remove_list[] | "  - \(.number)  \(.built | strflocaltime("%Y-%m-%d"))  \(.subject // .label // "?")"' <<<"$preview" | head -n 40
  [ "$n" -gt 40 ] && echo "  ... and $((n - 40)) more"
  echo
  echo "would remove $n of $(jq -r '.total' <<<"$preview") generations."

  if $dry; then
    echo "(dry run, nothing removed)"
    return 0
  fi
  [ "$n" -gt 0 ] || { echo "nothing to do."; return 0; }

  printf 'Type REMOVE to delete these %s generations: ' "$n"
  local answer=""
  read -r answer
  [ "$answer" = "REMOVE" ] || die "not confirmed"

  # nh owns the deletion: it handles the system profile, the Home Manager profile and the
  # user profiles in one pass, which hand-rolled nix-env calls do not.
  nh clean all --keep "$keep" --keep-since "${days}d"
}

# ----------------------------------------------------------------- lookups ------------

# Thin wrappers, deliberately. These tools are good and reimplementing them in QML would
# be worse; the app launches them (see the plan).
cmd_search() {
  [ $# -ge 1 ] || die "usage: nixos-manager search <term>"
  nh search "$@"
}

cmd_locate() {
  [ $# -ge 1 ] || die "usage: nixos-manager locate <file>"
  command -v nix-locate >/dev/null 2>&1 ||
    die "nix-locate not on PATH; is my.nixos-management.index.enable set?"
  # The index is built by a weekly timer. Say so rather than printing an empty result,
  # which reads as "no package provides this".
  nix-locate --top-level --minimal --whole-name "$@" 2>&1 ||
    die "nix-locate failed; the index may not have been built yet (systemctl --user start nix-index)"
}

cmd_why() {
  [ $# -ge 1 ] || die "usage: nixos-manager why <store-path-or-package>"
  nix why-depends --precise "$SYSTEM_PROFILE" "$1" 2>&1
}

cmd_tree() {
  command -v nix-tree >/dev/null 2>&1 || die "nix-tree not on PATH"
  nix-tree "${1:-$SYSTEM_PROFILE}"
}

# ----------------------------------------------------------------- gui ----------------

# Idempotent, for the 2026-08-17_style-guide.md reason: closing the window must end the
# process, and the running check must use Quickshell's own registry rather than pgrep,
# which matches the shell running the check and makes the app look permanently open.
# One tab-separated line for the Noctalia bar capsule (plugin/Main.qml), in this order:
#
#   running  total  current  booted  missing  prunable  freePct
#
# With --live-only, just `running` on its own line.
#
# This exists so the plugin needs NOTHING on its PATH but this binary. A bar plugin runs
# inside noctalia-shell, a systemd user service, and privacy-indicator.nix writes down why
# that PATH may not be assumed to hold anything beyond /run/current-system/sw/bin. The
# earlier cut of the plugin piped `overview --json` into its own jq and so quietly depended
# on jq being reachable from the bar; jq is in THIS closure, so here it always is. It is
# also just the house rule: the CLI is the brain and the GUI is a face, so a new surface
# starts as a subcommand and the widget is written against it.
#
# `running` is whether the app window is up, asked of Quickshell's instance registry rather
# than pgrep for the reason cmd_gui gives. It comes first deliberately: it is the one field
# that still has a value when the rest cannot be read, so a failed overview emits the
# liveness bit and then nothing, which the widget reads as "app known, state unknown"
# instead of throwing the whole line away.
#
# -1 for freePct means the store filesystem could not be measured. Everything else defaults
# to 0, so a partial overview degrades to zeros rather than to an error.
cmd_barstate() {
  local running=0
  if command -v qs >/dev/null 2>&1 &&
    qs -c nixos-manager list 2>/dev/null | grep -q 'Process ID:'; then
    running=1
  fi
  # --live-only answers just the cheap half. The widget asks for it every ten seconds,
  # because a window opening is worth noticing promptly, and asks for the whole line only
  # every ten minutes, because the overview costs ~0.4s and its numbers change when the
  # system is rebuilt. One subcommand with two shapes rather than two subcommands: the
  # widget already distinguishes them by field count, and the usage text stays one line.
  if [ "${1:-}" = "--live-only" ]; then
    printf '%s\n' "$running"
    return 0
  fi
  printf '%s\t' "$running"
  # `|| true` twice over: errexit plus pipefail would otherwise make a failed overview
  # kill the whole command, taking the liveness bit that already printed with it.
  { cmd_overview --json 2>/dev/null || true; } | jq -r '
    (.generations // {}) as $g
    | (.gc // {}) as $c
    | ([.store[]? | select(.path == "/nix")][0] // {}) as $s
    | [ ($g.total // 0),
        ($g.current.number // 0),
        ($g.booted.number // 0),
        ($g.missing // 0),
        ($c.remove // 0),
        (if (($s.size // 0) > 0) then (100 * $s.avail / $s.size | floor) else -1 end)
      ] | @tsv' 2>/dev/null || true
}

cmd_gui() {
  command -v qs >/dev/null 2>&1 ||
    die "quickshell (qs) not on PATH; is my.nixos-management.enable wired and switched?"
  if qs -c nixos-manager list 2>/dev/null | grep -q 'Process ID:'; then
    local id=""
    if command -v niri >/dev/null 2>&1; then
      id="$(niri msg --json windows 2>/dev/null |
        jq -r 'first(.[] | select(.app_id == "org.quickshell" and .title == "NixOS Manager") | .id) // empty' 2>/dev/null || true)"
    fi
    if [ -n "$id" ]; then
      niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
      return 0
    fi
    echo "nixos-manager: already running." >&2
    return 0
  fi
  qs -c nixos-manager -d
}
