#!/bin/sh
set -eu

action=${1:-check}
case "$action" in
  check|apply) ;;
  *) printf 'Usage: sh first-day/macos.sh [check|apply]\n' >&2; exit 2 ;;
esac

if [ "$(uname -s)" != Darwin ]; then
  printf 'This preference profile requires macOS.\n' >&2
  exit 2
fi

changes=0
while read -r domain key kind expected; do
  if current=$(/usr/bin/defaults read "$domain" "$key" 2>/dev/null); then
    if [ "$current" = "$expected" ]; then
      continue
    fi
    printf '%s %s has %s, expected %s\n' "$domain" "$key" "$current" "$expected"
  else
    printf '%s %s needs %s\n' "$domain" "$key" "$expected"
  fi
  changes=$((changes + 1))
  if [ "$action" = apply ]; then
    value=$expected
    if [ "$kind" = bool ]; then
      if [ "$expected" = 1 ]; then value=true; else value=false; fi
    fi
    /usr/bin/defaults write "$domain" "$key" "-$kind" "$value"
  fi
done <<'PREFERENCES'
NSGlobalDomain AppleKeyboardUIMode int 3
NSGlobalDomain AppleShowAllExtensions bool 1
com.apple.dock orientation string left
com.apple.dock tilesize int 36
com.apple.dock autohide bool 1
com.apple.dock show-recents bool 0
com.apple.finder ShowStatusBar bool 1
com.apple.finder ShowPathbar bool 1
com.apple.finder _FXSortFoldersFirst bool 1
com.apple.finder FXDefaultSearchScope string SCcf
PREFERENCES

dock_result=0
/usr/bin/swift "$(dirname "$0")/dock.swift" "$action" || dock_result=$?
if [ "$dock_result" -ne 0 ]; then
  exit "$dock_result"
fi

if [ "$changes" -eq 0 ]; then
  printf 'macOS preferences match the first-day profile.\n'
elif [ "$action" = apply ]; then
  printf 'Updated %s preferences. Relaunch Finder and Dock or sign out to reload them.\n' "$changes"
else
  exit 1
fi
