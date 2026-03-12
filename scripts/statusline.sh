#!/bin/bash
# Claude Code Statusline - shows remaining context with visual gauge
# Receives JSON via stdin from Claude Code
set -f

input=$(cat)

# Extract fields with fallbacks
model=$(echo "$input" | jq -r '.model.display_name // "unknown"')
remaining=$(echo "$input" | jq -r '.context_window.remaining_percentage // empty')
cost=$(echo "$input" | jq -r '.cost.total_cost_usd // 0')
style=$(echo "$input" | jq -r '.output_style.name // "default"')
duration_ms=$(echo "$input" | jq -r '.cost.total_duration_ms // 0')
lines_added=$(echo "$input" | jq -r '.cost.total_lines_added // 0')
lines_removed=$(echo "$input" | jq -r '.cost.total_lines_removed // 0')
exceeds_200k=$(echo "$input" | jq -r '.exceeds_200k_tokens // false')
cwd=$(echo "$input" | jq -r '.cwd // empty')
project_dir=$(echo "$input" | jq -r '.workspace.project_dir // empty')

# ── ANSI color codes ─────────────────────────────────
R='\033[0m'
G='\033[32m'
DG='\033[90m'
Y='\033[33m'
RED='\033[31m'
C='\033[36m'
M='\033[35m'
W='\033[37m'

# ── RGB colors (for rate limit bars) ─────────────────
rgb_green='\033[38;2;0;175;80m'
rgb_yellow='\033[38;2;230;200;0m'
rgb_orange='\033[38;2;255;176;85m'
rgb_red='\033[38;2;255;85;85m'
rgb_white='\033[38;2;220;220;220m'
rgb_magenta='\033[38;2;180;140;255m'
dim='\033[2m'

# ── Helper functions ─────────────────────────────────

# Format duration: ms -> Xm Ys
format_duration() {
  local ms=$1
  local total_sec=$(( ms / 1000 ))
  local min=$(( total_sec / 60 ))
  local sec=$(( total_sec % 60 ))
  if [ "$min" -gt 0 ]; then
    echo "${min}m ${sec}s"
  else
    echo "${sec}s"
  fi
}

# Build context gauge bar: 10 segments using █░
build_gauge() {
  local pct=$1
  local filled=$(( pct / 10 ))
  local empty=$(( 10 - filled ))

  local color="$G"
  if [ "$pct" -le 20 ]; then
    color="$RED"
  elif [ "$pct" -le 50 ]; then
    color="$Y"
  fi

  local bar="${color}"
  for ((i=0; i<filled; i++)); do bar+="█"; done
  bar+="${DG}"
  for ((i=0; i<empty; i++)); do bar+="░"; done
  bar+="${R}"

  echo "$bar"
}

# Shorten path: show project name + relative subdir
shorten_path() {
  local cwd_val=$1
  local proj_val=$2

  if [ -n "$proj_val" ] && [ "$cwd_val" != "$proj_val" ]; then
    local proj_name=$(basename "$proj_val")
    local sub_path="${cwd_val#"$proj_val"/}"
    echo "${proj_name}/${sub_path}"
  elif [ -n "$proj_val" ]; then
    basename "$proj_val"
  elif [ -n "$cwd_val" ]; then
    echo "$cwd_val" | rev | cut -d'/' -f1-2 | rev
  fi
}

# Color for percentage (rate limit) — higher = more danger
color_for_pct() {
  local pct=$1
  if [ "$pct" -ge 90 ]; then printf "$rgb_red"
  elif [ "$pct" -ge 70 ]; then printf "$rgb_yellow"
  elif [ "$pct" -ge 50 ]; then printf "$rgb_orange"
  else printf "$rgb_green"
  fi
}

# Build rate limit bar: ●○ style, 10 segments
build_bar() {
  local pct=$1
  local width=$2
  [ "$pct" -lt 0 ] 2>/dev/null && pct=0
  [ "$pct" -gt 100 ] 2>/dev/null && pct=100

  local filled=$(( pct * width / 100 ))
  local empty=$(( width - filled ))
  local bar_color
  bar_color=$(color_for_pct "$pct")

  local filled_str="" empty_str=""
  for ((i=0; i<filled; i++)); do filled_str+="●"; done
  for ((i=0; i<empty; i++)); do empty_str+="○"; done

  printf "${bar_color}${filled_str}${dim}${empty_str}${R}"
}

