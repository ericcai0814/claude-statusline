#!/bin/bash
# Claude Code Statusline — refined dark editor aesthetic
# Receives JSON via stdin from Claude Code
set -f
export PATH="$HOME/.local/bin:$PATH"

input=$(cat)

# ── Extract fields ───────────────────────────────────
model=$(echo "$input" | jq -r '.model.display_name // "unknown"')
remaining=$(echo "$input" | jq -r '.context_window.remaining_percentage // empty')
style=$(echo "$input" | jq -r '.output_style.name // "default"')
cwd=$(echo "$input" | jq -r '.cwd // empty')
project_dir=$(echo "$input" | jq -r '.workspace.project_dir // empty')
git_worktree=$(echo "$input" | jq -r '.workspace.git_worktree // empty')
repo_owner=$(echo "$input" | jq -r '.workspace.repo.owner // empty')
repo_name=$(echo "$input" | jq -r '.workspace.repo.name // empty')
pr_number=$(echo "$input" | jq -r '.pr.number // empty')
pr_state=$(echo "$input" | jq -r '.pr.review_state // empty')
vim_mode=$(echo "$input" | jq -r '.vim.mode // empty')
effort_raw=$(echo "$input" | jq -r '.effort.level // empty')

# ── Truecolor palette ────────────────────────────────
R=$'\033[0m'
dim=$'\033[2m'
bold=$'\033[1m'

# Rate-limit bar palette
rl_green=$'\033[38;2;80;200;130m'
rl_yellow=$'\033[38;2;230;200;0m'
rl_orange=$'\033[38;2;255;176;85m'
rl_red=$'\033[38;2;255;85;85m'
rl_white=$'\033[38;2;200;205;215m'

# ── Powerline glyphs & palette ───────────────────────
# Both glyphs live in the Unicode Private Use Area → they need a Powerline /
# Nerd font (e.g. MesloLGS NF, FiraCode Nerd Font), otherwise they render as
# tofu. Swap ARR for "❯" if no patched font is available.
ARR=""        #  U+E0B0 — solid divider (between differently-coloured segments)
SOFT=""       #  U+E0B1 — thin divider (between same-coloured neighbours)
GIT_GLYPH=""  #  U+E0A0 — branch icon

# Segment backgrounds (R;G;B)
pl_model_bg="69;71;90"        # surface1
pl_path_bg="49;50;68"         # surface0
pl_git_bg="54;58;79"
pl_repo_bg="42;44;60"
pl_ctx_bg="49;50;68"          # neutral — the gauge carries the status colour
pl_effort_bg="59;50;84"       # dark mauve
pl_style_bg="40;42;54"
pl_grey_bg="69;71;90"
pl_green_bg="47;79;58"
pl_orange_bg="110;66;30"
pl_sky_bg="32;55;72"
pl_mauve_bg="59;50;84"

# Segment foregrounds (R;G;B)
pl_model_fg="137;180;250"     # blue
pl_path_fg="148;226;213"      # teal
pl_git_fg="230;195;100"       # yellow
pl_gitdirty_fg="250;179;135"  # peach
pl_repo_fg="137;220;235"      # sky
pl_effort_fg="203;166;247"    # mauve
pl_muted_fg="166;173;200"     # subtext
pl_light="205;214;244"        # text

# ── Helper functions ─────────────────────────────────

# Shorten path: project_name[/sub/path] or last-two segments
shorten_path() {
  local cwd_val=$1
  local proj_val=$2
  if [ -n "$proj_val" ] && [ "$cwd_val" != "$proj_val" ]; then
    local proj_name
    proj_name=$(basename "$proj_val")
    local sub_path="${cwd_val#"$proj_val"/}"
    echo "${proj_name}/${sub_path}"
  elif [ -n "$proj_val" ]; then
    basename "$proj_val"
  elif [ -n "$cwd_val" ]; then
    echo "$cwd_val" | rev | cut -d'/' -f1-2 | rev
  fi
}

