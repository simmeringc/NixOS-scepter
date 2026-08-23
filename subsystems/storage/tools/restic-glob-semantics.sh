#!/usr/bin/env bash
#
# restic-glob-semantics.sh - prove what `restic restore --include` does with a literal path.
#
# Usage: restic-glob-semantics.sh        (no root, no network, no credentials)
#
# WHY THIS EXISTS AS A TOOL RATHER THAN A COMMENT. On 2026-08-22 a restore test reported
# three files as "did not come back". All three had square brackets in their paths, because
# --include takes a GLOB and the caller was handing it a literal: `[Gmail].sbd` is a
# character class matching one of G,m,a,i,l, so it matched nothing at all. 960 files across
# the two repositories were unrestorable through the documented operator path, and restic
# exits 0 while restoring nothing, so it never looked like a failure.
#
# `disk-manager restore` now escapes those characters. This re-proves the semantics that fix
# depends on, in about a second, against a throwaway local repository - so if a future restic
# changes how --include is parsed, the assumption fails here loudly instead of failing in a
# real recovery quietly. Run it after any restic version bump.
#
# Nothing here touches B2, the real repositories, or any credential.

set -uo pipefail

W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT

export RESTIC_REPOSITORY="$W/repo"
export RESTIC_PASSWORD=test
export RESTIC_PROGRESS_FPS=0

fail=0
ok() { printf '  PASS  %s\n' "$*"; }
no() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }

# The same escaping disk-manager.sh applies. Kept character-for-character identical: if the
# two ever drift, this tool is proving something the shipped path does not do.
glob_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/\[/\\[/g' -e 's/\]/\\]/g' \
                         -e 's/\*/\\*/g' -e 's/?/\\?/g'
}

command -v restic >/dev/null || { echo "restic is not installed"; exit 1; }

# One directory per metacharacter, plus a control. The control matters: if escaping broke
# ordinary paths the suite would still pass on the exotic ones and quietly regress the 99%.
mkdir -p "$W/data/[Gmail].sbd" "$W/data/star*dir" "$W/data/q?dir" "$W/data/plain"
echo bracket > "$W/data/[Gmail].sbd/Sent Mail.msf"
echo star    > "$W/data/star*dir/a.txt"
echo quest   > "$W/data/q?dir/b.txt"
echo plain   > "$W/data/plain/ordinary.txt"

restic init  >/dev/null 2>&1 || { echo "restic init failed"; exit 1; }
restic backup "$W/data" >/dev/null 2>&1 || { echo "restic backup failed"; exit 1; }

echo "restic $(restic version 2>/dev/null | awk '{print $2}')"

# 1. The bug itself. An unescaped literal path with a character class in it matches nothing,
#    and restic still exits 0. Asserted so a restic that starts treating --include literally
#    shows up as a failure here rather than as a silent change in behaviour.
rm -rf "$W/out"; mkdir -p "$W/out"
restic restore latest --include "$W/data/[Gmail].sbd/Sent Mail.msf" --target "$W/out" >/dev/null 2>&1
if [ "$(find "$W/out" -type f | wc -l)" -eq 0 ]; then
  ok "unescaped [ ] still matches nothing (the bug this guards against)"
else
  no "unescaped [ ] now matches - restic changed, revisit the escaping in disk-manager.sh"
fi

# 2. restic reports success either way. This is the half that made it dangerous.
rm -rf "$W/out"; mkdir -p "$W/out"
if restic restore latest --include "$W/data/[Gmail].sbd/Sent Mail.msf" --target "$W/out" \
     >/dev/null 2>&1; then
  ok "restic exits 0 having restored nothing (so callers must check, not trust)"
else
  no "restic now exits non-zero on an empty match - the assertion in cmd_restore can relax"
fi

# 3. The fix, per metacharacter, plus the control.
for name in '[Gmail].sbd/Sent Mail.msf' 'star*dir/a.txt' 'q?dir/b.txt' 'plain/ordinary.txt'; do
  p="$W/data/$name"
  rm -rf "$W/out"; mkdir -p "$W/out"
  restic restore latest --include "$(glob_escape "$p")" --target "$W/out" >/dev/null 2>&1
  if [ -f "$W/out$p" ] && [ "$(cat "$W/out$p")" = "$(cat "$p")" ]; then
    ok "escaped restore returns identical content: $name"
  else
    no "escaped restore failed: $name"
  fi
done

echo
if [ "$fail" -eq 0 ]; then echo "  all assertions hold"; else echo "  $fail assertion(s) failed"; fi
[ "$fail" -eq 0 ]
