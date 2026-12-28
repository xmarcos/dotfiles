#!/usr/bin/env bash
set -u

INPUT=$(cat)

# Parse stdin JSON safely via jq (fallback cleanly if fields missing)
MODEL=$(printf '%s' "$INPUT" | jq -r '.model.display_name // "agy"' 2>/dev/null || echo "agy")
USED_PCT=$(printf '%s' "$INPUT" | jq -r '(.context_window.used_percentage // 0) | floor' 2>/dev/null || echo 0)
IN_TOK=$(printf '%s' "$INPUT" | jq -r '.context_window.total_input_tokens // 0' 2>/dev/null || echo 0)
OUT_TOK=$(printf '%s' "$INPUT" | jq -r '.context_window.total_output_tokens // 0' 2>/dev/null || echo 0)
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // ""' 2>/dev/null || echo "")

# Format token count (e.g. 142300 -> 142k)
fmt_tok() {
  local n=${1:-0}
  if [ "$n" -ge 1000000 ]; then
    awk -v x="$n" 'BEGIN { printf "%.1fM", x/1000000 }'
  elif [ "$n" -ge 1000 ]; then
    awk -v x="$n" 'BEGIN { printf "%dk", int(x/1000) }'
  else
    printf '%d' "$n"
  fi
}

# Build 10-cell progress bar
build_bar() {
  local pct=$1
  local filled=$(( pct / 10 ))
  [ "$filled" -gt 10 ] && filled=10
  [ "$filled" -lt 0 ] && filled=0
  local empty=$(( 10 - filled ))
  local bar="" i
  for ((i = 0; i < filled; i++)); do bar+="█"; done
  for ((i = 0; i < empty; i++)); do bar+="░"; done
  printf '%s' "$bar"
}

# ANSI colors
RST='\033[0m'
DIM='\033[2m'
CYN='\033[36m'
GRN='\033[32m'
YLW='\033[33m'
RED='\033[31m'
MAG='\033[35m'
BLU='\033[34m'

# Color context %
CTX_CLR="$GRN"
[ "$USED_PCT" -ge 60 ] && CTX_CLR="$YLW"
[ "$USED_PCT" -ge 85 ] && CTX_CLR="$RED"
CTX_BAR=$(build_bar "$USED_PCT")
IN_FMT=$(fmt_tok "$IN_TOK")
OUT_FMT=$(fmt_tok "$OUT_TOK")

# Cached quota from `agy usage --json` (refresh in background every 90s)
umask 077
CACHE_DIR="$HOME/Library/Caches/antigravity-cli"
CACHE="$CACHE_DIR/usage.json"
NOW=$(date +%s)
refresh_usage() {
  local tmp
  mkdir -p "$CACHE_DIR" || return
  tmp=$(mktemp "$CACHE.XXXXXX") || return
  if agy usage --json >"$tmp" && jq -e '.command.data.groups' "$tmp" >/dev/null; then
    mv "$tmp" "$CACHE"
  else
    rm "$tmp"
  fi
}
if [ ! -s "$CACHE" ]; then
  refresh_usage 2>/dev/null
elif (( NOW - $(/usr/bin/stat -f %m "$CACHE") >= 90 )); then
  refresh_usage >/dev/null 2>&1 &
fi

QUOTA_STR=""
if [ -s "$CACHE" ]; then
  # Extract Gemini 5h & weekly remaining % and 5h reset timestamp
  Q5=$(jq -r '[.command.data.groups[] | select(.name=="Gemini Models") | .buckets[] | select(.id=="gemini-5h") | .remaining_fraction][0] // empty' "$CACHE" 2>/dev/null || true)
  QWK=$(jq -r '[.command.data.groups[] | select(.name=="Gemini Models") | .buckets[] | select(.id=="gemini-weekly") | .remaining_fraction][0] // empty' "$CACHE" 2>/dev/null || true)
  R5=$(jq -r '[.command.data.groups[] | select(.name=="Gemini Models") | .buckets[] | select(.id=="gemini-5h") | .reset_time][0] // empty' "$CACHE" 2>/dev/null || true)

  if [ -n "$Q5" ]; then
    P5=$(awk -v f="$Q5" 'BEGIN { printf "%d", f*100 + 0.5 }')
    Q5_CLR="$GRN"; [ "$P5" -lt 50 ] && Q5_CLR="$YLW"; [ "$P5" -lt 20 ] && Q5_CLR="$RED"
    RESET_STR=""
    if [ -n "$R5" ]; then
      RESET_EPOCH=$(date -u -d "$R5" +%s 2>/dev/null || /bin/date -u -j -f "%Y-%m-%dT%H:%M:%SZ" "$R5" +%s 2>/dev/null || echo 0)
      if [ "$RESET_EPOCH" -gt "$NOW" ]; then
        DIFF=$(( RESET_EPOCH - NOW ))
        H=$(( DIFF / 3600 ))
        M=$(( (DIFF % 3600) / 60 ))
        RESET_STR=" ${DIM}${H}h${M}m${RST}"
      fi
    fi
    QUOTA_STR+=" ${DIM}│${RST} 5h ${Q5_CLR}${P5}%${RST}${RESET_STR}"
  fi
  if [ -n "$QWK" ]; then
    PWK=$(awk -v f="$QWK" 'BEGIN { printf "%d", f*100 + 0.5 }')
    QWK_CLR="$GRN"; [ "$PWK" -lt 50 ] && QWK_CLR="$YLW"; [ "$PWK" -lt 20 ] && QWK_CLR="$RED"
    QUOTA_STR+=" ${DIM}│${RST} wk ${QWK_CLR}${PWK}%${RST}"
  fi
fi

# Git branch + dirty flag + short folder name
GIT_STR=""
DIR_STR=""
if [ -n "$CWD" ] && [ -d "$CWD" ]; then
  DIR_STR=" ${DIM}│${RST} ${BLU}$(basename "$CWD")${RST}"
  BRANCH=$(git -C "$CWD" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
  if [ -n "$BRANCH" ]; then
    DIRTY=""
    git -C "$CWD" diff --quiet --ignore-submodules HEAD 2>/dev/null || DIRTY="*"
    GIT_STR=" ${DIM}│${RST} ${MAG}${BRANCH}${DIRTY}${RST}"
  fi
fi

printf "%b%s%b %b│%b ctx %b%s %d%%%b %b(%s/%s)%b%b%b%b\n" \
  "$CYN" "$MODEL" "$RST" \
  "$DIM" "$RST" \
  "$CTX_CLR" "$CTX_BAR" "$USED_PCT" "$RST" \
  "$DIM" "$IN_FMT" "$OUT_FMT" "$RST" \
  "$QUOTA_STR" \
  "$GIT_STR" \
  "$DIR_STR"