# Git branch from cwd (skipping optional locks, no output on failure)
get_git_branch() {
  local dir="$1"
  [ -z "$dir" ] && return
  git -C "$dir" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null \
    || git -C "$dir" --no-optional-locks rev-parse --short HEAD 2>/dev/null
}

# Git dirty state: returns "dirty" if there are unstaged/staged changes
get_git_dirty() {
  local dir="$1"
  [ -z "$dir" ] && return
  if ! git -C "$dir" --no-optional-locks diff --quiet 2>/dev/null \
     || ! git -C "$dir" --no-optional-locks diff --cached --quiet 2>/dev/null; then
    echo "dirty"
  fi
}

# Context gauge: 10-slot bar + percentage. Emits foreground-only colour codes
# (no full reset) so it can nest inside a powerline segment without wiping the
# segment background — the caller's segment bg stays active throughout.
build_gauge() {
  local pct=$1 slots=10
  local filled=$(( pct * slots / 100 ))
  local empty=$(( slots - filled ))
  local c="120;220;160"                 # green — ok
  [ "$pct" -le 50 ] && c="230;195;100"  # yellow — warn
  [ "$pct" -le 25 ] && c="255;160;80"   # orange — low
  [ "$pct" -le 10 ] && c="240;90;90"    # red — critical
  local bar="\033[38;2;${c}m" i
  for ((i=0; i<filled; i++)); do bar+="▪"; done
  bar+="\033[38;2;108;112;134m"         # overlay grey — empty slots
  for ((i=0; i<empty; i++)); do bar+="▫"; done
  bar+=" \033[38;2;${c}m${pct}%"
  printf "%b" "$bar"
}

# Rate limit color (used = higher is worse)
rl_color() {
  local pct=$1
  if [ "$pct" -ge 90 ]; then printf "%s" "$rl_red"
  elif [ "$pct" -ge 70 ]; then printf "%s" "$rl_yellow"
  elif [ "$pct" -ge 50 ]; then printf "%s" "$rl_orange"
  else printf "%s" "$rl_green"
  fi
}

# Rate limit dot bar
build_bar() {
  local pct=$1 width=$2
  [ "$pct" -lt 0 ] 2>/dev/null && pct=0
  [ "$pct" -gt 100 ] 2>/dev/null && pct=100
  local filled=$(( pct * width / 100 ))
  local empty=$(( width - filled ))
  local bc; bc=$(rl_color "$pct")
  local s="" i
  for ((i=0; i<filled; i++)); do s+="●"; done
  local e=""
  for ((i=0; i<empty; i++)); do e+="○"; done
  printf "${bc}${s}${dim}${e}${R}"
}

# ISO 8601 → epoch (macOS + Linux)
iso_to_epoch() {
  local iso_str="$1"
  local epoch
  epoch=$(date -d "${iso_str}" +%s 2>/dev/null)
  [ -n "$epoch" ] && { echo "$epoch"; return 0; }
  local stripped="${iso_str%%.*}"
  stripped="${stripped%%Z}"; stripped="${stripped%%+*}"
  stripped="${stripped%%-[0-9][0-9]:[0-9][0-9]}"
  if [[ "$iso_str" == *"Z"* ]] || [[ "$iso_str" == *"+00:00"* ]]; then
    epoch=$(env TZ=UTC date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null)
  else
    epoch=$(date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null)
  fi
  [ -n "$epoch" ] && { echo "$epoch"; return 0; }
  return 1
}

