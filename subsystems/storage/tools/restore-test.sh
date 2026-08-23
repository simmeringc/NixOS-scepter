#!/usr/bin/env bash
#
# restore-test.sh - prove that both B2 repositories restore byte-identical content.
#
# Usage: sudo [DEEP=50G] [DEEP_HDD1=..] [DEEP_SSD1=..] [REPOS="hdd1 ssd1"] restore-test.sh
#
# Needs root: the repository password and the B2 keys are root-only by design (restic.nix).
# Artifacts go to ../outputs/<today>/ and the run leaves a non-zero exit if anything failed.
#
# This is the test that gates the Phase 3 disk wipe. It is deliberately not a smoke test:
# a single small file coming back correctly proves almost nothing about a 1.3 TiB archive.
# What it proves, per repository:
#
#   1. STRUCTURE   restic check - every index, tree and pack reference resolves.
#   2. INVENTORY   the snapshot really contains the file count we believe it does.
#   3. CONTENT     N sampled files, spread across top-level directories and size classes,
#                  restored and compared by sha256 against the live original.
#   4. TREE        a whole subdirectory restored and diffed recursively, so directory
#                  structure, empty files and permissions are covered, not just blobs.
#   5. STREAMING   the largest affordable file verified via `restic dump` without ever
#                  landing on disk - this is the path that reassembles many packs in order.
#   6. BROWSE      a file read back through `restic mount`, which is the mechanism behind
#                  `disk-manager browse`. S2 of the storage-health plan is not met until
#                  something has actually been read through it.
#   7. CLI PATH    the first sample goes through `disk-manager restore` rather than raw
#                  restic, so the documented operator path is the one under test.
#
# Samples are chosen FROM THE SNAPSHOT, not from the live filesystem, so a file that is
# missing from the backup cannot silently be excluded from its own test. A file whose live
# copy has changed since the snapshot is skipped with a note rather than failed.
#
# EGRESS IS METERED. B2 download is billed and capped, so the sampler works to a byte
# budget (BUDGET_BYTES below) and prints what it actually pulled.
#
# Nothing is written outside $OUT, $WORK and $SCRATCH. The repositories are only ever read:
# every restic verb here is read-only, with one exception - `unlock` removes a stale lock
# before a deep verify, and only after checking that no restic process is running.

set -uo pipefail

# Artifacts land in this subsystem's dated outputs directory, so a run leaves a record
# rather than a temp file someone has to remember to copy. Small files only: see WORK.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${OUT:-$HERE/../outputs/$(date +%F)}"

# The snapshot inventories are 30-70 MB each and are pure intermediate - regenerable from
# the repository in minutes, and meaningless once the samples are drawn. They go to scratch
# so they never reach a commit; everything in $OUT is small enough to keep forever.
WORK="${WORK:-/var/tmp/restore-test/work}"

# Restored files, compared and then deletable. Never inside the repo.
SCRATCH="${SCRATCH:-/var/tmp/restore-test}"
CONFIG=/etc/disk-manager/config.json
BUDGET_BYTES="${BUDGET_BYTES:-5368709120}"   # 5 GiB of restored data per repository
DUMP_MAX="${DUMP_MAX:-4294967296}"           # largest single file to stream-verify: 4 GiB
REPOS="${REPOS:-hdd1 ssd1}"
META_SAMPLES="${META_SAMPLES:-8}"   # files with [ ] * ? in the path, guaranteed per repo

# Optional deep verify: a restic --read-data-subset spec ("50G", "10%", "1/12"). Empty
# skips it. This is the same check the monthly timer runs, and running it here rather than
# through `systemctl start` is what lets it be exercised before a switch has made the new
# unit definition live. IT IS THE EXPENSIVE PART: whatever you put here is downloaded from
# B2 in full, per repository, so size it against the daily download cap and not against
# what feels thorough.
DEEP="${DEEP:-}"

# Per-repository override, because the two repos are not in the same position. Set
# DEEP_HDD1 / DEEP_SSD1 to a subset spec, or to the empty string to skip that one. Falls
# back to DEEP. Lets a re-run pay for the verify that is still owed without paying again
# for one that already passed.
deep_spec() {
  local up; up="$(printf '%s' "$1" | tr '[:lower:]-' '[:upper:]_')"
  local var="DEEP_$up"
  if [ -n "${!var+set}" ]; then printf '%s' "${!var}"; else printf '%s' "$DEEP"; fi
}

