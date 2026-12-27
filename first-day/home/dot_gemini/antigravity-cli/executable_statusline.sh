#!/usr/bin/env bash
# Antigravity CLI custom status line
# Usage: /statusline ~/.gemini/antigravity-cli/statusline.sh
# Requires: jq (preinstalled on macOS)

set -u

input=$(cat)
[ -z "$input" ] && exit 0

# Parse all fields in a single jq call (fast, ~5ms)
parsed=$(
  printf '%s' "$input" | jq -r '
    def s(v): (v // "") | tostring | @sh;
    def n(v): (v // 0) | tostring | @sh;

    # Pick 5h and weekly quota buckets from .quota (or .rate_limits fallback)
    def pick_bucket($obj; $pat):
      if ($obj | type) == "object" then
        ($obj | to_entries | map(select(.key | test($pat; "i"))) | .[0].value) // null
      else null end;

    def rem_pct($b):
      if ($b | type) != "object" then ""
      elif $b.remaining_fraction != null then (($b.remaining_fraction * 100) | round | tostring)
      elif $b.remaining_percentage != null then ($b.remaining_percentage | round | tostring)
      elif $b.used_percentage != null then ((100 - $b.used_percentage) | round | tostring)
      else "" end;

    def reset_secs($b):
      if ($b | type) != "object" then ""
      elif $b.reset_in_seconds != null then ($b.reset_in_seconds | floor | tostring)
      elif ($b.resets_at | type) == "number" then (($b.resets_at - now) | floor | tostring)
      else "" end;

    (.model.id // .model.display_name // "") as $mname |
    (if ($mname | test("claude|opus|sonnet|gpt|o[134]"; "i")) then "3p" else "gemini" end) as $fam |

    (
      .quota[$fam + "-5h"]
      // pick_bucket(.quota; "5h")
      // .rate_limits.five_hour
      // null
    ) as $q5h |
    (
      .quota[$fam + "-weekly"]
      // pick_bucket(.quota; "week|7d")
      // .rate_limits.seven_day
      // null
    ) as $qwk |

    "MODEL=" + s(.model.display_name // .model.id // "agy"),
    "EFFORT=" + s(.model.effort // ""),
    "DIR=" + s(.workspace.current_dir // .cwd // ""),
    "STATE=" + s(.agent_state // ""),
    "CTX_PCT=" + s(.context_window.used_percentage // ""),
    "IN_TOK=" + n(.context_window.total_input_tokens // 0),
    "OUT_TOK=" + n(.context_window.total_output_tokens // 0),
    "EXCEEDS_200K=" + s(.exceeds_200k_tokens // false),
    "Q5H_PCT=" + s(rem_pct($q5h)),
    "Q5H_RST=" + s(reset_secs($q5h)),
    "QWK_PCT=" + s(rem_pct($qwk)),
    "QWK_RST=" + s(reset_secs($qwk)),
    "VCS_BRANCH=" + s(.vcs.branch // ""),
    "VCS_DIRTY=" + s(.vcs.dirty // ""),
    "SANDBOX=" + s(if .sandbox.enabled == false then "off" else "" end),
    "TASKS=" + n(.task_count // 0),
    "SUBAGENTS=" + n(
      if (.subagents | type) == "array" then (.subagents | length)
      elif (.subagents | type) == "number" then .subagents
      else 0 end
    ),
    "WIDTH=" + n(.terminal_width // 120)
  ' 2>/dev/null
) || exit 0
[ -z "$parsed" ] && exit 0
eval "$parsed"

# ANSI colors (Dracula-friendly 256-color palette)
RST=$'\033[0m'
BOLD=$'\033[1m'
DIM=$'\033[38;5;242m'
PURPLE=$'\033[38;5;141m'
CYAN=$'\033[38;5;117m'
GREEN=$'\033[38;5;84m'
YELLOW=$'\033[38;5;228m'
ORANGE=$'\033[38;5;215m'
PINK=$'\033[38;5;212m'
RED=$'\033[38;5;203m'

SEP="${DIM} │ ${RST}"

# Helper: format token counts compactly (e.g. 12400 -> 12.4k, 1000000 -> 1.0M)
fmt_tok() {
  local n=${1:-0}
  if [ "$n" -ge 1000000 ] 2>/dev/null; then
    awk -v n="$n" 'BEGIN { printf "%.1fM", n / 1000000 }'
  elif [ "$n" -ge 1000 ] 2>/dev/null; then
    awk -v n="$n" 'BEGIN { printf "%.1fk", n / 1000 }'
  else
    printf '%s' "$n"
  fi
}

# Helper: format reset duration compactly (e.g. 8100 -> 2h15m, 560580 -> 6d11h)
fmt_dur() {
  local s=${1:-0}
  [ -z "$s" ] && return
  [ "$s" -le 0 ] 2>/dev/null && return
  local d=$(( s / 86400 ))
  local h=$(( (s % 86400) / 3600 ))
  local m=$(( (s % 3600) / 60 ))
  if [ "$d" -gt 0 ]; then
    printf '%dd%dh' "$d" "$h"
  elif [ "$h" -gt 0 ]; then
    [ "$m" -gt 0 ] && printf '%dh%dm' "$h" "$m" || printf '%dh' "$h"
  else
    [ "$m" -lt 1 ] && m=1
    printf '%dm' "$m"
  fi
}

# Helper: color for remaining quota percentage (higher is better)
quota_col() {
  local p=${1:-100}
  if [ "$p" -le 15 ] 2>/dev/null; then
    printf '%s' "$RED"
  elif [ "$p" -le 35 ] 2>/dev/null; then
    printf '%s' "$YELLOW"
  else
    printf '%s' "$GREEN"
  fi
}

# 1. State dot + Model
case "$STATE" in
  thinking|working|tool_use|running) DOT="${YELLOW}●${RST}" ;;
  error|failed)                      DOT="${RED}●${RST}" ;;
  *)                                 DOT="${GREEN}●${RST}" ;;
esac

MODEL_STR="${BOLD}${PURPLE}${MODEL}${RST}"
if [ -n "$EFFORT" ] && [[ "$MODEL" != *"$EFFORT"* ]]; then
  MODEL_STR="${MODEL_STR} ${DIM}(${EFFORT})${RST}"
fi

# 2. Folder (compact basename, ~ for home)
FOLDER=""
if [ -n "$DIR" ]; then
  if [ "$DIR" = "$HOME" ]; then
    FOLDER="~"
  else
    FOLDER="${DIR##*/}"
    [ -z "$FOLDER" ] && FOLDER="/"
  fi
fi

# 3. Git branch & dirty flag (prefer payload vcs, fallback to fast git)
BRANCH="$VCS_BRANCH"
DIRTY=""
if [ "$VCS_DIRTY" = "true" ]; then
  DIRTY="*"
elif [ -z "$BRANCH" ] && [ -n "$DIR" ] && [ -d "$DIR" ]; then
  if BRANCH=$(git --no-optional-locks -C "$DIR" symbolic-ref --short HEAD 2>/dev/null || git --no-optional-locks -C "$DIR" rev-parse --short HEAD 2>/dev/null); then
    if [ -n "$(git --no-optional-locks -C "$DIR" status --porcelain --untracked-files=no 2>/dev/null | head -n 1)" ]; then
      DIRTY="*"
    fi
  else
    BRANCH=""
  fi
fi

LOC_STR=""
if [ -n "$FOLDER" ]; then
  LOC_STR="${CYAN}${FOLDER}${RST}"
  if [ -n "$BRANCH" ]; then
    if [ -n "$DIRTY" ]; then
      LOC_STR="${LOC_STR} ${GREEN}${BRANCH}${PINK}*${RST}"
    else
      LOC_STR="${LOC_STR} ${GREEN}${BRANCH}${RST}"
    fi
  fi
fi

# 4. Context window bar + percentage + token stats
PCT_INT=0
if [ -n "$CTX_PCT" ]; then
  PCT_INT=$(awk -v p="$CTX_PCT" 'BEGIN { v = int(p + 0.5); if (v < 0) v = 0; if (v > 100) v = 100; print v }')
fi

if [ "$EXCEEDS_200K" = "true" ] || [ "$PCT_INT" -ge 80 ]; then
  CTX_COL="$RED"
elif [ "$PCT_INT" -ge 60 ]; then
  CTX_COL="$YELLOW"
else
  CTX_COL="$GREEN"
fi

CTX_STR=""
if [ "$WIDTH" -ge 90 ]; then
  FILLED=$(( (PCT_INT * 8 + 50) / 100 ))
  [ "$FILLED" -gt 8 ] && FILLED=8
  [ "$FILLED" -lt 0 ] && FILLED=0
  EMPTY=$(( 8 - FILLED ))
  BAR=""
  for ((i = 0; i < FILLED; i++)); do BAR="${BAR}█"; done
  EMPTY_BAR=""
  for ((i = 0; i < EMPTY; i++)); do EMPTY_BAR="${EMPTY_BAR}░"; done
  CTX_STR="${CTX_COL}${BAR}${DIM}${EMPTY_BAR}${RST} ${CTX_COL}${PCT_INT}%${RST}"
else
  CTX_STR="${CTX_COL}${PCT_INT}%${RST}"
fi

TOK_STR=""
if [ "$WIDTH" -ge 115 ] && [ $((IN_TOK + OUT_TOK)) -gt 0 ]; then
  TOK_STR="${DIM}↑$(fmt_tok "$IN_TOK") ↓$(fmt_tok "$OUT_TOK")${RST}"
fi

# 5. Usage / quota left (5h + weekly, with reset timer when available)
QUOTA_STR=""
if [ -n "$Q5H_PCT" ]; then
  Q5_COL=$(quota_col "$Q5H_PCT")
  Q5_DUR=$(fmt_dur "$Q5H_RST")
  QUOTA_STR="${DIM}5h${RST} ${Q5_COL}${Q5H_PCT}%${RST}"
  [ -n "$Q5_DUR" ] && [ "$WIDTH" -ge 100 ] && QUOTA_STR="${QUOTA_STR}${DIM}(${Q5_DUR})${RST}"
fi
if [ -n "$QWK_PCT" ]; then
  QW_COL=$(quota_col "$QWK_PCT")
  QW_PART="${DIM}wk${RST} ${QW_COL}${QWK_PCT}%${RST}"
  if [ -n "$QUOTA_STR" ]; then
    [ "$WIDTH" -ge 105 ] && QUOTA_STR="${QUOTA_STR} ${QW_PART}"
  else
    QW_DUR=$(fmt_dur "$QWK_RST")
    QUOTA_STR="$QW_PART"
    [ -n "$QW_DUR" ] && [ "$WIDTH" -ge 100 ] && QUOTA_STR="${QUOTA_STR}${DIM}(${QW_DUR})${RST}"
  fi
fi

# 6. Live activity pills (only shown when active — zero clutter when idle)
EXTRAS=""
if [ "$SUBAGENTS" -gt 0 ] 2>/dev/null; then
  LABEL="agent"
  [ "$SUBAGENTS" -gt 1 ] && LABEL="agents"
  EXTRAS="${EXTRAS}${EXTRAS:+ }${ORANGE}${SUBAGENTS} ${LABEL}${RST}"
fi
if [ "$TASKS" -gt 0 ] 2>/dev/null; then
  LABEL="task"
  [ "$TASKS" -gt 1 ] && LABEL="tasks"
  EXTRAS="${EXTRAS}${EXTRAS:+ }${YELLOW}${TASKS} ${LABEL}${RST}"
fi
if [ "$SANDBOX" = "off" ]; then
  EXTRAS="${EXTRAS}${EXTRAS:+ }${RED}unsandboxed${RST}"
fi

# Assemble final line
OUT="${DOT} ${MODEL_STR}"
[ -n "$LOC_STR" ] && OUT="${OUT}${SEP}${LOC_STR}"
OUT="${OUT}${SEP}${CTX_STR}"
[ -n "$TOK_STR" ] && OUT="${OUT} ${TOK_STR}"
[ -n "$QUOTA_STR" ] && OUT="${OUT}${SEP}${QUOTA_STR}"
[ -n "$EXTRAS" ] && OUT="${OUT}${SEP}${EXTRAS}"

printf '%s\n' "$OUT"