format_reset_time() {
  local iso_str="$1" fmt="$2"
  [ -z "$iso_str" ] || [ "$iso_str" = "null" ] && return
  local epoch; epoch=$(iso_to_epoch "$iso_str")
  [ -z "$epoch" ] && return
  local r=""
  case "$fmt" in
    time)
      r=$(date -d "@$epoch" +"%l:%M%P" 2>/dev/null | sed 's/^ //; s/\.//g')
      [ -z "$r" ] && r=$(date -j -r "$epoch" +"%l:%M%p" 2>/dev/null | sed 's/^ //; s/\.//g' | tr '[:upper:]' '[:lower:]')
      ;;
    datetime)
      r=$(date -d "@$epoch" +"%b %-d, %l:%M%P" 2>/dev/null | sed 's/  / /g; s/^ //; s/\.//g')
      [ -z "$r" ] && r=$(date -j -r "$epoch" +"%b %-d, %l:%M%p" 2>/dev/null | sed 's/  / /g; s/^ //; s/\.//g' | tr '[:upper:]' '[:lower:]')
      ;;
    *)
      r=$(date -d "@$epoch" +"%b %-d" 2>/dev/null)
      [ -z "$r" ] && r=$(date -j -r "$epoch" +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
      ;;
  esac
  printf "%s" "$r"
}

# OAuth token lookup
get_oauth_token() {
  local token=""
  [ -n "$CLAUDE_CODE_OAUTH_TOKEN" ] && { echo "$CLAUDE_CODE_OAUTH_TOKEN"; return 0; }
  local creds_file="${HOME}/.claude/.credentials.json"
  if [ -f "$creds_file" ]; then
    token=$(jq -r '.claudeAiOauth.accessToken // empty' "$creds_file" 2>/dev/null)
    [ -n "$token" ] && [ "$token" != "null" ] && { echo "$token"; return 0; }
  fi
  if command -v security >/dev/null 2>&1; then
    local blob; blob=$(security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null)
    if [ -n "$blob" ]; then
      token=$(echo "$blob" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
      [ -n "$token" ] && [ "$token" != "null" ] && { echo "$token"; return 0; }
    fi
  fi
  if command -v secret-tool >/dev/null 2>&1; then
    local blob; blob=$(timeout 2 secret-tool lookup service "Claude Code-credentials" 2>/dev/null)
    if [ -n "$blob" ]; then
      token=$(echo "$blob" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
      [ -n "$token" ] && [ "$token" != "null" ] && { echo "$token"; return 0; }
    fi
  fi
  echo ""
}

# ── Read effort level ────────────────────────────────
# Prefer live session effort from JSON; fall back to settings.json
effort="$effort_raw"
if [ -z "$effort" ]; then
  settings_path="$HOME/.claude/settings.json"
  [ -f "$settings_path" ] && effort=$(jq -r '.effortLevel // empty' "$settings_path" 2>/dev/null)
fi

# ── Segment: model ───────────────────────────────────
# Strip "Claude" prefix and version suffix for compactness, e.g. "claude-sonnet-4-5" → "Sonnet 4.5"
model_short=$(echo "$model" | sed -E \
  's/Claude //i; s/ \([^)]*\)//g; s/claude-//i')

# ── Segment: path ────────────────────────────────────
dir_display=$(shorten_path "$cwd" "$project_dir")

# ── Segment: git ─────────────────────────────────────
git_dir="${cwd:-$project_dir}"
branch=$(get_git_branch "$git_dir")
dirty=$(get_git_dirty "$git_dir")

# ── Collect powerline segments ───────────────────────
# Each segment is a (background, foreground, text) triple. add_seg skips empty
# text, so conditional segments (vim / PR / effort) simply omit themselves.
seg_bg=(); seg_fg=(); seg_tx=()
add_seg() {  # $1=bg  $2=fg  $3=text   (bg/fg are R;G;B triplets; text has no resets)
  [ -z "$3" ] && return
  seg_bg+=("$1"); seg_fg+=("$2"); seg_tx+=("$3")
}

# vim mode (leftmost, only when active)
if [ -n "$vim_mode" ]; then
  case "$vim_mode" in
    INSERT)   add_seg "$pl_green_bg" "$pl_light" "I" ;;
    VISUAL*)  add_seg "$pl_mauve_bg" "$pl_light" "V" ;;
    *)        add_seg "$pl_grey_bg"  "$pl_light" "N" ;;
  esac
fi

# model
add_seg "$pl_model_bg" "$pl_model_fg" "$model_short"

# path
[ -n "$dir_display" ] && add_seg "$pl_path_bg" "$pl_path_fg" "$dir_display"