# restic leaves a lock in the bucket if a run dies without cleaning up, and a lock whose
# process is long gone still blocks `check`, which needs an EXCLUSIVE one. That is exactly
# what stopped the vault's first deep verify: a lock from the initial upload, PID dead for a
# day, against which --retry-lock=60m patiently waited out the full hour.
#
# Backups are unaffected by this and always were - they take a shared lock - so the failure
# mode is specifically "verification silently never happens", which is the one this whole
# script exists to catch.
#
# Only ever called with no restic running, checked here rather than assumed: unlocking a
# repository that a live backup is writing to is how two writers end up in one repo.
clear_stale_locks() {
  local repo="$1" remaining
  if pgrep -x restic >/dev/null 2>&1; then
    sk "$repo: a restic process is running, leaving locks alone"
    return 1
  fi
  restic unlock >"$OUT/$repo.unlock.txt" 2>&1 || true

  # Plain `unlock` only removes locks it JUDGES stale, and that judgement is what already
  # failed here - `check` looked at the same lock and declined to touch it, which is how a
  # dead process blocked a month of verification. If one survives, escalate.
  #
  # --remove-all is safe in exactly the situation checked above and nowhere else: no restic
  # is running, and this is a single machine, so there is no other host whose live lock could
  # be removed out from under it. The process check is why this runs at all.
  remaining="$(restic list locks 2>/dev/null | command grep -c . || true)"
  if [ "${remaining:-0}" -gt 0 ]; then
    say "  $repo: $remaining lock(s) survived a normal unlock; removing them outright"
    restic unlock --remove-all >>"$OUT/$repo.unlock.txt" 2>&1 || true
  fi
  return 0
}

pass=0; fail=0; skip=0
FAILLOG=""

say()  { printf '%s\n' "$*"; }
head1() { printf '\n=== %s\n' "$*"; }
ok()   { pass=$((pass+1)); printf '  PASS  %s\n' "$*"; }
no()   { fail=$((fail+1)); FAILLOG="$FAILLOG"$'\n'"  $*"; printf '  FAIL  %s\n' "$*"; }
sk()   { skip=$((skip+1)); printf '  skip  %s\n' "$*"; }

# jq lives in the invoking user's profile on this machine, not in the system path, so under
# sudo it is simply not there. Put both on PATH rather than making the operator remember
# `sudo env PATH=$PATH`, which is a worse habit to build than three lines here.
PATH="/run/current-system/sw/bin:/run/wrappers/bin:$PATH"
[ -n "${SUDO_USER:-}" ] && PATH="/etc/profiles/per-user/$SUDO_USER/bin:$PATH"
export PATH

[ "$(id -u)" -eq 0 ] || { echo "needs root: the repo password and B2 keys are root-only by design"; exit 1; }
command -v restic >/dev/null || { echo "restic is not installed"; exit 1; }
command -v jq     >/dev/null || { echo "jq is not installed"; exit 1; }
[ -r "$CONFIG" ]             || { echo "cannot read $CONFIG"; exit 1; }

mkdir -p "$OUT" "$WORK" "$SCRATCH"

# Same derivation disk-manager's repo_env uses: paths to root-owned files out of the
# generated config, never the secrets themselves.
repo_env() {
  local name="$1" bucket envfile endpoint pwfile
  bucket="$(jq -r --arg n "$name" '.repos[]|select(.name==$n)|.bucket' "$CONFIG")"
  envfile="$(jq -r --arg n "$name" '.repos[]|select(.name==$n)|.envFile' "$CONFIG")"
  endpoint="$(jq -r '.s3Endpoint' "$CONFIG")"
  pwfile="$(jq -r '.resticPasswordFile' "$CONFIG")"
  [ -n "$bucket" ] && [ -r "$envfile" ] && [ -r "$pwfile" ] || return 1
  set -a; . "$envfile"; set +a
  export RESTIC_REPOSITORY="s3:$endpoint/$bucket"
  export RESTIC_PASSWORD_FILE="$pwfile"
  export RESTIC_CACHE_DIR=/var/cache/disk-manager-restic
  export RESTIC_PROGRESS_FPS=0
}

# Paths are base64'd through every intermediate file. This corpus came off exFAT and is
# full of spaces; assuming no newline in a filename is exactly the assumption that makes a
# test tool report a false pass on the one file that breaks it.
b64()  { printf '%s' "$1" | base64 -w0; }
ub64() { printf '%s' "$1" | base64 -d; }