# ISO 8601 → epoch (supports macOS date -j and Linux date -d)
iso_to_epoch() {
  local iso_str="$1"

  local epoch
  epoch=$(date -d "${iso_str}" +%s 2>/dev/null)
  if [ -n "$epoch" ]; then
    echo "$epoch"
    return 0
  fi

  local stripped="${iso_str%%.*}"
  stripped="${stripped%%Z}"
  stripped="${stripped%%+*}"
  stripped="${stripped%%-[0-9][0-9]:[0-9][0-9]}"

  if [[ "$iso_str" == *"Z"* ]] || [[ "$iso_str" == *"+00:00"* ]] || [[ "$iso_str" == *"-00:00"* ]]; then
    epoch=$(env TZ=UTC date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null)
  else
    epoch=$(date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null)
  fi

  if [ -n "$epoch" ]; then
    echo "$epoch"
    return 0
  fi

  return 1
}

# epoch → human-readable time (time / datetime / date)
format_reset_time() {
  local iso_str="$1"
  local style="$2"
  [ -z "$iso_str" ] || [ "$iso_str" = "null" ] && return

  local epoch
  epoch=$(iso_to_epoch "$iso_str")
  [ -z "$epoch" ] && return

  local result=""
  case "$style" in
    time)
      result=$(date -j -r "$epoch" +"%l:%M%p" 2>/dev/null | sed 's/^ //; s/\.//g' | tr '[:upper:]' '[:lower:]')
      [ -z "$result" ] && result=$(date -d "@$epoch" +"%l:%M%P" 2>/dev/null | sed 's/^ //; s/\.//g')
      ;;
    datetime)
      result=$(date -j -r "$epoch" +"%b %-d, %l:%M%p" 2>/dev/null | sed 's/  / /g; s/^ //; s/\.//g' | tr '[:upper:]' '[:lower:]')
      [ -z "$result" ] && result=$(date -d "@$epoch" +"%b %-d, %l:%M%P" 2>/dev/null | sed 's/  / /g; s/^ //; s/\.//g')
      ;;
    *)
      result=$(date -j -r "$epoch" +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
      [ -z "$result" ] && result=$(date -d "@$epoch" +"%b %-d" 2>/dev/null)
      ;;
  esac
  printf "%s" "$result"
}

# OAuth token: env var → macOS Keychain → credentials file → Linux secret-tool
get_oauth_token() {
  local token=""

  if [ -n "$CLAUDE_CODE_OAUTH_TOKEN" ]; then
    echo "$CLAUDE_CODE_OAUTH_TOKEN"
    return 0
  fi

  if command -v security >/dev/null 2>&1; then
    local blob
    blob=$(security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null)
    if [ -n "$blob" ]; then
      token=$(echo "$blob" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
      if [ -n "$token" ] && [ "$token" != "null" ]; then
        echo "$token"
        return 0
      fi
    fi
  fi

  local creds_file="${HOME}/.claude/.credentials.json"
  if [ -f "$creds_file" ]; then
    token=$(jq -r '.claudeAiOauth.accessToken // empty' "$creds_file" 2>/dev/null)
    if [ -n "$token" ] && [ "$token" != "null" ]; then
      echo "$token"
      return 0
    fi
  fi

  if command -v secret-tool >/dev/null 2>&1; then
    local blob
    blob=$(timeout 2 secret-tool lookup service "Claude Code-credentials" 2>/dev/null)
    if [ -n "$blob" ]; then
      token=$(echo "$blob" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
      if [ -n "$token" ] && [ "$token" != "null" ]; then
        echo "$token"
        return 0
      fi
    fi
  fi

  echo ""
}

# ── Read effort level ────────────────────────────────
effort="default"
settings_path="$HOME/.claude/settings.json"
if [ -f "$settings_path" ]; then
  effort=$(jq -r '.effortLevel // "default"' "$settings_path" 2>/dev/null)
fi

# ── Build main output line ───────────────────────────
output=""
output+="${C}${model}${R}"

# Workspace
dir_display=$(shorten_path "$cwd" "$project_dir")
if [ -n "$dir_display" ]; then
  output+=" ${Y}${dir_display}${R}"
fi

# Exceeds 200K warning
if [ "$exceeds_200k" = "true" ]; then
  output+=" ${RED}[>200K]${R}"
fi

# Context gauge
if [ -n "$remaining" ]; then
  gauge=$(build_gauge "$remaining")
  ctx_color="$G"
  if [ "$remaining" -le 20 ]; then
    ctx_color="$RED"
  elif [ "$remaining" -le 50 ]; then
    ctx_color="$Y"
  fi
  output+=" ${gauge} ${ctx_color}${remaining}%${R}"
else
  output+=" ${DG}░░░░░░░░░░${R} ${Y}--%${R}"
fi

# Cost
output+=" | ${M}\$$(printf '%.2f' "$cost")${R}"

# Duration
duration=$(format_duration "$duration_ms")
output+=" | ${W}${duration}${R}"

# Lines changed
if [ "$lines_added" -gt 0 ] || [ "$lines_removed" -gt 0 ]; then
  output+=" | ${G}+${lines_added}${R} ${RED}-${lines_removed}${R}"
fi

# Output style (only non-default)
[ "$style" != "default" ] && output+=" | ${DG}${style}${R}"

# Effort level
case "$effort" in
  high)   output+=" | ${rgb_magenta}● ${effort}${R}" ;;
  medium) output+=" | ${DG}◑ ${effort}${R}" ;;
  low)    output+=" | ${DG}◔ ${effort}${R}" ;;
  *)      output+=" | ${DG}◔ ${effort}${R}" ;;