# git branch / worktree (prefixed with the powerline branch glyph)
if [ -n "$branch" ]; then
  if [ -n "$dirty" ]; then
    add_seg "$pl_git_bg" "$pl_gitdirty_fg" "${GIT_GLYPH} ${branch}*"
  else
    add_seg "$pl_git_bg" "$pl_git_fg" "${GIT_GLYPH} ${branch}"
  fi
elif [ -n "$git_worktree" ]; then
  add_seg "$pl_git_bg" "$pl_git_fg" "${GIT_GLYPH} ${git_worktree}"
fi

# repo (only when no PR is shown)
if [ -n "$repo_owner" ] && [ -n "$repo_name" ] && [ -z "$pr_number" ]; then
  add_seg "$pl_repo_bg" "$pl_repo_fg" "${repo_owner}/${repo_name}"
fi

# PR badge
if [ -n "$pr_number" ]; then
  case "$pr_state" in
    approved)           add_seg "$pl_green_bg"  "$pl_light" "✔ #${pr_number}" ;;
    changes_requested)  add_seg "$pl_orange_bg" "$pl_light" "✎ #${pr_number}" ;;
    draft)              add_seg "$pl_grey_bg"   "$pl_light" "⊘ #${pr_number}" ;;
    *)                  add_seg "$pl_sky_bg"    "$pl_light" "⌥ #${pr_number}" ;;
  esac
fi

# context window (gauge + % on a neutral segment)
if [ -n "$remaining" ]; then
  add_seg "$pl_ctx_bg" "$pl_light" "$(build_gauge "$remaining")"
else
  add_seg "$pl_ctx_bg" "$pl_muted_fg" "▫▫▫▫▫▫▫▫▫▫ —%"
fi

# effort (only when set)
case "$effort" in
  xhigh|max)  add_seg "$pl_effort_bg" "$pl_effort_fg" "◆ ${effort}" ;;
  high)       add_seg "$pl_effort_bg" "$pl_effort_fg" "◈ ${effort}" ;;
  medium)     add_seg "$pl_style_bg"  "$pl_muted_fg"  "◇ ${effort}" ;;
  low)        add_seg "$pl_style_bg"  "$pl_muted_fg"  "◌ ${effort}" ;;
esac

# output style (only when non-default)
[ "$style" != "default" ] && [ -n "$style" ] && add_seg "$pl_style_bg" "$pl_muted_fg" "$style"

# ── Render powerline line ────────────────────────────
# Between two segments the divider's fg = left bg and bg = right bg, so the
# solid triangle fades the previous colour into the next. The trailing arrow
# fades the last segment into the terminal's default background.
out=""; prev_bg=""
for i in "${!seg_bg[@]}"; do
  bg="${seg_bg[$i]}"; fg="${seg_fg[$i]}"; tx="${seg_tx[$i]}"
  if [ -n "$prev_bg" ]; then
    if [ "$prev_bg" = "$bg" ]; then
      out+="\033[48;2;${bg};38;2;108;112;134m${SOFT}"  # same bg → thin divider
    else
      out+="\033[38;2;${prev_bg};48;2;${bg}m${ARR}"    # colour change → solid arrow
    fi
  fi
  out+="\033[48;2;${bg};38;2;${fg}m ${tx} "
  prev_bg="$bg"
done
out+="\033[0m\033[38;2;${prev_bg}m${ARR}\033[0m"

printf "%b\n" "$out"

# ── Fetch usage data (cached 60s) ────────────────────
cache_file="/tmp/claude/statusline-usage-cache.json"
cache_max_age=60
mkdir -p /tmp/claude

needs_refresh=true
usage_data=""

if [ -f "$cache_file" ]; then
  cache_mtime=$(stat -c %Y "$cache_file" 2>/dev/null || stat -f %m "$cache_file" 2>/dev/null)
  now=$(date +%s)
  cache_age=$(( now - cache_mtime ))
  if [ "$cache_age" -lt "$cache_max_age" ]; then
    needs_refresh=false
    usage_data=$(cat "$cache_file" 2>/dev/null)
  fi
