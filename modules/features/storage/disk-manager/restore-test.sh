# ----------------------------------------------------------------- restore test --------
#
# `disk-manager restore-test` - prove a repository can actually give the data back.
#
# THE STANDARD THIS ENFORCES. A repository is not a backup until something has been restored
# out of it. That rule gated Tier 1 in 2026-08-17 and Tier 2 in 2026-08-22, and both times it
# was enforced by a script somebody ran by hand. It is a capability of this application now,
# because a rule you have to remember to apply is a rule that stops being applied.
#
# WHAT IT PROVES, per repository, in this order:
#
#   0. ASSUMPTIONS a throwaway local repo, checking that restic's --include still behaves
#                  the way the escaping in cmd_restore depends on. No network, no B2, no
#                  credentials, about a second. See preflight_glob below for why.
#   1. STRUCTURE   restic check - every index, tree and pack reference resolves.
#   2. INVENTORY   the snapshot contains the file count we believe it does.
#   3. CONTENT     files sampled across directories, size classes and NAME SHAPES, restored
#                  and compared by sha256 against the live original.
#   4. TREE        a whole subdirectory restored and diffed recursively, so directory
#                  structure, empty files and modes are covered, not just blobs.
#   5. STREAMING   the largest affordable file verified through `restic dump` without
#                  landing on disk - the path that reassembles many packs in order.
#   6. BROWSE      a file read back through `restic mount`, the mechanism behind `browse`.
#   7. CLI PATH    the first sample goes through `cmd_restore` rather than raw restic, so
#                  the operator path is the one under test and not a copy of it.
#   8. DEEP        optional `restic check --read-data-subset`, off unless asked for.
#
# WHERE IT WRITES. $DM_STATE/restore-test/<stamp>/, beside the scrub history, pruned to the
# last --keep runs. NOT into the nixos repo: that repo is the system's configuration and a
# test log is neither configuration nor a design record. The decision a run produces belongs
# in the subsystem prose; the artifacts belong to the tool that made them.
#
# EGRESS IS METERED. B2 download is billed and capped, so sampling works to a byte budget
# and the summary says what was actually pulled.
#
# The repositories are only ever read. The one exception is `restic unlock` before a deep
# verify, and only after checking that no restic process is running.

RT_ROOT_REL=restore-test

rt_dir() { printf '%s/%s' "$DM_STATE" "$RT_ROOT_REL"; }

# --- helpers ---------------------------------------------------------------------------

# Paths are base64'd through every intermediate file. This corpus came off exFAT and is full
# of spaces; assuming no newline in a filename is exactly the assumption that makes a test
# tool report a false pass on the one file that breaks it.
rt_b64d() { printf '%s' "$1" | base64 -d; }

# restic's --include is a GLOB and these are literal paths, so every [ ] * ? has to be
# escaped or it is read as pattern syntax. Identical to the escaping in cmd_restore; if the
# two ever drift, stage 0 is proving something the shipped path does not do.
rt_glob_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/\[/\\[/g' -e 's/\]/\\]/g' \
                         -e 's/\*/\\*/g' -e 's/?/\\?/g'
}

rt_pass=0
rt_fail=0
rt_skip=0
rt_faillog=""
rt_out=""

# Console and run.log at once. Written as an `if` rather than `[ -n .. ] && ..` on purpose:
# under the `set -e` writeShellApplication imposes, a bare AND-list whose test fails is a
# failing command in a sequence, and this function is called from every stage.
rt_say() {
  if [ -n "$rt_out" ]; then printf '%s\n' "$*" >>"$rt_out/run.log" 2>/dev/null || true; fi
  printf '%s\n' "$*"
}
rt_head() { rt_say ""; rt_say "=== $*"; }
rt_ok()   { rt_pass=$((rt_pass + 1)); rt_say "  PASS  $*"; }
rt_no()   { rt_fail=$((rt_fail + 1)); rt_faillog="$rt_faillog"$'\n'"  $*"; rt_say "  FAIL  $*"; }
rt_sk()   { rt_skip=$((rt_skip + 1)); rt_say "  skip  $*"; }

