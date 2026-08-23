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
# The hint keeps the WATCHER out; the reordering the operator actually wants is done by
# hand. Every entry a step lands on is popped to the top of the history at that moment -
# a direct synchronous `cliphist store`, the same entry point the watchers use - so the
# popup (Mod+Alt+C) always shows true most-recently-used order: step onto one, one is on
# top; step onto two, two is on top with one beneath it. Stepping onto an entry is using
# it, and using it makes it the newest. This is also what makes single presses TOGGLE:
# the head is the last entry touched, so one-back from rest is the entry touched before
# it, and pressing again from rest toggles back. Alt-Tab, for the clipboard.
#
# The promotion deletes the entry's old row and inserts a fresh one (cliphist dedupe), so
# the id the frozen snapshot holds for that line dies with each promotion. The snapshot
# line is refreshed to the new head line immediately, which is what keeps unwinding back
# onto an already-visited entry decodable. Walk coherence comes from the frozen snapshot,
# never from history stability - the live list reordering under the walk is the feature.
#
# WALK STATE, and the rule that governs it: THE WALK LIVES AS LONG AS THE PRESSES KEEP
# COMING. Five files under $XDG_RUNTIME_DIR (tmpfs, user-only, gone at logout): the
# snapshot of `cliphist list` taken when the walk began, the index into it, the last
# toast's id, the millisecond time it was sent, and the millisecond birth of the current
# card. A press within one card-lifetime of the previous press continues the walk; any
# later press starts a fresh walk from a fresh snapshot. The card on screen follows the
# same presses but its own clock: it is rewritten in place while its OWN timer has slack,
# and once that drains the next press births a fresh full-timer card - so a card is on
# screen for as long as the operator keeps pressing, and what the card shows and where
# the walk stands cannot drift apart.
#
# This rule is the third design, and the two it replaced each failed live. "Continue while
# the clipboard still holds what the walk put there" reset the walk on every dictation:
# voxtype writes the clipboard on each transcription (so does the capture ladder), so the
# walk could never get past one-back. The 30-second grace window that fixed that kept the
# walk alive PAST its card, silently climbing an index the operator could no longer see.
# Position you cannot see is position you do not have: once the card is gone, the only
# honest next step is to start over from the top.
#
# Dictation still cannot strand a live walk - the snapshot is frozen, so a foreign
# clipboard write changes nothing the walk reads - and a dictation landing after the card
# expired coincides with a reset that was happening anyway. The forward key obeys the same
# rule: an overshoot is unwound while the card is up; afterwards there is no position left
# to unwind. If notify-send ever fails outright, the clock never advances and every press
# is a fresh one-entry-back - degraded, but it degrades toward the same rule: no card, no
# position.
#
# The snapshot also absorbs entries rotating out underneath it (max-items 750): a line
# whose id no longer decodes is skipped, and the walk carries on in the same direction.
#
# THE TOAST IS TRANSIENT ON PURPOSE. Walking blind is unusable - you cannot tell three back
# from five - but the preview of an entry may be a password, and Noctalia persists its
# notification history to ~/.cache/noctalia/notifications.json (last 100, on disk, visible
# in the history panel until cleared). NotificationService.qml's trySaveToHistory() returns
# early on the freedesktop `transient` hint, BEFORE it consults saveToHistory, so
# --hint=boolean:transient:true means the toast shows and is never written down. With
# respectExpireTimeout pinned true (noctalia-notifications.nix) the -t is honoured
# exactly, and -r replaces the previous toast in place so a fast walk shows one card that
# counts rather than a stack. Net exposure of a secret is one card lifetime (2.5s) on the
# local screen and nothing on disk.
#
# -r IS ONLY SAFE WHILE THE CARD'S OWN TIMER HAS SLACK, which is less obvious than "while
# it is on screen". Two daemon behaviors, both verified against the live one by watching
# for the noctalia-notifications-* layer surface: a replaces-id update of an EXPIRED card
# changes nothing visible (the daemon keeps the dead object, accepts the update, returns
# the same id, renders no popup), and a replace of a LIVE card keeps the card's ORIGINAL
# countdown - updatePopup explicitly preserves timestamp and progress, so no number of
# replaces extends a card's life past card_ms from its birth. Sender-side that means two
# clocks: replace only while the current card's BIRTH is fresher than the cutoff, and
# past that send fresh, which is what "the timer resets while you keep pressing" means in
# practice. A stale id after a daemon restart costs at most one invisible toast, and only
# if it lands inside that window.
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
          pkgs.gawk # snapshot line refresh after a promotion (see copy_entry)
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
          notif="$dir/notif-id"
          notifstamp="$dir/notif-ms"
          birthf="$dir/notif-birth"

          # The card's -t lifetime and the two cutoffs under it, each with slack for the
          # ~100ms a run takes. gap_ms bounds the press-to-press gap that keeps a walk
          # alive. birth_ms bounds how long a card may be REPLACED: Noctalia keeps the
          # original timestamp across a replace (updatePopup: "keeping original timestamp
          # and progress"), so a replaced card still dies card_ms after its BIRTH, and a
          # replace sent past that lands on a corpse and renders nothing. Past the birth
          # cutoff a press sends a fresh card with a full timer instead - which is what
          # keeps a card on screen for as long as the presses keep coming.
          card_ms=2500
          gap_ms=2400
          birth_ms=2350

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

          # The clocks. `recent` is the press-to-press gap test that decides whether the
          # walk continues; the birth test inside toast() decides replace-vs-fresh
          # separately, because a card stops being replaceable partway through a burst
          # that the walk itself survives.
          now_ms="$(date +%s%3N)"
          last_ms="$(read_num "$notifstamp" 0)"
          recent=0
          if [ $((now_ms - last_ms)) -lt "$gap_ms" ]; then recent=1; fi

          # One toast per press. While the current card is young enough, -r rewrites it
          # in place (smooth counter); once its own timer is nearly drained, the send is
          # fresh so the next thing on screen is a full-timer card, never a corpse
          # (replacing an expired card renders nothing - see the header). transient keeps
          # it out of the notification history file. A notify-send failure must never
          # break the walk; it just leaves the clocks unstamped, and unstamped clocks
          # read as "no card" next press.
          toast() {
            local prev id birth
            prev=0
            birth="$(read_num "$birthf" 0)"
            if [ "$recent" -eq 1 ] && [ $((now_ms - birth)) -lt "$birth_ms" ]; then
              prev="$(read_num "$notif" 0)"
            fi
            id="$(notify-send -a Clipboard -u low -t "$card_ms" \
                    --hint=boolean:transient:true -p -r "$prev" -- "$1" "$2" 2>/dev/null)" || return 0
            printf '%s' "$id" > "$notif"
            date +%s%3N > "$notifstamp"
            if [ "$prev" -eq 0 ]; then
              date +%s%3N > "$birthf"
            fi
          }

          # cliphist renders a non-text entry as `[[ binary data 25 KiB png 800x600 ]]`,
          # which is the only place the type survives; the database itself is untyped.
          # Anchored to the START of the preview field, never a substring of the whole
          # line: a TEXT entry can contain the marker mid-line - copied terminal output
          # of `cliphist list` does - and must not be given an image mime.
          entry_mime() {
            local pv
            pv="$(printf '%s' "$1" | cut -f2-)"
            case "$pv" in
              "[[ binary data"*)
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

          # Decode one `cliphist list` line onto the clipboard, then pop it to the top of
          # the history and refresh its snapshot row (see the header). $2 is the line's
          # position in the snapshot. Fails (and says so to the caller) when the id has
          # rotated out from under the snapshot.
          copy_entry() {
            local line tmp mime headline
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
            # Pop the entry to the top of the history so the popup shows MRU order live
            # (see the header). Then chase the id churn: dedupe just killed this
            # content's old row, so rewrite this snapshot line with the fresh head line,
            # keeping a later unwind onto it decodable. The preview-equality check is a
            # race guard: if the watcher stored a foreign copy (a dictation landing in
            # this exact moment) between our store and our list, the head is not our
            # entry, and grafting its line onto this row would make a later unwind paste
            # the wrong content - skipping the refresh merely costs that row its
            # unwindability, which the dead-row skip already tolerates. ENVIRON, not
            # awk -v, because -v mangles backslashes and a preview can contain them.
            cliphist store < "$tmp" 2>/dev/null || true
            headline="$(cliphist list 2>/dev/null | head -n 1 || true)"
            if [ -n "$headline" ] && [ -n "''${2:-}" ] &&
              [ "$(printf '%s' "$headline" | cut -f2-)" = "$(printf '%s' "$line" | cut -f2-)" ]; then
              HEADLINE="$headline" awk -v n="$2" \
                'NR==n{print ENVIRON["HEADLINE"]; next}{print}' \
                "$snapshot" > "$snapshot.new" && mv "$snapshot.new" "$snapshot"
            fi
            rm -f "$tmp"
          }

          # The walk lives as long as the presses keep coming (see the header): continue
          # while the gap since the last press is under the card lifetime, start over
          # once the operator has let the card die.
          walking=0
          index=1
          if [ -s "$snapshot" ] && [ "$recent" -eq 1 ]; then
            walking=1
            index="$(read_num "$indexf" 1)"
          fi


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
            if [ -n "$line" ] && copy_entry "$line" "$target"; then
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