fi

if $needs_refresh; then
  token=$(get_oauth_token)
  if [ -n "$token" ] && [ "$token" != "null" ]; then
    response=$(curl -s --max-time 5 \
      -H "Accept: application/json" \
      -H "Content-Type: application/json" \
      -H "Authorization: Bearer $token" \
      -H "anthropic-beta: oauth-2025-04-20" \
      -H "User-Agent: claude-code/2.1.34" \
      "https://api.anthropic.com/api/oauth/usage" 2>/dev/null)
    if [ -n "$response" ] && echo "$response" | jq -e '.five_hour' >/dev/null 2>&1; then
      usage_data="$response"
      echo "$response" > "$cache_file"
    fi
  fi
  if [ -z "$usage_data" ] && [ -f "$cache_file" ]; then
    usage_data=$(cat "$cache_file" 2>/dev/null)
  fi
fi

# ── Rate limit output ────────────────────────────────
if [ -n "$usage_data" ] && echo "$usage_data" | jq -e . >/dev/null 2>&1; then
  bar_width=10

  five_hour_pct=$(echo "$usage_data" | jq -r '.five_hour.utilization // 0' | awk '{printf "%.0f", $1}')
  five_hour_reset_iso=$(echo "$usage_data" | jq -r '.five_hour.resets_at // empty')
  five_hour_reset=$(format_reset_time "$five_hour_reset_iso" "time")
  five_hour_bar=$(build_bar "$five_hour_pct" "$bar_width")
  five_hour_pct_color=$(rl_color "$five_hour_pct")
  five_hour_pct_fmt=$(printf "%3d" "$five_hour_pct")

  rate_lines="${rl_white}current${R} ${five_hour_bar} ${five_hour_pct_color}${five_hour_pct_fmt}%${R} ${dim}⟳${R} ${rl_white}${five_hour_reset}${R}"

  seven_day_pct=$(echo "$usage_data" | jq -r '.seven_day.utilization // 0' | awk '{printf "%.0f", $1}')
  seven_day_reset_iso=$(echo "$usage_data" | jq -r '.seven_day.resets_at // empty')
  seven_day_reset=$(format_reset_time "$seven_day_reset_iso" "datetime")
  seven_day_bar=$(build_bar "$seven_day_pct" "$bar_width")
  seven_day_pct_color=$(rl_color "$seven_day_pct")
  seven_day_pct_fmt=$(printf "%3d" "$seven_day_pct")

  rate_lines+="\n${rl_white}weekly${R}  ${seven_day_bar} ${seven_day_pct_color}${seven_day_pct_fmt}%${R} ${dim}⟳${R} ${rl_white}${seven_day_reset}${R}"

  extra_enabled=$(echo "$usage_data" | jq -r '.extra_usage.is_enabled // false')
  if [ "$extra_enabled" = "true" ]; then
    extra_pct=$(echo "$usage_data" | jq -r '.extra_usage.utilization // 0' | awk '{printf "%.0f", $1}')
    extra_used=$(echo "$usage_data" | jq -r '.extra_usage.used_credits // 0' | awk '{printf "%.2f", $1/100}')
    extra_limit=$(echo "$usage_data" | jq -r '.extra_usage.monthly_limit // 0' | awk '{printf "%.2f", $1/100}')
    extra_bar=$(build_bar "$extra_pct" "$bar_width")
    extra_pct_color=$(rl_color "$extra_pct")

    extra_reset=$(date -d "$(date +%Y-%m-01) +1 month" +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
    if [ -z "$extra_reset" ]; then
      extra_reset=$(date -v+1m -v1d +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
    fi

    rate_lines+="\n${rl_white}extra${R}   ${extra_bar} ${extra_pct_color}\$${extra_used}${dim}/${R}${rl_white}\$${extra_limit}${R}"
    rate_lines+="\n${dim}resets ${R}${rl_white}${extra_reset}${R}"
  fi

  printf "%b\n" "$rate_lines"
fi

exit 0
