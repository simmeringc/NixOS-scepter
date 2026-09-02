# confinement-probe: runs INSIDE a box in place of the app, and reports what the box
# looks like from within. One `key value` line per fact. Nothing here judges; the
# verify script on the host reads these lines and decides. Arguments are the crown-jewel
# paths to look for, already expanded for this user.
#
# PATH inside a box is coreutils only, so everything below is a bash builtin, a coreutils
# command, or one of the two store paths substituted at build time.
set -u
WL_PASTE=@wlPaste@
TIMEOUT=@timeout@

# The files the door promises are absent, not merely unreadable: -e, not -r.
for jewel in "$@"; do
  if [ -e "$jewel" ]; then
    echo "jewel $jewel present"
  else
    echo "jewel $jewel absent"
  fi
done

# What the runtime dir holds. The real Wayland sockets, the session bus and the niri
# IPC socket must not be here; the confined socket, the proxied bus and the document
# portal are what belongs.
rt="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
entries=""
for e in "$rt"/* "$rt"/.[!.]*; do
  [ -e "$e" ] || continue
  entries="$entries ${e##*/}"
done
echo "runtime_dir$entries"

# What the private home holds: exactly the grants plus scratch.
homes=""
for e in "$HOME"/* "$HOME"/.[!.]*; do
  [ -e "$e" ] || continue
  homes="$homes ${e##*/}"
done
echo "home$homes"

# Process facts: no capabilities, no privilege gain.
while read -r key rest; do
  case "$key" in
    NoNewPrivs:) echo "no_new_privs $rest" ;;
    CapEff:) echo "cap_eff $rest" ;;
    Seccomp:) echo "seccomp $rest" ;;
  esac
done </proc/self/status

# Own pid namespace. NSpid cannot show it from inside (a fresh /proc lists pids
# relative to the reader, so it reads as one level), but the process table can: a box
# sees bwrap, itself and a helper or two, where the host sees hundreds.
pids=0
for d in /proc/[0-9]*; do
  [ -d "$d" ] && pids=$((pids + 1))
done
echo "proc_pids $pids"

# The host X server. Its abstract socket lives in the host network namespace, so from
# an isolated one it does not appear in /proc/net/unix at all; that absence is the
# X11 back-channel fix holding. The path socket is checked separately.
x0=0
while read -r line; do
  case "$line" in *"@/tmp/.X11-unix/X0"*) x0=1 ;; esac
done </proc/net/unix
echo "x11_abstract_x0 $x0"
if [ -e /tmp/.X11-unix/X0 ]; then echo "x11_path_x0 present"; else echo "x11_path_x0 absent"; fi

# DISPLAY must be absent, never blank (the poisonous middle state in the playbook).
if [ -n "${DISPLAY+x}" ]; then echo "display set"; else echo "display unset"; fi

# The passive clipboard recorder: wl-paste --watch needs data-control, which the
# security context withholds. Refused is the pass; a watch that blocks until the
# timeout (rc 124) means the compositor granted it.
if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -S "$rt/$WAYLAND_DISPLAY" ]; then
  rc=0
  out=$("$TIMEOUT" 3 "$WL_PASTE" --watch true 2>&1) || rc=$?
  case "$out" in
    *data-control* | *data_control*) echo "clipboard_watch refused" ;;
    *) echo "clipboard_watch rc=$rc" ;;
  esac
else
  echo "clipboard_watch no-socket"
fi

# Outbound connectivity through pasta, by IP so DNS is not in the test. The host side
# checks the same address first, so an offline machine reads as skipped, not failed.
if "$TIMEOUT" 3 "$BASH" -c 'exec 3<>/dev/tcp/1.1.1.1/443' 2>/dev/null; then
  echo "outbound ok"
else
  echo "outbound unreachable"
fi