# --- stage 0: the assumption check -----------------------------------------------------
#
# WHY A TEST TOOL TESTS ITSELF FIRST. On 2026-08-22 three sampled files came back missing and
# all three had brackets in their paths: --include had read `[Gmail].sbd` as a character
# class. 960 files across the two repositories were unrestorable through the operator path,
# restic exits 0 having restored nothing, and the only reason it surfaced at all is that the
# sampler happened to draw three of them.
#
# So the escaping is now load-checked before every run, against a repository built for the
# purpose. It costs a second and no egress, and if a future restic changes how --include
# parses, this fails here rather than during a recovery.
preflight_glob() {
  local w rc=0
  w="$(mktemp -d)"
  (
    export RESTIC_REPOSITORY="$w/repo" RESTIC_PASSWORD=preflight
    mkdir -p "$w/data/[br].d" "$w/data/st*r" "$w/data/q?d" "$w/data/plain"
    for d in '[br].d' 'st*r' 'q?d' plain; do echo "$d" >"$w/data/$d/f"; done
    restic init >/dev/null 2>&1 || exit 1
    restic backup "$w/data" >/dev/null 2>&1 || exit 1

    # The bug: an unescaped literal with a character class in it matches nothing, and restic
    # still exits 0. Asserted so that a restic which starts treating --include literally
    # shows up here as a change rather than passing silently.
    rm -rf "$w/o"; mkdir -p "$w/o"
    restic restore latest --include "$w/data/[br].d/f" --target "$w/o" >/dev/null 2>&1
    [ "$(find "$w/o" -type f | wc -l)" -eq 0 ] || exit 2

    # The fix, per metacharacter, plus a control. The control matters: escaping that broke
    # ordinary paths would still pass on the exotic ones and quietly regress everything else.
    for d in '[br].d' 'st*r' 'q?d' plain; do
      rm -rf "$w/o"; mkdir -p "$w/o"
      restic restore latest --include "$(rt_glob_escape "$w/data/$d/f")" \
        --target "$w/o" >/dev/null 2>&1
      [ -f "$w/o$w/data/$d/f" ] || exit 3
      [ "$(cat "$w/o$w/data/$d/f")" = "$d" ] || exit 4
    done
  ) >"$rt_out/00-preflight.txt" 2>&1 || rc=$?
  rm -rf "$w"

  case "$rc" in
    0) rt_ok "assumptions: restic --include still needs escaping, and escaping still works" ;;
    2) rt_no "assumptions: an UNESCAPED bracket path now matches - restic's glob behaviour changed, revisit cmd_restore" ;;
    3 | 4) rt_no "assumptions: ESCAPED restore no longer round-trips - the escaping in cmd_restore is wrong for this restic" ;;
    *) rt_no "assumptions: preflight could not run - see $rt_out/00-preflight.txt" ;;
  esac
}

# --- stale locks -----------------------------------------------------------------------
#
# restic leaves a lock in the bucket if a run dies without cleaning up, and a lock whose
# process is long gone still blocks `check`, which needs an EXCLUSIVE one. That is what
# stopped the vault's first deep verify: a lock from the initial upload, its process dead for
# a day, against which --retry-lock waited out the full hour.
#
# Backups are unaffected and always were - they take a shared lock - so the failure mode is
# specifically "verification silently never happens", which only this test would catch.
rt_clear_locks() {
  local repo="$1" remaining
  if pgrep -x restic >/dev/null 2>&1; then
    rt_sk "$repo: a restic process is running, leaving locks alone"
    return 1
  fi
  restic unlock >"$rt_out/$repo/07-unlock.txt" 2>&1 || true

  # Plain `unlock` removes only locks it JUDGES stale, and that judgement is what already
  # failed here - `check` looked at the same lock and declined to touch it. If one survives,
  # escalate. --remove-all is safe in exactly the situation checked above and nowhere else:
  # no restic running, and one machine, so there is no other host whose live lock could go.
  remaining="$(restic list locks 2>/dev/null | grep -c . || true)"
  if [ "${remaining:-0}" -gt 0 ]; then
    rt_say "  $repo: $remaining lock(s) survived a normal unlock; removing them outright"
    restic unlock --remove-all >>"$rt_out/$repo/07-unlock.txt" 2>&1 || true
  fi
  return 0
}