esac

echo -e "$output"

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
  five_hour_pct_color=$(color_for_pct "$five_hour_pct")
  five_hour_pct_fmt=$(printf "%3d" "$five_hour_pct")

  rate_lines="${rgb_white}current${R} ${five_hour_bar} ${five_hour_pct_color}${five_hour_pct_fmt}%${R} ${dim}⟳${R} ${rgb_white}${five_hour_reset}${R}"

  seven_day_pct=$(echo "$usage_data" | jq -r '.seven_day.utilization // 0' | awk '{printf "%.0f", $1}')
  seven_day_reset_iso=$(echo "$usage_data" | jq -r '.seven_day.resets_at // empty')
  seven_day_reset=$(format_reset_time "$seven_day_reset_iso" "datetime")
  seven_day_bar=$(build_bar "$seven_day_pct" "$bar_width")
  seven_day_pct_color=$(color_for_pct "$seven_day_pct")
  seven_day_pct_fmt=$(printf "%3d" "$seven_day_pct")

  rate_lines+="\n${rgb_white}weekly${R}  ${seven_day_bar} ${seven_day_pct_color}${seven_day_pct_fmt}%${R} ${dim}⟳${R} ${rgb_white}${seven_day_reset}${R}"

  extra_enabled=$(echo "$usage_data" | jq -r '.extra_usage.is_enabled // false')
  if [ "$extra_enabled" = "true" ]; then
    extra_pct=$(echo "$usage_data" | jq -r '.extra_usage.utilization // 0' | awk '{printf "%.0f", $1}')
    extra_used=$(echo "$usage_data" | jq -r '.extra_usage.used_credits // 0' | awk '{printf "%.2f", $1/100}')
    extra_limit=$(echo "$usage_data" | jq -r '.extra_usage.monthly_limit // 0' | awk '{printf "%.2f", $1/100}')
    extra_bar=$(build_bar "$extra_pct" "$bar_width")
    extra_pct_color=$(color_for_pct "$extra_pct")

    extra_reset=$(date -v+1m -v1d +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
    if [ -z "$extra_reset" ]; then
      extra_reset=$(date -d "$(date +%Y-%m-01) +1 month" +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
    fi

    rate_lines+="\n${rgb_white}extra${R}   ${extra_bar} ${extra_pct_color}\$${extra_used}${dim}/${R}${rgb_white}\$${extra_limit}${R}"
    rate_lines+="\n${dim}resets ${R}${rgb_white}${extra_reset}${R}"
  fi

  echo -e "$rate_lines"
fi

exit 0
