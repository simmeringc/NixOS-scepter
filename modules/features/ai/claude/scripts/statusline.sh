#!/usr/bin/env bash
# Claude Code statusline — Max-plan aware
# Layout:  dir on branch +A -R · model · ctx ▰▰▰▱▱▱▱▱▱▱ 28% · 5h ▰▰▱▱▱▱▱▱▱▱ 23% (3h12m) · wk 41%
# Replaces $cost (meaningless on Max) with native rate_limits (Claude Code v2.1.80+).

input=$(cat)

# --- one jq call, newline-per-field, into array via while-read
# (macOS bash 3.2 has no mapfile; read -a with whitespace IFS collapses empties)
F=()
while IFS= read -r line; do F+=("$line"); done < <(jq -r '
  (.model.display_name // ""),
  (.workspace.current_dir // .cwd // ""),
  (.context_window.used_percentage // ""),
  (.context_window.context_window_size // 200000),
  (.context_window.total_input_tokens // 0),
  ((.context_window.current_usage.input_tokens // 0)
    + (.context_window.current_usage.cache_creation_input_tokens // 0)
    + (.context_window.current_usage.cache_read_input_tokens     // 0)),
  (.context_window.exceeds_200k_tokens // false),
  (.rate_limits.five_hour.used_percentage // ""),
  (.rate_limits.five_hour.resets_at // ""),
  (.rate_limits.seven_day.used_percentage // ""),
  (.rate_limits.seven_day.resets_at // ""),
  (.output_style.name // ""),
  (.workspace.git_worktree // ""),
  (.worktree.original_branch // ""),
  ((.workspace.added_dirs // []) | length),
  (.cost.total_duration_ms // 0),
  (.effort.level // ""),
  (.thinking.enabled // false)
' <<<"$input")

model=${F[0]}
dir=${F[1]}
ctx_pct_native=${F[2]}
ctx_size=${F[3]}
ctx_total_in=${F[4]}
ctx_used=${F[5]}
ctx_over=${F[6]}
fh_pct=${F[7]}
fh_reset=${F[8]}
wk_pct=${F[9]}
wk_reset=${F[10]}
out_style=${F[11]}
wt_name=${F[12]}        # workspace.git_worktree (any worktree)
wt_origin=${F[13]}      # worktree.original_branch (--worktree sessions)
added_n=${F[14]}        # /add-dir count
duration_ms=${F[15]}    # cost.total_duration_ms (wall-clock session time)
effort=${F[16]}         # effort.level (low/medium/high/xhigh/max)
thinking_on=${F[17]}    # thinking.enabled

# --- context % vs auto-compact threshold (80% of window = ~160k usable)
if [ -n "$ctx_pct_native" ] && [ "$ctx_pct_native" != "null" ]; then
  ctx_pct=${ctx_pct_native%.*}
else
  threshold=$(( ctx_size * 80 / 100 ))
  if [ "$threshold" -gt 0 ]; then
    ctx_pct=$(( ctx_used * 100 / threshold ))
  else
    ctx_pct=0
  fi
fi
[ "${ctx_pct:-0}" -gt 100 ] 2>/dev/null && ctx_pct=100
ctx_pct=${ctx_pct:-0}

# numeric trim
fh_pct=${fh_pct%.*}; wk_pct=${wk_pct%.*}

# --- colors
RESET=$'\033[0m'
GRAY=$'\033[0;90m'
DIM=$'\033[2m'
BLUE=$'\033[0;34m'
CYAN=$'\033[0;36m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[0;33m'
RED=$'\033[0;31m'
MAGENTA=$'\033[1;35m'

color_for() {  # int percent → ansi color
  local p=${1:-0}
  if   [ "$p" -lt 50 ]; then printf '%s' "$GREEN"
  elif [ "$p" -lt 75 ]; then printf '%s' "$YELLOW"
  elif [ "$p" -lt 90 ]; then printf '%s' "$RED"
  else                       printf '%s' "$MAGENTA"
  fi
}

bar() {  # int percent → 10-cell block bar
  local p=${1:-0} w=10 i fi out=""
  [ "$p" -lt 0 ] 2>/dev/null && p=0
  [ "$p" -gt 100 ] 2>/dev/null && p=100
  fi=$(( p * w / 100 ))
  for ((i=0; i<fi; i++)); do out+="▰"; done
  for ((i=fi; i<w; i++)); do out+="▱"; done
  printf '%s' "$out"
}

eta() {  # epoch-seconds → "2d 4h" / "1h23m" / "12m"
  [ -z "$1" ] && return
  local now t diff d h m
  now=$(date +%s); t=$1
  diff=$(( t - now )); [ "$diff" -lt 0 ] && diff=0
  d=$(( diff / 86400 ))
  h=$(( (diff % 86400) / 3600 ))
  m=$(( (diff % 3600) / 60 ))
  if   [ "$d" -gt 0 ]; then printf '%dd%dh' "$d" "$h"
  elif [ "$h" -gt 0 ]; then printf '%dh%02dm' "$h" "$m"
  else                      printf '%dm' "$m"
  fi
}

# --- worktree detection (JSON first, fallback to git plumbing)
# workspace.git_worktree is set for ANY git worktree (including those entered manually)
# Fallback: compare --git-dir vs --git-common-dir (different = worktree)
cd "$dir" 2>/dev/null || cd /
in_worktree=0
if [ -n "$wt_name" ]; then
  in_worktree=1
elif git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  gd=$(git rev-parse --git-dir 2>/dev/null)
  gc=$(git rev-parse --git-common-dir 2>/dev/null)
  if [ -n "$gd" ] && [ -n "$gc" ] && [ "$gd" != "$gc" ]; then
    in_worktree=1
    [ -z "$wt_name" ] && wt_name=$(basename "$(git rev-parse --show-toplevel 2>/dev/null)")
  fi
fi

# --- git segment
git_seg=""
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  branch=$(git branch --show-current 2>/dev/null)
  if [ -z "$branch" ]; then
    sha=$(git rev-parse --short HEAD 2>/dev/null)
    branch="@${sha:-detached}"
  fi
  diff_stats=$(git diff --numstat HEAD 2>/dev/null | awk '{a+=$1;r+=$2} END{printf "%d %d", a+0, r+0}')
  added=${diff_stats% *}
  removed=${diff_stats#* }
  git_seg=" ${GRAY}on${RESET} ${YELLOW}${branch}${RESET}"
  if [ "$in_worktree" = "1" ]; then
    if [ -n "$wt_origin" ] && [ "$wt_origin" != "$branch" ]; then
      git_seg+=" ${GRAY}⎇${RESET} ${DIM}${wt_origin}${RESET}"   # --worktree session: show origin branch
    else
      git_seg+=" ${GRAY}⎇${RESET} ${DIM}${wt_name:-wt}${RESET}"  # generic worktree: show worktree name
    fi
  fi
  [ "${added:-0}" -gt 0 ]   && git_seg+=" ${GREEN}+${added}${RESET}"
  [ "${removed:-0}" -gt 0 ] && git_seg+=" ${RED}-${removed}${RESET}"
fi

dir_name=$(basename "$dir")
[ "${added_n:-0}" -gt 0 ] && dir_name+="${DIM}+${added_n}${RESET}"  # /add-dir count
SEP=" ${GRAY}·${RESET} "

# --- effort + thinking suffix on model name (sticky — built-in toast fades after ~3s)
effort_str=""
if [ -n "$effort" ]; then
  case "$effort" in
    max)    effort_color="$MAGENTA" ;;
    xhigh)  effort_color="$MAGENTA" ;;
    high)   effort_color="$RED" ;;
    medium) effort_color="$YELLOW" ;;
    low)    effort_color="$DIM" ;;
    *)      effort_color="$GRAY" ;;
  esac
  effort_str=" ${effort_color}${effort}${RESET}"
fi
[ "$thinking_on" = "true" ] && effort_str+=" ${GRAY}think${RESET}"

# --- token display: 12k / 15k / 1.2M
fmt_tokens() {
  local n=${1:-0}
  if   [ "$n" -ge 1000000 ]; then printf '%d.%dM' "$((n/1000000))" "$(((n%1000000)/100000))"
  elif [ "$n" -ge 1000 ];    then printf '%dk'    "$((n/1000))"
  else printf '%d' "$n"
  fi
}
tok_str=""
[ "${ctx_total_in:-0}" -gt 0 ] && tok_str=" ${DIM}$(fmt_tokens "$ctx_total_in")${RESET}"

# --- segments
ctx_color=$(color_for "$ctx_pct")
ctx_label="ctx"
[ "$ctx_over" = "true" ] && ctx_label="ctx!"
ctx_seg="${GRAY}${ctx_label}${RESET} ${ctx_color}$(bar "$ctx_pct") ${ctx_pct}%${RESET}${tok_str}"

rl_seg=""
if [ -n "$fh_pct" ]; then
  fh_color=$(color_for "$fh_pct")
  fh_eta=$(eta "$fh_reset")
  rl_seg+="${SEP}${GRAY}5h${RESET} ${fh_color}$(bar "$fh_pct") ${fh_pct}%${RESET}"
  [ -n "$fh_eta" ] && rl_seg+=" ${DIM}${fh_eta}${RESET}"
  if [ -n "$wk_pct" ]; then
    wk_color=$(color_for "$wk_pct")
    wk_eta=$(eta "$wk_reset")
    rl_seg+="${SEP}${GRAY}wk${RESET} ${wk_color}${wk_pct}%${RESET}"
    [ -n "$wk_eta" ] && rl_seg+=" ${DIM}${wk_eta}${RESET}"
  fi
else
  rl_seg+="${SEP}${DIM}5h —${RESET}"
fi

dur_seg=""
if [ "${duration_ms:-0}" -ge 60000 ] 2>/dev/null; then  # hide < 1min
  dur_s=$(( duration_ms / 1000 ))
  dh=$(( dur_s / 3600 )); dm=$(( (dur_s % 3600) / 60 ))
  if [ "$dh" -gt 0 ]; then dur_str=$(printf '%dh%02dm' "$dh" "$dm")
  else                     dur_str=$(printf '%dm' "$dm")
  fi
  dur_seg="${SEP}${DIM}up ${dur_str}${RESET}"
fi

style_seg=""
[ -n "$out_style" ] && [ "$out_style" != "default" ] && style_seg="${SEP}${DIM}${out_style}${RESET}"

# --- caveman badge (plugin reads its own flag file — passes nothing on stdin)
cv_seg=""
cv_script="$HOME/.claude/plugins/marketplaces/caveman/hooks/caveman-statusline.sh"
if [ -x "$cv_script" ] || [ -f "$cv_script" ]; then
  cv_out=$(bash "$cv_script" 2>/dev/null)
  [ -n "$cv_out" ] && cv_seg=" ${cv_out}"
fi

# --- output
printf '%s%s%s%s%s%s%s%s%s%s%s\n' \
  "$BLUE" "$dir_name" "$RESET" \
  "$git_seg" \
  "$SEP" "$CYAN" "$model" "$RESET" "${effort_str}${cv_seg}" \
  "$SEP" "${ctx_seg}${rl_seg}${dur_seg}${style_seg}"