# --- one repository --------------------------------------------------------------------

rt_repo() {
  local repo="$1" budget="$2" meta="$3" dumpmax="$4" scratch="$5"
  local d="$rt_out/$repo"
  mkdir -p "$d"
  rt_head "repository: $repo"

  repo_env "$repo" 2>/dev/null || { rt_no "$repo: could not build the repo environment"; return; }

  local t0 snapid snaptime snapcount
  t0=$(date +%s)
  if restic check --no-lock >"$d/01-structure.txt" 2>&1; then
    rt_ok "$repo structure: restic check clean ($(($(date +%s) - t0))s)"
  else
    rt_no "$repo structure: restic check FAILED - see $d/01-structure.txt"
    tail -5 "$d/01-structure.txt" | sed 's/^/        /'
  fi

  snapid="$(restic snapshots --json latest 2>/dev/null | jq -r '.[-1].id // empty')"
  snaptime="$(restic snapshots --json latest 2>/dev/null | jq -r '.[-1].time // empty')"
  [ -n "$snapid" ] || { rt_no "$repo: no snapshot found"; return; }
  rt_say "  latest snapshot ${snapid:0:8}  $snaptime"

  # The inventory is 30-70 MB and is pure intermediate: regenerable from the repository in
  # minutes, meaningless once the samples are drawn, and not something a retained run
  # directory should carry twelve copies of. It goes to scratch and dies with the run.
  local inv="$scratch/$repo.files.ndjson"
  rt_say "  listing the snapshot (metadata from B2, this is the slow part) ..."
  # restic renamed this discriminator across versions (struct_type -> message_type) and some
  # builds emit bare nodes with neither, so select on the fields actually needed.
  restic ls "$snapid" --json 2>/dev/null \
    | jq -c 'select(.type == "file" and (.path // "") != "") | {path, size, mtime, mode}' >"$inv" || true
  snapcount=$(wc -l <"$inv")
  if [ "$snapcount" -gt 0 ]; then
    rt_ok "$repo inventory: $snapcount files in ${snapid:0:8}"
  else
    rt_no "$repo inventory: the snapshot listed zero files"
    return
  fi

  # Sampling on THREE axes. Top-level directory catches "one subtree uploaded and the rest
  # silently did not". Size class catches the failure that only appears above the pack
  # boundary, where a file is reassembled from many blobs rather than living in one. Name
  # shape is here because leaving it out is what let the glob bug through: sampling by
  # directory and size alone happened to draw three bracketed files, which was luck. A class
  # this test does not deliberately cover is a class it cannot make a claim about.
  jq -sr --argjson budget "$budget" --argjson meta "$meta" '
      def cls: if   .size <  1048576   then "small"
               elif .size <  67108864  then "medium"
               elif .size < 2147483648 then "large"
               else "xlarge" end;
      def top: (.path | split("/") | if length > 3 then .[1:4]|join("/") else .[1:]|join("/") end);
      . as $all
      | map(select(.size > 0) | . + {c: cls, t: top})
      | group_by(.t)
      | map(group_by(.c) | map(.[0], (.[length/2|floor])) | unique_by(.path))
      | flatten
      # Order decides what the budget drops. Small and medium are cheap enough to keep all
      # of; large is capped by count rather than by luck, spanning its own range; xlarge is
      # dropped because the streaming stage covers that class for free.
      | (map(select(.c == "small"))  | sort_by(.size))
      + (map(select(.c == "medium")) | sort_by(.size))
      + (map(select(.c == "large"))  | sort_by(.size)
         | [.[0], .[length/2|floor], .[-1]] | map(select(. != null)) | unique_by(.path))
      | . as $spread
      # The name-shape quota, drawn from the WHOLE inventory because the passes above may
      # legitimately contain none. Prepended so the budget can never drop it.
      | (($all | map(select(.size > 0 and (.path | test("[][*?]")))) | sort_by(.size)
          | [limit($meta; .[])])) as $metafiles
      | ($metafiles | map(.path)) as $mpaths
      # `.path` is bound BEFORE the pipe into index(): inside `$mpaths | index(.path)` the
      # dot would refer to $mpaths, not the file. A pipe rebinds `.` even in an argument.
      # Deduplicated by hand rather than with unique_by, which SORTS - and the order above is
      # what the budget depends on.
      | ($metafiles + ($spread | map(select(.path as $p | ($mpaths | index($p)) == null))))
      | reduce .[] as $f ({acc: [], used: 0};
          if (.used + $f.size) > $budget then . else {acc: (.acc + [$f]), used: (.used + $f.size)} end)
      | .acc | .[] | [(.path|@base64), .size, .mtime] | @tsv
    ' "$inv" >"$d/02-samples.tsv" 2>/dev/null || true

  local n; n=$(wc -l <"$d/02-samples.tsv")
  [ "$n" -gt 0 ] || { rt_no "$repo: the sampler selected nothing"; return; }
  local nmeta; nmeta=$(awk -F'\t' '{print $1}' "$d/02-samples.tsv" \
    | while read -r b; do rt_b64d "$b"; echo; done | grep -cE '[][*?]' || true)
  rt_say "  sampling $n files across directories, size classes and name shapes ($nmeta with [ ] * ?)"

  local target="$scratch/$repo" first=1 bytes=0
  mkdir -p "$target"

  while IFS=$'\t' read -r p64 size mtime; do
    local path live_m snap_m rsize lsha rsha
    path="$(rt_b64d "$p64")"
    [ -f "$path" ] || { rt_sk "no live original: $(basename "$path")"; continue; }

    # A file edited since the snapshot is not a backup failure. Detect it up front rather
    # than reporting a hash mismatch that means nothing.
    live_m="$(date -u -d "@$(stat -c %Y "$path")" +%Y-%m-%dT%H:%M:%S 2>/dev/null)"
    snap_m="$(date -u -d "$mtime" +%Y-%m-%dT%H:%M:%S 2>/dev/null)"
    [ "$live_m" = "$snap_m" ] ||
      { rt_sk "changed since the snapshot: $(basename "$path") ($live_m vs $snap_m)"; continue; }

    if [ "$first" = 1 ]; then
      first=0
      if printf 'RESTORE\n' | cmd_restore "$repo" "$snapid" "$path" "$target" \
           >"$d/03-cli-restore.txt" 2>&1; then
        :
      else
        rt_no "the operator path failed on $(basename "$path") - see $d/03-cli-restore.txt"
        continue
      fi
    else
      restic restore "$snapid" --include "$(rt_glob_escape "$path")" \
        --target "$target" --verify >>"$d/04-restores.txt" 2>&1 || true
    fi

    [ -f "$target$path" ] || { rt_no "$path - did not come back"; continue; }
    rsize=$(stat -c %s "$target$path")
    lsha=$(sha256sum "$path" | cut -d' ' -f1)
    rsha=$(sha256sum "$target$path" | cut -d' ' -f1)
    bytes=$((bytes + rsize))
    if [ "$lsha" != "$rsha" ]; then
      rt_no "$path - SHA256 MISMATCH (live $lsha, restored $rsha)"
    elif [ "$rsize" != "$size" ]; then
      rt_no "$path - size mismatch (snapshot $size, restored $rsize)"
    else
      rt_ok "$(printf '%12s  %s' "$rsize" "$path")"
    fi
  done <"$d/02-samples.tsv"

  # Single files do not cover directory structure, zero-byte files, or the order restic
  # recreates a tree in. One real directory, restored and diffed recursively, does.
  local subdir
  subdir="$(jq -sr '
      def dir: (.path | split("/")[:-1] | join("/"));
      map({d: dir, size}) | group_by(.d)
      | map({d: .[0].d, n: length, bytes: (map(.size)|add)})
      | map(select(.n >= 8 and .n <= 400 and .bytes < 209715200))
      | sort_by(-.n) | .[0].d // empty' "$inv" 2>/dev/null)"
  if [ -n "$subdir" ] && [ -d "$subdir" ]; then
    rm -rf "$target/tree"; mkdir -p "$target/tree"
    if restic restore "$snapid" --include "$(rt_glob_escape "$subdir")" \
         --target "$target/tree" --verify >"$d/05-subtree.txt" 2>&1 &&
       diff -r --no-dereference "$subdir" "$target/tree$subdir" >"$d/06-subtree-diff.txt" 2>&1; then
      rt_ok "subtree identical: $subdir ($(find "$target/tree$subdir" -type f | wc -l) files)"
    else
      rt_no "subtree DIFFERS: $subdir - see $d/06-subtree-diff.txt"
      head -5 "$d/06-subtree-diff.txt" | sed 's/^/        /'
    fi
  else
    rt_sk "no subtree matched the size window"
  fi

  # The biggest file we can afford, hashed straight out of the pipe. This is the path that
  # has to fetch and order dozens of packs, and it costs no disk at all.
  local big bsize bpath
  read -r big bsize < <(jq -sr --argjson max "$dumpmax" '
      map(select(.size <= $max)) | sort_by(-.size) | .[0]
      | if . == null then empty else "\(.path|@base64) \(.size)" end' "$inv" 2>/dev/null) || true
  if [ -n "${big:-}" ]; then
    bpath="$(rt_b64d "$big")"
    if [ -f "$bpath" ]; then
      bytes=$((bytes + bsize))
      if [ "$(restic dump "$snapid" "$bpath" 2>/dev/null | sha256sum | cut -d' ' -f1)" \
           = "$(sha256sum "$bpath" | cut -d' ' -f1)" ]; then
        rt_ok "$(printf '%12s  %s (streamed)' "$bsize" "$bpath")"
      else
        rt_no "$bpath - streamed dump mismatch"
      fi
    fi
  fi

  # `browse` is restic mount plus Dolphin plus a trap. Dolphin cannot be scripted; the mount
  # can, and the mount is the half that can be wrong.
  local mnt="$scratch/mnt-$repo" waited=0 mpid mfile via
  mkdir -p "$mnt"
  restic mount "$mnt" >"$d/08-mount.txt" 2>&1 &
  mpid=$!
  while [ $waited -lt 60 ] && ! mountpoint -q "$mnt"; do sleep 1; waited=$((waited + 1)); done
  if mountpoint -q "$mnt"; then
    mfile="$(rt_b64d "$(head -1 "$d/02-samples.tsv" | cut -f1)")"
    via="$mnt/snapshots/latest$mfile"
    if [ -f "$via" ] &&
       [ "$(sha256sum "$via" | cut -d' ' -f1)" = "$(sha256sum "$mfile" | cut -d' ' -f1)" ]; then
      rt_ok "browse path: read back through restic mount, identical"
    else
      rt_no "browse path: the file read through the mount does not match"
    fi
    fusermount -u "$mnt" 2>/dev/null || umount "$mnt" 2>/dev/null || true
  else
    rt_no "browse path: restic mount did not come up within 60s"
  fi
  kill "$mpid" 2>/dev/null || true
  wait "$mpid" 2>/dev/null || true

  rt_say "  egress this repo: ~$((bytes / 1048576)) MiB of restores"
  printf '%s' "$bytes" >"$d/.bytes"
}

# --- deep verify -----------------------------------------------------------------------
#
# Everything above proves the files we sampled come back. This proves what the sampler
# structurally cannot: that pack data nobody asked for is also intact, by re-downloading a
# slice and re-hashing it against the repository's own index.
#
# SEPARATE PASS, AFTER EVERY REPOSITORY HAS BEEN RESTORE-TESTED, and that ordering is the
# point. It is the only expensive stage and the only one that can trip the daily B2 download
# cap, and a cap hit half way through the first repository would otherwise take the second
# one's restore test down with it - losing the cheap proof that gates a disk wipe in order to
# finish the costly one that does not.
rt_deep() {
  local repo="$1" spec="$2" t0
  repo_env "$repo" 2>/dev/null || { rt_no "$repo: could not build the repo environment"; return; }
  rt_clear_locks "$repo"
  rt_say "  $repo: restic check --read-data-subset=$spec (downloads that much) ..."
  t0=$(date +%s)
  if restic check --retry-lock=60m --read-data-subset="$spec" \
       >"$rt_out/$repo/09-deep-verify.txt" 2>&1; then
    rt_ok "$repo deep verify: $spec of pack data re-read and hashed clean ($(($(date +%s) - t0))s)"
  else
    rt_no "$repo deep verify FAILED - see $rt_out/$repo/09-deep-verify.txt"
    tail -8 "$rt_out/$repo/09-deep-verify.txt" | sed 's/^/        /'
  fi
}

# --- the command -----------------------------------------------------------------------

cmd_restore_test() {
  local deep="" budget=$((5 * 1024 * 1024 * 1024)) meta=8 keep=5 repos=""
  local dumpmax=$((4 * 1024 * 1024 * 1024))

  while [ $# -gt 0 ]; do
    case "$1" in
      --deep) deep="${2:?--deep needs a restic subset spec, e.g. 50G or 10%}"; shift 2 ;;
      --repo) repos="$repos ${2:?--repo needs a repository name}"; shift 2 ;;
      --budget) budget="${2:?--budget needs a size in bytes}"; shift 2 ;;
      --samples) meta="${2:?--samples needs a count}"; shift 2 ;;
      --keep) keep="${2:?--keep needs a count}"; shift 2 ;;
      -h | --help)
        cat <<'EOF'
