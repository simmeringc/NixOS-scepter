# Step backwards through the clipboard history without opening a popup: Cmd+Shift+C walks
# one entry further back per press, Cmd+Alt+Shift+C walks forward again, and Cmd+V pastes
# whatever the walk has landed on. The searchable popup (Mod+Alt+C, niri-clipboard.nix)
# stays what it is; this is the no-look path for "I want the thing I copied before this
# one", which is the common case and is not worth a launcher round trip.
#
# THE WHOLE PROBLEM IS THAT COPYING IS WATCHED. Noctalia auto-starts two capture watchers
# (`wl-paste --type text --watch cliphist store` and the image twin), so a plain wl-copy of
# an old entry is seen as a fresh copy: cliphist's dedupe finds the original within
# max-dedupe-search, deletes it, and re-inserts at the top. Walking back five entries that
# way rewrites the top five in reverse-recency order, so the second walk reads nothing like
# the first and the history is churned by merely LOOKING at it.
#
# `wl-copy --sensitive` is the way out. It offers the x-kde-passwordManagerHint mime type
# alongside the real content; wl-paste --watch reports that offer as CLIPBOARD_STATE=
# sensitive, and cliphist 0.7.0 stores nothing for it. Verified live: a --sensitive copy
# lands on the clipboard, pastes normally everywhere, and adds no row to `cliphist list`.
# So the walk leaves the database byte-identical to how it found it, including the entry
# the walk stops on: picking an old entry does NOT promote it to the top the way the popup
# does. Trade-off, and it is the intended one: the history stays a record of what was
# COPIED, not of what was re-pasted.
#
# WALK STATE. Four files under $XDG_RUNTIME_DIR (tmpfs, user-only, gone at logout): the
# snapshot of `cliphist list` taken when the walk began, the index into it, a hash of the
# clipboard as it read back after the last step, and the time of that step. A press
# continues the current walk when the clipboard still holds what the walk put there, OR
# when the last step was within CLIP_STEP_WINDOW seconds; anything else starts a fresh
# walk.
#
# The window is there because "the clipboard changed, so the user copied something" is
# FALSE on this machine, and that made the walk feel stuck in exactly the way it was built
# to prevent. Voxtype dictates in paste mode (ai/voxtype/config.toml): every transcription
# is written to the clipboard and pasted with a keystroke. Dictate a sentence mid-walk and
# the clipboard has changed without a copy, so the walk reset and the next press landed on
# one-back again, forever. Anything that writes the clipboard as a side effect does this -
# dictation, shot-region-copy, the OCR bind, the eyedropper.
#
# The snapshot is frozen, so continuing across such a write is exactly right: the walk
# stays on the list as it was when it started and never renumbers under a new head. The
# cost is the reverse case - copy something deliberately, press within the window, and the
# old walk continues instead of starting from the new copy. Unwind it with the forward key
# or wait the window out. Set CLIP_STEP_WINDOW=0 in the niri session env to get the strict
# clipboard-only rule back.
#
# The snapshot is what makes the walk stable rather than the live list, and it also absorbs
# entries rotating out underneath it (max-items 750): a line whose id no longer decodes is
# skipped, and the walk carries on in the same direction.
#
# THE TOAST IS TRANSIENT ON PURPOSE. Walking blind is unusable - you cannot tell three back
# from five - but the preview of an entry may be a password, and Noctalia persists its
# notification history to ~/.cache/noctalia/notifications.json (last 100, on disk, visible
# in the history panel until cleared). NotificationService.qml's trySaveToHistory() returns
# early on the freedesktop `transient` hint, BEFORE it consults saveToHistory, so
# --hint=boolean:transient:true means the toast shows and is never written down. With
# respectExpireTimeout pinned true (noctalia-notifications.nix) the -t 1500 is honoured
# exactly, and -r replaces the previous toast in place so a fast walk shows one card that
# counts rather than a stack. Net exposure of a secret is 1.5s on the local screen and
# nothing on disk.
#
# -r IS ONLY SAFE WHILE THE PREVIOUS CARD IS STILL ON SCREEN. Noctalia keeps the
# server-side notification object alive after its popup expires, and a replaces-id update
# of that dead object changes nothing visible: the daemon accepts it, returns the same id,
# and renders no popup. Verified against the live daemon by watching for the
# noctalia-notifications-* layer surface: a fresh send maps it, a replace of a live card
# keeps it mapped, a replace of an expired card maps NOTHING. An unconditional -r
# therefore made every toast after the first invisible at human pressing speed - only
# presses within the 1.5s lifetime chained visibly. The fix is sender-side: a
# millisecond stamp of the last toast, and -r only when that stamp is younger than the
# card lifetime; otherwise the send is fresh. A stale id after a daemon restart costs at
# most one invisible toast, and only if it lands inside that window.
#
# Images ride along: an entry cliphist previews as `[[ binary data ... png ... ]]` is copied
# with an explicit image mime type, for the same reason shot-region-copy sets one - without
# it wl-copy offers the bytes as text and no paste target treats them as an image.
#
# Gated on the niri desktop, matching the other niri session modules; the osConfig read
# takes an `or` default for the standalone Home Manager path.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      clipStep = pkgs.writeShellApplication {
        name = "clip-step";
        runtimeInputs = [
          pkgs.cliphist
          pkgs.wl-clipboard
          pkgs.libnotify
          pkgs.coreutils
          pkgs.gnused
          pkgs.util-linux # flock
        ];
        text = ''
          # $XDG_RUNTIME_DIR is tmpfs and 0700, which is where the decoded entry passes
          # through on its way to wl-copy. Named files only, never a glob delete.
          dir="''${XDG_RUNTIME_DIR:-/tmp}/clip-step"
          mkdir -p "$dir"
          chmod 700 "$dir"

          snapshot="$dir/snapshot"
          indexf="$dir/index"
          hashf="$dir/hash"
          stampf="$dir/stamp"
          notif="$dir/notif-id"
          notifstamp="$dir/notif-ms"

          # How long a walk survives a clipboard write it did not make (see the header).
          # 0 restores the strict rule: only an untouched clipboard continues a walk.
          window="''${CLIP_STEP_WINDOW:-30}"

          # Two presses arriving together must not interleave two walks over one state
          # file. Each run is milliseconds, so the wait is invisible. The -w is a
          # backstop, not a design: proceeding unserialised beats a dead key if the lock
          # is ever held by something that outlives its script (which wl-copy did, see
          # the 9>&- on the copies below).
          exec 9>"$dir/lock"
          flock -w 2 9 || true

          # Exactly two verbs, and anything else is an error rather than a default:
          # `clip-step --help` fell through to "back" and silently moved the clipboard.
          step="''${1:-back}"
          case "$step" in
            back | forward) ;;
            *)
              echo "usage: clip-step [back|forward]" >&2
              exit 2
              ;;
          esac

          # Numeric read with a default: every state file feeds arithmetic, and under
          # set -e a half-written or missing file must degrade to the default, never
          # kill the run before it can toast.
          read_num() {
            local v
            v="$(cat -- "$1" 2>/dev/null || true)"
            case "$v" in
              "" | *[!0-9]*) printf '%s' "$2" ;;
              *) printf '%s' "$v" ;;
            esac
          }

          # One toast that rewrites itself while the previous card is still on screen:
          # -r replaces it in place, -p hands back the id for next time. Replacing an
          # EXPIRED card renders nothing at all (see the header), so -r is passed only
          # when the last toast is younger than its 1500ms lifetime; any older and the
          # send is fresh. transient keeps it out of the notification history file. A
          # notify-send failure must never break the walk.
          toast() {
            local prev id now_ms last_ms
            prev=0
            now_ms="$(date +%s%3N)"
            last_ms="$(read_num "$notifstamp" 0)"
            if [ $((now_ms - last_ms)) -lt 1400 ]; then
              prev="$(read_num "$notif" 0)"
            fi
            id="$(notify-send -a Clipboard -u low -t 1500 \
                    --hint=boolean:transient:true -p -r "$prev" -- "$1" "$2" 2>/dev/null)" || return 0
            printf '%s' "$id" > "$notif"
            printf '%s' "$now_ms" > "$notifstamp"
          }

          # Hash of the clipboard AS READ BACK, never of the bytes on the way in: wl-paste
          # normalises a trailing newline on text, so hashing the source file and hashing
          # the clipboard would disagree on any entry that ends in one.
          # Empty on failure rather than the hash of no bytes: an unreadable or empty
          # clipboard must not compare equal to a stored hash of the same nothing.
          clip_hash() {
            local out
            out="$(wl-paste --no-newline 2>/dev/null | sha256sum | cut -d' ' -f1)" || return 1
            printf '%s' "$out"
          }

          # cliphist renders a non-text entry as `[[ binary data 25 KiB png 800x600 ]]`,
          # which is the only place the type survives; the database itself is untyped.
          entry_mime() {
            case "$1" in
              *"[[ binary data"*)
                case "$1" in
                  *" png "*) printf 'image/png' ;;
                  *" jpeg "* | *" jpg "*) printf 'image/jpeg' ;;
                  *" gif "*) printf 'image/gif' ;;
                  *" bmp "*) printf 'image/bmp' ;;
                  *" webp "*) printf 'image/webp' ;;
                  *" tiff "*) printf 'image/tiff' ;;
                  *) printf 'application/octet-stream' ;;
                esac
                ;;
            esac
          }

          # Decode one `cliphist list` line onto the clipboard. Fails (and says so to the
          # caller) when the id has rotated out from under the snapshot.
          copy_entry() {
            local line tmp mime
            line="$1"
            tmp="$(mktemp "$dir/entry.XXXXXX")"
            if ! printf '%s\n' "$line" | cliphist decode > "$tmp" 2>/dev/null || [ ! -s "$tmp" ]; then
              rm -f "$tmp"
              return 1
            fi
            mime="$(entry_mime "$line")"
            # --sensitive is what keeps the walk out of the history; see the header.
            #
            # 9>&- closes the lock fd for the copy, and it is not optional: wl-copy forks
            # a daemon that serves the selection until something else takes it, and that
            # daemon inherits every open descriptor. With fd 9 among them the lock stayed
            # held for as long as the clipboard content lived, so the NEXT press blocked
            # on flock forever. Found by walking twice in a row.
            if [ -n "$mime" ]; then
              wl-copy --sensitive --type "$mime" < "$tmp" 9>&-
            else
              wl-copy --sensitive < "$tmp" 9>&-
            fi
            rm -f "$tmp"
          }

          cur="$(clip_hash || true)"
          saved=""
          if [ -f "$hashf" ]; then saved="$(<"$hashf")"; fi

          # Seconds since the last step, and a number even when there has never been one
          # (read_num: a corrupt stamp reads as 0, and 0 is treated as "no recent step").
          now="$(date +%s)"
          last_step="$(read_num "$stampf" 0)"
          age=$((window + 1))
          if [ "$last_step" -gt 0 ]; then age=$((now - last_step)); fi

          # A walk continues on either signal: the clipboard is untouched since the last
          # step, or that step was recent enough that a write by something else (dictation
          # above all) should not count as the user copying. See the header.
          walking=0
          index=1
          # The window test is guarded on window > 0 so that 0 is a real off switch and not
          # "within the same second", which is what a bare age <= 0 would mean.
          if [ -s "$snapshot" ] && {
            { [ -n "$cur" ] && [ "$cur" = "$saved" ]; } ||
              { [ "$window" -gt 0 ] && [ "$age" -le "$window" ]; }
          }; then
            walking=1
            index="$(read_num "$indexf" 1)"
          fi

          # Every press is walk activity, including the ones that only toast (end of
          # history, nothing to unwind), so a run of presses cannot age out mid-sequence.
          printf '%s' "$now" > "$stampf"

          if [ "$step" = "forward" ]; then
            # Nothing to unwind: either no walk is running or it is already back at the
            # entry it started from (snapshot line 1, the clipboard as the walk found it).
            if [ "$walking" -eq 0 ] || [ "$index" -le 1 ]; then
              toast "Clipboard" "Already at the newest entry"
              exit 0
            fi
            target=$((index - 1))
            arrow="->"
          else
            # A fresh walk photographs the list once. Line 1 is taken to be what is on the
            # clipboard now, so the first press lands on line 2: one entry back.
            if [ "$walking" -eq 0 ]; then
              cliphist list > "$snapshot"
              index=1
            fi
            target=$((index + 1))
            arrow="<-"
          fi

          total="$(wc -l < "$snapshot")"
          if [ "$total" -eq 0 ]; then
            toast "Clipboard" "History is empty"
            exit 0
          fi
          if [ "$target" -gt "$total" ]; then
            toast "Clipboard" "End of history ($total entries)"
            exit 0
          fi

          # Walk on past entries that have rotated out, in the direction of travel.
          tries=0
          line=""
          while [ "$target" -ge 1 ] && [ "$target" -le "$total" ] && [ "$tries" -lt 20 ]; do
            line="$(sed -n "''${target}p" "$snapshot")"
            if [ -n "$line" ] && copy_entry "$line"; then
              break
            fi
            line=""
            if [ "$step" = "forward" ]; then
              target=$((target - 1))
            else
              target=$((target + 1))
            fi
            tries=$((tries + 1))
          done

          if [ -z "$line" ]; then
            toast "Clipboard" "That history entry is gone"
            exit 0
          fi

          # Record the clipboard as it reads back, which is the key the next press uses to
          # decide continue-or-restart. wl-copy owns the selection before it exits, but a
          # short retry costs nothing and a lost walk is annoying.
          newhash="$(clip_hash || true)"
          waited=0
          while [ "$newhash" = "$cur" ] && [ "$waited" -lt 5 ]; do
            sleep 0.05
            newhash="$(clip_hash || true)"
            waited=$((waited + 1))
          done
          printf '%s' "$newhash" > "$hashf"
          printf '%s' "$target" > "$indexf"

          # cliphist's preview is already single-line and capped at preview-width; trim it
          # to what the toast can show and drop any control byte that survived. The trim is
          # bash substring, not `cut -c`: GNU cut counts BYTES there and would halve a
          # multi-byte character at the boundary, leaving invalid UTF-8 in the toast.
          preview="$(printf '%s' "$line" | cut -f2- | tr -d '\000-\037')"
          preview="''${preview:0:48}"
          if [ "$target" -le 1 ]; then
            toast "Clipboard - newest" "$preview"
          else
            toast "Clipboard $arrow $target of $total" "$preview"
          fi
        '';
      };
    in
    {
      # No my.* option, matching the two script modules beside it (niri-clipboard.nix,
      # niri-screencapture.nix) rather than the Noctalia patch modules, which carry one
      # because they are nixos-class and the host has to reach them. The off switch that
      # matters here is deleting the two binds from config.kdl, which hot-reloads with no
      # rebuild; a Nix toggle would be the slower way to do the same thing.
      config = lib.mkIf onNiri {
        home.packages = [ clipStep ];
      };
    };
}
