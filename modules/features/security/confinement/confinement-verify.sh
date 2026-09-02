# confinement-verify: the runtime half of the door's regression test. For every app in
# the manifest the engine generated, it (1) re-checks the launch chain on the LIVE user
# profile, which is what the shell and the launcher actually resolve, and (2) starts the
# app's real box with confinement-probe in place of the app and judges what the probe
# saw from inside. The verdicts land in $XDG_STATE_HOME/confinement/verify.json, which
# security-surface reads, so "3 confined" comes with "3 confirmed" beside it.
#
# It exits non-zero when any box fails, so the systemd user unit that runs it at login
# and after every switch shows red in `systemctl --user status confinement-verify`.
# MANIFEST and PROBE are set by the wrapper the engine builds around this file.

CONFIG="${SECURITY_SURFACE_CONFIG:-/etc/security-manager/surface.json}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/confinement"
PROFILE="/etc/profiles/per-user/$USER"
mkdir -p "$STATE_DIR"

# The crown jewels, from the same list security-surface reports, expanded for this user.
mapfile -t jewels < <(jq -r '.jewels[]?' "$CONFIG" 2>/dev/null | sed "s|\$HOME|$HOME|")

# Host-side facts the in-box checks are measured against: an X0 abstract socket that
# exists here and not inside is the back-channel fix holding; outbound that works here
# and not inside is a broken box, while offline everywhere is just offline.
host_x0=0
grep -q '@/tmp/.X11-unix/X0' /proc/net/unix 2>/dev/null && host_x0=1
host_out=0
timeout 3 bash -c 'exec 3<>/dev/tcp/1.1.1.1/443' 2>/dev/null && host_out=1

results='[]'
failed=0