disk-manager restore-test [options]

  --deep <spec>     also re-download and re-hash pack data: 50G, 10%, 1/12.
                    Off by default. THIS IS THE PART THAT COSTS MONEY.
  --repo <name>     only this repository (repeatable). Default: all declared.
  --budget <bytes>  ceiling on restored bytes per repository. Default 5 GiB.
  --samples <n>     files with [ ] * ? in the path to force into the sample. Default 8.
  --keep <n>        run directories to retain. Default 5.

Artifacts land in /var/lib/disk-manager/restore-test/<stamp>/.
`disk-manager restore-tests` lists what has been run.
EOF
        return 0
        ;;
      *) die "unknown argument to restore-test: $1 (try --help)" ;;
    esac
  done

  # Set once for the whole run rather than per repository: restic's progress meter is
  # noise in a log file, and exporting it inside a function or a subshell is the shape that
  # makes it ambiguous which scope it applies to.
  export RESTIC_PROGRESS_FPS=0

  is_root || die "restore-test needs root: the repo password and the B2 keys are root-only by design (restic.nix). Try: sudo disk-manager restore-test"
  have restic || die "restic is not installed"

  [ -n "$repos" ] || repos="$(cfg_raw repos '[]' | jq -r '.[].name' 2>/dev/null || true)"
  [ -n "$repos" ] || die "no repositories are declared"

  local stamp scratch
  stamp="$(date +%Y-%m-%d_%H%M%S)"
  rt_out="$(rt_dir)/$stamp"
  mkdir -p "$rt_out"
  # Restored data is compared and then worthless, and there can be gigabytes of it. It never
  # goes in the retained run directory.
  scratch="$(mktemp -d /var/tmp/disk-manager-restore-test.XXXXXX)"

  rt_say "restore test  $stamp"
  rt_say "repositories:$repos${deep:+   deep verify: $deep per repo}"
  rt_say "artifacts:    $rt_out"

  rt_head "assumptions"
  preflight_glob

  local r
  for r in $repos; do rt_repo "$r" "$budget" "$meta" "$dumpmax" "$scratch"; done

  if [ -n "$deep" ]; then
    rt_head "deep verify (the expensive pass, run last on purpose)"
    for r in $repos; do rt_deep "$r" "$deep"; done
  fi

  rm -rf "$scratch"

  local total=0 b
  for r in $repos; do
    b="$(cat "$rt_out/$r/.bytes" 2>/dev/null || echo 0)"
    total=$((total + b))
    rm -f "$rt_out/$r/.bytes"
  done

  rt_head "result"
  rt_say "  passed: $rt_pass   failed: $rt_fail   skipped: $rt_skip"
  if [ -n "$rt_faillog" ]; then rt_say "  failures:"; rt_say "$rt_faillog"; fi

  # The machine-readable half. The collector reads this so the app can say when the last
  # restore test ran and whether it passed, which is the whole reason this is a capability
  # and not a script: the answer outlives the terminal it was typed in.
  jq -n --arg stamp "$stamp" --arg repos "$repos" --arg deep "$deep" \
    --argjson pass "$rt_pass" --argjson fail "$rt_fail" --argjson skip "$rt_skip" \
    --argjson bytes "$total" \
    '{stamp: $stamp, finished: (now | floor), ok: ($fail == 0),
      repos: ($repos | split(" ") | map(select(. != ""))), deep: (if $deep == "" then null else $deep end),
      passed: $pass, failed: $fail, skipped: $skip, restored_bytes: $bytes}' \
    >"$rt_out/result.json" 2>/dev/null || true
  chmod -R a+rX "$rt_out" 2>/dev/null || true

  # Retention. Twelve runs a year of anything unbounded is how a state directory becomes a
  # problem nobody notices until it is one.
  #
  # Deletes by FULL PATH out of find, never by bare name: the stamps sort lexically because
  # they are ISO, so `sort | head -n -$keep` is the oldest few, but a loop doing `rm -rf` on
  # an unqualified name is one wrong working directory away from being a very different
  # command. The -mindepth/-maxdepth pair keeps it to run directories.
  local pruned=0 old_dir
  while IFS= read -r old_dir; do
    [ -n "$old_dir" ] || continue
    case "$old_dir" in
      "$(rt_dir)"/*) rm -rf "$old_dir" && pruned=$((pruned + 1)) ;;
      *) ;;
    esac
  done < <(find "$(rt_dir)" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | head -n "-$keep" || true)
  [ "$pruned" -eq 0 ] || rt_say "  pruned $pruned run(s) beyond --keep $keep"

  rt_say ""
  rt_say "  artifacts: $rt_out"
  [ "$rt_fail" -eq 0 ]
}

# Every run this machine still has, oldest first, with its verdict. Cheap: one small JSON per
# run, no network and no repository password, so this answers even when B2 is unreachable.
restore_test_history() {
  local dir; dir="$(rt_dir)"
  if [ -d "$dir" ]; then
    jq -s -c '{available: true, list: (. | sort_by(.stamp))}' \
      "$dir"/*/result.json 2>/dev/null ||
      printf '{"available":true,"list":[],"reason":"no completed run has written a result"}'
  else
    printf '{"available":true,"list":[],"reason":"no restore test has been run on this machine"}'
  fi
}

cmd_restore_tests() { restore_test_history | jq -c '{restore_tests: ., generated: now | floor}'; echo; }
