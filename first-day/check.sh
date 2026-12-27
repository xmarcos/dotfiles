#!/bin/sh
set -eu

profile=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
result=0

if [ "$(uname -s)" != Darwin ]; then
  printf 'This profile requires macOS.\n' >&2
  exit 2
fi

if [ -d /opt/homebrew/bin ]; then
  PATH="/opt/homebrew/bin:$PATH"
  export PATH
fi

printf '\nHomebrew packages\n'
if command -v brew >/dev/null 2>&1; then
  for manifest in Brewfile Brewfile.containers; do
    printf '%s\n' "$manifest"
    HOMEBREW_NO_AUTO_UPDATE=1 brew bundle check --no-upgrade --verbose \
      --file="$profile/$manifest" || result=1
  done
else
  printf 'Homebrew is missing.\n'
  result=1
fi

printf '\nManaged settings\n'
if command -v chezmoi >/dev/null 2>&1; then
  check_state=$(mktemp -d)
  trap 'rm -f "$check_state/state.boltdb"; rmdir "$check_state"' EXIT
  # Keep the live state database separate and report only the desired-state column.
  if status=$(chezmoi --config "$profile/chezmoi.toml" --source "$profile/home" \
      --persistent-state "$check_state/state.boltdb" --color=false status --exclude=dirs); then
    changes=$(printf '%s\n' "$status" | awk 'length($0) >= 2 && substr($0, 2, 1) != " "')
    if [ -n "$changes" ]; then
      printf '%s\n' "$changes"
      result=1
    else
      printf 'Managed settings match.\n'
    fi
  else
    result=1
  fi
else
  printf 'chezmoi is missing.\n'
  result=1
fi

printf '\nVS Code extensions\n'
if command -v code >/dev/null 2>&1 && extensions=$(code --list-extensions); then
  missing=0
  while IFS= read -r extension; do
    case "$extension" in
      ''|'#'*) continue ;;
    esac
    if ! printf '%s\n' "$extensions" | /usr/bin/grep -Fxiq -- "$extension"; then
      printf 'Missing %s\n' "$extension"
      missing=1
    fi
  done < "$profile/vscode-extensions.txt"
  if [ "$missing" -eq 0 ]; then
    printf 'Required extensions are present.\n'
  else
    result=1
  fi
else
  printf 'Could not list VS Code extensions.\n'
  result=1
fi

printf '\nmacOS preferences\n'
sh "$profile/macos.sh" check || result=1

exit "$result"