while IFS= read -r app; do
  name=$(jq -r .name <<<"$app")
  main=$(jq -r .mainProg <<<"$app")
  launcher=$(jq -r .launcher <<<"$app")
  inner=$(jq -r .inner <<<"$app")
  tree=$(jq -r .tree <<<"$app")
  mapfile -t clis < <(jq -r '.cli[]?' <<<"$app")
  mapfile -t allowed < <(jq -r '.allowed[]?' <<<"$app")
  problems=()

  # (1) The live launch chain. Both names the app answers to must be the journaled
  # launcher, and the launcher's target must be a nixpak wrapper. This is the check
  # the three launch-path bugs on record would each have failed.
  for n in $(printf '%s\n' "$name" "$main" | sort -u); do
    live=$(readlink -f "$PROFILE/bin/$n" 2>/dev/null || true)
    want=$(readlink -f "${launcher%/*}/$n" 2>/dev/null || true)
    [ -n "$live" ] && [ "$live" = "$want" ] || problems+=("bin/$n on the live profile is not this build's launcher (not switched yet?)")
  done
  grep -q BUBBLEWRAP_ARGS "$inner" 2>/dev/null || problems+=("launcher target is not a nixpak wrapper")

  # Nothing else on PATH from this tree. Anything not a launcher or a declared
  # helper is the package's own binary passed through raw, unboxed, beside a boxed
  # app: the false coverage this whole module exists to prevent.
  passthrough=$(
    for f in "$tree"/bin/* "$tree"/bin/.[!.]*; do
      [ -e "$f" ] || [ -L "$f" ] || continue
      b=${f##*/}
      ok=0
      for n in "${allowed[@]}"; do [ "$b" = "$n" ] && ok=1; done
      [ "$ok" = 1 ] || printf '%s\n' "$b"
    done | jq -R . | jq -sc .
  )
  [ "$(jq length <<<"$passthrough")" -eq 0 ] || problems+=("raw binaries on PATH: $(jq -r 'join(", ")' <<<"$passthrough")")

  # Each declared helper on the live profile is the box's shim, and that shim runs a
  # nixpak wrapper.
  for n in "${clis[@]}"; do
    live=$(readlink -f "$PROFILE/bin/$n" 2>/dev/null || true)
    want=$(readlink -f "$tree/bin/$n" 2>/dev/null || true)
    [ -n "$live" ] && [ "$live" = "$want" ] || problems+=("cli bin/$n on the live profile is not the box's shim")
    target=$(sed -n 's/^exec .* \(\/nix\/store\/[^ ]*\) "\$@"$/\1/p' "$live" 2>/dev/null || true)
    { [ -n "$target" ] && grep -q BUBBLEWRAP_ARGS "$target" 2>/dev/null; } || problems+=("cli bin/$n does not run a nixpak wrapper")
  done

  # (2) The box itself. The nixpak wrapper is a sequence of exports followed by an
  # exec of the launcher; replaying the exports with NIXPAK_APP_EXE pointed at the
  # probe runs the app's exact box (same binds, proxy, pasta) around the probe instead.
  out=""
  rc=0
  out=$(
    (
      eval "$(grep '^export ' "$inner")"
      export NIXPAK_APP_EXE="$PROBE"
      nixpak_launcher=$(sed -n 's/^exec "\([^"]*\)".*/\1/p' "$inner")
      exec timeout 60 "$nixpak_launcher" "${jewels[@]}"
    ) 2>"$STATE_DIR/$name.stderr"
  ) || rc=$?
  [ "$rc" -eq 0 ] || problems+=("probe run exited $rc (see $STATE_DIR/$name.stderr)")

  fact() { sed -n "s/^$1 //p" <<<"$out" | head -1; }

  present=$(sed -n 's/^jewel \(.*\) present$/\1/p' <<<"$out" | jq -R . | jq -sc .)
  absent=$(sed -n 's/^jewel \(.*\) absent$/\1/p' <<<"$out" | jq -R . | jq -sc .)
  [ "$(jq length <<<"$present")" -eq 0 ] || problems+=("jewels PRESENT inside the box: $(jq -r 'join(", ")' <<<"$present")")

  runtime_dir=$(fact runtime_dir)
  for e in $runtime_dir; do
    case "$e" in
      wayland-[0-9]* | bus | niri*) problems+=("host socket '$e' visible in the runtime dir") ;;
    esac
  done

  nnp=$(fact no_new_privs)
  [ "$nnp" = "1" ] || problems+=("NoNewPrivs is '${nnp:-?}', expected 1")
  caps=$(fact cap_eff)
  [ "$caps" = "0000000000000000" ] || problems+=("CapEff is '${caps:-?}', expected none")
  pids=$(fact proc_pids)
  [ "${pids:-999}" -lt 20 ] || problems+=("sees $pids processes: not in its own pid namespace")

  x0=$(fact x11_abstract_x0)
  [ "$host_x0" = 1 ] && [ "$x0" != "0" ] && problems+=("host X server's abstract socket is reachable")
  xp=$(fact x11_path_x0)
  [ "${xp:-absent}" = "absent" ] || problems+=("host X server's path socket is visible")

  clip=$(fact clipboard_watch)
  [ "$clip" = "refused" ] || problems+=("clipboard watch was not refused ($clip)")

  outbound=$(fact outbound)
  [ "$host_out" = 1 ] && [ "$outbound" != "ok" ] && problems+=("outbound unreachable from the box while the host is online")

  ok=true
  if [ "${#problems[@]}" -gt 0 ]; then
    ok=false
    failed=1
  fi
  problems_json=$(printf '%s\n' "${problems[@]:-}" | sed '/^$/d' | jq -R . | jq -sc .)

  results=$(jq -c \
    --arg name "$name" \
    --argjson ok "$ok" \
    --argjson problems "$problems_json" \
    --argjson present "$present" \
    --argjson absent "$absent" \
    --arg runtime_dir "$runtime_dir" \
    --arg home "$(fact home)" \
    --arg display "$(fact display)" \
    --arg seccomp "$(fact seccomp)" \
    --argjson proc_pids "${pids:-0}" \
    --arg clipboard "$clip" \
    --arg outbound "$outbound" \
    --argjson passthrough "$passthrough" \
    '. + [{name: $name, ok: $ok, problems: $problems,
           jewels: {present: $present, absent: $absent},
           runtime_dir: ($runtime_dir | split(" ") | map(select(length > 0))),
           home: ($home | split(" ") | map(select(length > 0))),
           display: $display, seccomp: $seccomp, proc_pids: $proc_pids, clipboard_watch: $clipboard,
           outbound: $outbound, passthrough: $passthrough}]' <<<"$results")

  if [ "$ok" = true ]; then
    printf '  %-14s ok\n' "$name"
  else
    printf '  %-14s FAIL\n' "$name"
    printf '    - %s\n' "${problems[@]}"
  fi
done < <(jq -c '.[]' "$MANIFEST")

jq -n \
  --arg at "$(date -Is)" \
  --argjson host_x0 "$host_x0" \
  --argjson host_out "$host_out" \
  --argjson apps "$results" \
  '{at: $at, host: {x0_abstract: ($host_x0 == 1), outbound: ($host_out == 1)}, apps: $apps}' \
  >"$STATE_DIR/verify.json.tmp"
mv "$STATE_DIR/verify.json.tmp" "$STATE_DIR/verify.json"

exit "$failed"