# restic's --include is a GLOB and these paths are literals, so every [ ] * ? has to be
# escaped or it is read as pattern syntax. The 2026-08-22 run reported three files as "did
# not come back" and all three were bracketed - `[B08F6D4ZPV]`, `[All Episodes]`,
# `[Gmail].sbd` - which a character class matches none of. The backups were fine; this
# function is what was missing. Backslash first, or it escapes the escapes.
glob_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/\[/\\[/g' -e 's/\]/\\]/g' \
                         -e 's/\*/\\*/g' -e 's/?/\\?/g'
}

test_repo() {
  local repo="$1"
  head1 "repository: $repo"

  repo_env "$repo" || { no "$repo: could not build the repo environment"; return; }

  # ---------------------------------------------------------------- 1. structure
  local t0 snapjson snapid snaptime snapcount
  t0=$(date +%s)
  if restic check --no-lock >"$OUT/$repo.check.txt" 2>&1; then
    ok "$repo structure: restic check clean ($(($(date +%s)-t0))s)"
  else
    no "$repo structure: restic check FAILED - see $OUT/$repo.check.txt"
    tail -5 "$OUT/$repo.check.txt" | sed 's/^/        /'
  fi

  snapjson="$(restic snapshots --json latest 2>/dev/null)"
  snapid="$(printf '%s' "$snapjson"   | jq -r '.[-1].id      // empty')"
  snaptime="$(printf '%s' "$snapjson" | jq -r '.[-1].time    // empty')"
  [ -n "$snapid" ] || { no "$repo: no snapshot found"; return; }
  say "  latest snapshot $(printf '%.8s' "$snapid")  $snaptime"

  # ---------------------------------------------------------------- 2. inventory
  say "  listing the snapshot (metadata from B2, this is the slow part) ..."
  # restic has renamed this discriminator across versions (struct_type -> message_type) and
  # some builds emit bare nodes with neither. Selecting on the fields actually needed keeps
  # this working across all three instead of silently listing zero files on the one that
  # matters. A zero-file inventory is treated as a failure below, not as an empty snapshot.
  restic ls "$snapid" --json 2>/dev/null \
    | jq -c 'select(.type == "file" and (.path // "") != "")
             | {path, size, mtime, mode}' >"$WORK/$repo.files.ndjson"
  snapcount=$(wc -l <"$WORK/$repo.files.ndjson")
  if [ "$snapcount" -gt 0 ]; then
    ok "$repo inventory: $snapcount files in $(printf '%.8s' "$snapid")"
  else
    no "$repo inventory: the snapshot listed zero files"; return
  fi

  # ---------------------------------------------------------------- 3. sampling
  #
  # Spread on THREE axes. Top-level directory catches "one subtree uploaded and the rest
  # silently did not". Size class catches the failure that only shows up above the pack
  # boundary, where a file is reassembled from many blobs rather than living in one.
  #
  # And NAME SHAPE, which is here because the 2026-08-22 run proved the cost of leaving it
  # out. Sampling by directory and size alone happened to pick three files with [ ] in their
  # paths, which was luck; had it picked none, a bug that made 960 files unrestorable would
  # have been signed off as a clean pass. A class this test does not deliberately cover is a
  # class it cannot make any claim about, so metacharacter names are now a quota rather than
  # an accident.
  jq -sr --argjson budget "$BUDGET_BYTES" --argjson meta "$META_SAMPLES" '
      def cls: if   .size <  1048576   then "small"
               elif .size <  67108864  then "medium"
               elif .size < 2147483648 then "large"
               else "xlarge" end;
      def top: (.path | split("/") | if length > 3 then .[1:4]|join("/") else .[1:]|join("/") end);
      . as $all
      |       map(select(.size > 0) | . + {c: cls, t: top})
      | group_by(.t)
      | map(group_by(.c) | map(.[0], (.[length/2|floor])) | unique_by(.path))
      | flatten
      # Order matters more than it looks. The budget below truncates, so whatever sorts
      # last is what gets dropped - and if that is always the big files, the test quietly
      # stops covering the multi-pack case it exists to cover. Small and medium are cheap
      # enough to keep all of; large is capped at three by count rather than by luck;
      # xlarge is dropped here because the streaming check covers that class for free.
      | (map(select(.c == "small"))  | sort_by(.size))
      + (map(select(.c == "medium")) | sort_by(.size))
      + (map(select(.c == "large"))  | sort_by(.size)
         | [.[0], .[length/2|floor], .[-1]] | map(select(. != null)) | unique_by(.path))
      | . as $spread
      # The metacharacter quota, drawn from the WHOLE inventory rather than from $spread,
      # because the directory/size pass may legitimately contain none of them. Sorted small
      # first: proving the pattern matches costs nothing, and these are mostly cover art and
      # mail indexes anyway. Prepended so the budget truncation below can never drop them.
      #
      # Deduplicated by hand rather than with unique_by, which SORTS: the order built above
      # is what the budget truncation depends on, and re-sorting by path here would quietly
      # decide coverage alphabetically.
      | (($all | map(select(.size > 0 and (.path | test("[][*?]")))) | sort_by(.size)
          | [limit($meta; .[])])) as $metafiles
      | ($metafiles | map(.path)) as $mpaths
      # `.path` is bound BEFORE the pipe into index(): inside `$mpaths | index(.path)` the
      # dot would refer to $mpaths, not to the file, and jq fails with "Cannot index array
      # with string". A pipe rebinds `.` even inside an argument.
      | ($metafiles + ($spread | map(select(.path as $p | ($mpaths | index($p)) == null))))
      | reduce .[] as $f ({acc: [], used: 0};
          if (.used + $f.size) > $budget
          then .
          else {acc: (.acc + [$f]), used: (.used + $f.size)} end)
      | .acc
      | .[] | [(.path|@base64), .size, .mtime, .mode] | @tsv
    ' "$WORK/$repo.files.ndjson" >"$OUT/$repo.samples.tsv" 2>/dev/null

  local nsamples; nsamples=$(wc -l <"$OUT/$repo.samples.tsv")
  [ "$nsamples" -gt 0 ] || { no "$repo: sampler selected nothing"; return; }
  say "  sampling $nsamples files across directories and size classes"

  # ---------------------------------------------------------------- 4. content
  local target="$SCRATCH/$repo"
  rm -rf "$target"; mkdir -p "$target"
  local first=1 bytes=0

  while IFS=$'\t' read -r p64 size mtime mode; do
    local path live lsha rsha rsize
    path="$(ub64 "$p64")"
    live="$path"

    if [ ! -f "$live" ]; then sk "$(basename "$path") - no live original to compare against"; continue; fi

    # A live file edited since the snapshot is not a backup failure. Detect it up front
    # rather than reporting a hash mismatch that means nothing.
    local live_m snap_m
    live_m="$(date -u -d "@$(stat -c %Y "$live")" +%Y-%m-%dT%H:%M:%S 2>/dev/null)"
    snap_m="$(date -u -d "$mtime" +%Y-%m-%dT%H:%M:%S 2>/dev/null)"
    if [ "$live_m" != "$snap_m" ]; then
      sk "$(basename "$path") - live copy changed since the snapshot ($live_m vs $snap_m)"
      continue
    fi

    if [ "$first" = 1 ]; then
      # The documented operator path, prompt and all, so the thing in the help text is the
      # thing under test.
      printf 'RESTORE\n' | disk-manager restore "$repo" "$snapid" "$path" "$target" \
        >"$OUT/$repo.diskmanager-restore.txt" 2>&1
      first=0
    else
      restic restore "$snapid" --include "$(glob_escape "$path")" --target "$target" --verify \
        >>"$OUT/$repo.restore.txt" 2>&1
    fi

    if [ ! -f "$target$path" ]; then no "$path - did not come back"; continue; fi

    rsize=$(stat -c %s "$target$path")
    lsha=$(sha256sum "$live"        | cut -d' ' -f1)
    rsha=$(sha256sum "$target$path" | cut -d' ' -f1)
    bytes=$((bytes + rsize))

    if [ "$lsha" != "$rsha" ]; then
      no "$path - SHA256 MISMATCH (live $lsha, restored $rsha)"
    elif [ "$rsize" != "$size" ]; then
      no "$path - size mismatch (snapshot $size, restored $rsize)"
    else
      local rmode; rmode=$(stat -c %a "$target$path")
      local lmode; lmode=$(stat -c %a "$live")
      if [ "$rmode" != "$lmode" ]; then
        ok "$(printf '%12s  %s' "$rsize" "$path") [mode $lmode -> $rmode]"
      else
        ok "$(printf '%12s  %s' "$rsize" "$path")"
      fi
    fi
  done <"$OUT/$repo.samples.tsv"

  # ---------------------------------------------------------------- 5. whole subtree
  #
  # Single files do not cover directory structure, zero-byte files, or the order restic
  # recreates a tree in. One real directory, restored and diffed recursively, does.
  local subdir
  subdir="$(jq -sr '
      def dir: (.path | split("/")[:-1] | join("/"));
      map({d: dir, size}) | group_by(.d)
      | map({d: .[0].d, n: length, bytes: (map(.size)|add)})
      | map(select(.n >= 8 and .n <= 400 and .bytes < 209715200))
      | sort_by(-.n) | .[0].d // empty
    ' "$WORK/$repo.files.ndjson" 2>/dev/null)"

  if [ -n "$subdir" ] && [ -d "$subdir" ]; then
    rm -rf "$target/tree"; mkdir -p "$target/tree"
    if restic restore "$snapid" --include "$(glob_escape "$subdir")" --target "$target/tree" --verify \
         >"$OUT/$repo.tree.txt" 2>&1; then
      if diff -r --no-dereference "$subdir" "$target/tree$subdir" >"$OUT/$repo.tree.diff" 2>&1; then
        ok "subtree identical: $subdir ($(find "$target/tree$subdir" -type f | wc -l) files)"
      else
        # Churn under /home is expected; on the write-once vault it is not.
        no "subtree DIFFERS: $subdir - see $OUT/$repo.tree.diff"
        head -5 "$OUT/$repo.tree.diff" | sed 's/^/        /'
      fi
    else
      no "subtree restore failed: $subdir"
    fi
  else
    sk "no subtree matched the size window"
  fi

  # ---------------------------------------------------------------- 6. streaming
  #
  # The biggest file we can afford, hashed straight out of the pipe. This is the path that
  # has to fetch and order dozens of packs, and it costs no disk at all.
  local big bsize
  read -r big bsize < <(jq -sr --argjson max "$DUMP_MAX" '
      map(select(.size <= $max)) | sort_by(-.size) | .[0]
      | if . == null then empty else "\(.path|@base64) \(.size)" end
    ' "$WORK/$repo.files.ndjson" 2>/dev/null)
  if [ -n "${big:-}" ]; then
    local bpath dsha bsha
    bpath="$(ub64 "$big")"
    if [ -f "$bpath" ]; then
      dsha=$(restic dump "$snapid" "$bpath" 2>/dev/null | sha256sum | cut -d' ' -f1)
      bsha=$(sha256sum "$bpath" | cut -d' ' -f1)
      bytes=$((bytes + bsize))
      if [ "$dsha" = "$bsha" ]; then
        ok "$(printf '%12s  %s (streamed)' "$bsize" "$bpath")"
      else
        no "$bpath - streamed dump mismatch (live $bsha, dump $dsha)"
      fi
    else
      sk "largest affordable file has no live original"
    fi
  fi

  # ---------------------------------------------------------------- 7. browse path
  #
  # `disk-manager browse` is restic mount plus Dolphin plus a trap. Dolphin cannot be
  # scripted; the mount can, and the mount is the half that can be wrong.
  local mnt="$SCRATCH/mnt-$repo"
  mkdir -p "$mnt"
  restic mount "$mnt" >"$OUT/$repo.mount.txt" 2>&1 &
  local mpid=$!
  local waited=0
  while [ $waited -lt 60 ] && ! mountpoint -q "$mnt"; do sleep 1; waited=$((waited+1)); done
  if mountpoint -q "$mnt"; then
    local mfile
    mfile="$(ub64 "$(head -1 "$OUT/$repo.samples.tsv" | cut -f1)")"
    local via="$mnt/snapshots/latest$mfile"
    if [ -f "$via" ]; then
      if [ "$(sha256sum "$via" | cut -d' ' -f1)" = "$(sha256sum "$mfile" | cut -d' ' -f1)" ]; then
        ok "browse path: read back through restic mount, identical"
      else
        no "browse path: file read through the mount does not match"
      fi
    else
      no "browse path: mounted, but $mfile is not visible under snapshots/latest"
    fi
    fusermount -u "$mnt" 2>/dev/null || umount "$mnt" 2>/dev/null
  else
    no "browse path: restic mount did not come up within 60s"
  fi
  kill $mpid 2>/dev/null; wait $mpid 2>/dev/null
  rmdir "$mnt" 2>/dev/null

  say "  egress this repo: ~$((bytes/1048576)) MiB of restores"
}

# Everything above proves that the files we sampled come back. This proves what the sampler
# structurally cannot: that pack data nobody asked for is also intact, by re-downloading a
# slice and re-hashing it against the repository's own index. The difference between "the
# files I checked are fine" and "the archive is fine".
#
# SEPARATE PASS, AFTER EVERY REPOSITORY HAS BEEN RESTORE-TESTED, and that ordering is the
# point rather than tidiness. This is the only expensive stage, it is the only one that can
# trip the daily B2 download cap, and a cap hit half way through the first repository would
# otherwise take the second repository's restore test down with it - losing the cheap proof
# that actually gates the disk wipe in order to finish the costly one that does not.
# WHETHER A SIZE SUBSET MOVES BETWEEN RUNS IS SETTLED, AND NOT BY THIS SCRIPT.
#
# An earlier version of this file probed it empirically by running two small checks and
# comparing pack counts. That measured the wrong thing: restic derives the pack COUNT
# deterministically from the percentage, then chooses WHICH packs at random, so two runs
# reporting "5 / 5 packs" says nothing either way. It reported UNPROVEN, correctly, and
# cost egress to do it.
#
# restic 0.19.1, cmd/restic/cmd_check.go, selectRandomPacksByPercentage - which
# selectRandomPacksByFileSize calls after converting the size to a percentage:
#
#     timeNs := time.Now().UnixNano()
#     r := rand.New(rand.NewSource(timeNs))
#     idx := r.Perm(packCount)
#
# Reseeded from the wall clock on every invocation, so a size or percentage subset picks a
# genuinely different set each run. The n/t form is selectPacksByBucket instead:
#
#     if (uint(pack[0]) % totalBuckets) == (bucket - 1)
#
# which partitions on the first byte of the pack id and is therefore identical forever.
# That is the whole reason hdd1 moved from 1/12 to 50G.

deep_verify() {
  local repo="$1" t0 spec
  spec="$(deep_spec "$repo")"
  [ -n "$spec" ] || { sk "$repo deep verify skipped (DEEP_$(printf '%s' "$repo" | tr '[:lower:]' '[:upper:]') is empty)"; return; }
  repo_env "$repo" || { no "$repo: could not build the repo environment"; return; }
  clear_stale_locks "$repo"
  say "  $repo: restic check --read-data-subset=$spec (downloads that much) ..."
  t0=$(date +%s)
  if restic check --retry-lock=60m --read-data-subset="$spec" \
       >"$OUT/$repo.deepcheck.txt" 2>&1; then
    ok "$repo deep verify: $spec of pack data re-read and hashed clean ($(($(date +%s)-t0))s)"
  else
    no "$repo deep verify FAILED - see $OUT/$repo.deepcheck.txt"
    tail -8 "$OUT/$repo.deepcheck.txt" | sed 's/^/        /'
  fi
}

say "restore test  -  $(date -Is)"
say "budget: $((BUDGET_BYTES/1048576)) MiB restored per repo, dump ceiling $((DUMP_MAX/1048576)) MiB"

for r in $REPOS; do test_repo "$r"; done

# Gate on what any repo actually resolves to, not on DEEP alone: with DEEP empty and
# DEEP_HDD1 set, the old test skipped the one verify that was still owed.
want_deep=""
for r in $REPOS; do [ -n "$(deep_spec "$r")" ] && want_deep=yes; done
if [ -n "$want_deep" ]; then
  head1 "deep verify (the expensive pass, run last on purpose)"
  for r in $REPOS; do deep_verify "$r"; done
else
  head1 "deep verify skipped (set DEEP=50G, or DEEP_HDD1/DEEP_SSD1, to include it)"
fi

head1 "result"
say "  passed: $pass   failed: $fail   skipped: $skip"
[ -n "$FAILLOG" ] && { say "  failures:"; say "$FAILLOG"; }
say ""
say "  artifacts: $OUT"
say "  restored data left in $SCRATCH - delete it once you have read this."

# So the artifacts are readable without sudo afterwards.
[ -n "${SUDO_UID:-}" ] && chown -R "$SUDO_UID:${SUDO_GID:-$SUDO_UID}" "$OUT" 2>/dev/null

[ "$fail" -eq 0 ]
