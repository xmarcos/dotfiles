#!/bin/sh
set -eu
label=local.dotfiles.window-cycle
gui="gui/$(id -u)"
plist="$HOME/Library/LaunchAgents/$label.plist"
bin="$HOME/.local/bin/$label"
case "${1:-check}" in
  check) exec /usr/bin/swift "$(dirname "$0")/window-cycle.swift" --check ;;
  install)
    mkdir -p "$HOME/.local/bin" "$HOME/Library/LaunchAgents"
    /usr/bin/swiftc "$(dirname "$0")/window-cycle.swift" -o "$bin.new"
    ;;
  remove) ;;
  *) echo "Usage: $0 check|install|remove" >&2; exit 2 ;;
esac
if launchctl print "$gui/$label" >/dev/null 2>&1; then
  launchctl bootout "$gui/$label"
fi
if [ -x "$bin" ]; then "$bin" --restore; fi
if [ "$1" = remove ]; then
  if [ -f "$plist" ]; then rm "$plist"; fi
  if [ -f "$bin" ]; then rm "$bin"; fi
  exit 0
fi
mv "$bin.new" "$bin"
plutil -create xml1 "$plist"
plutil -insert Label -string "$label" "$plist"
plutil -insert ProgramArguments -json '[]' "$plist"
plutil -insert ProgramArguments.0 -string "$bin" "$plist"
plutil -insert RunAtLoad -bool YES "$plist"
launchctl bootstrap "$gui" "$plist"
