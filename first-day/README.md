# First day on an Apple Silicon Mac

## Install the host tools

Install the Apple Command Line Tools and [Homebrew](https://brew.sh/) using their
normal installers. Open a new shell, activate Homebrew if needed, then run the
commands below from this repo's root. Review any unmet dependencies from the
first command before installing.

```sh
eval "$(/opt/homebrew/bin/brew shellenv)"
brew bundle check --no-upgrade --verbose --file=first-day/Brewfile
brew bundle install --no-upgrade --file=first-day/Brewfile
```

The profile includes ChatGPT, Chrome, Ghostty, Codex CLI, Antigravity CLI, GitHub CLI (`gh`),
Cloudflare Wrangler, Tailscale, VS Code, Telegram and Caffeine. It also includes the shell and
configuration tools they use. Use the Git bundled with the Apple Command Line Tools.

## Review and apply settings

The files use the default macOS home layout and `~/.config` for XDG configuration.
For a Mac already using custom `ZDOTDIR` or `XDG_CONFIG_HOME`, review those paths
before applying. On an existing Mac, keep a backup of any files you plan to
replace, especially shell startup files and VS Code settings. The first-day
source has its own config and local state file.

```sh
repo="$PWD"
profile_state="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
mkdir -p "$profile_state"
first_day() {
  chezmoi --config "$repo/first-day/chezmoi.toml" \
    --source "$repo/first-day/home" \
    --persistent-state "$profile_state/first-day.boltdb" "$@"
}

first_day managed --include=files
first_day diff --exclude=dirs
mkdir -p "$HOME/.codex" "$HOME/.config/ghostty" "$HOME/.config/zsh" \
  "$HOME/.gemini/antigravity-cli" \
  "$HOME/Library/Application Support/Code/User"
first_day apply --exclude=dirs
first_day diff --exclude=dirs
sh first-day/macos.sh check
sh first-day/macos.sh apply
killall Dock
sh first-day/macos.sh check
```

An empty second diff means the managed files match. The preference check exits 1
when it sees differences. After applying macOS settings, relaunch Finder or
sign out and back in. The preference list covers keyboard navigation,
filename extensions, Dock layout and Finder behavior.

Edit `first-day/dock-unpin.txt` to choose which app icons to unpin. Each
line lists a bundle identifier followed by an optional comment. Remove or
comment out a line to keep that app pinned. Preview with
`swift first-day/dock.swift check`. The macOS apply step saves the previous
pins under `~/.local/state/dotfiles` (or `$XDG_STATE_HOME/dotfiles`) before
changing them. It preserves other pins and folders. Running apps remain
visible until you quit them. No apps are uninstalled.

The VS Code settings adapt the work profile for fonts, theme, formatting and
editor behavior. Install the extension selection once before launching VS Code.
Keep project-specific extensions in the project's Dev Container config.

```sh
xargs -n 1 code --install-extension < first-day/vscode-extensions.txt
```

## Optional window cycling on the Latin American MacBook keyboard

Run `sh first-day/window-cycle.sh check` to see whether the current keyboard
and input source qualify. Run `sh first-day/window-cycle.sh install` to enable
a per-user login agent. It assigns Command + | (key code 10 on this MacBook)
to Move focus to next window only while the Latin American layout is active
and macOS sees only built-in keyboards. An external keyboard suspends the
override even if you keep typing on the laptop. Existing custom bindings
take precedence.

Run `sh first-day/window-cycle.sh remove` before enabling Cuco. This removes
the agent and restores the default shortcut if the agent set it.

## Enroll accounts and SSH

- Sign into ChatGPT, Chrome, Telegram, Codex and Antigravity. Restart the two CLIs after
  applying the profile. Chezmoi merges the status line settings into each
  local config, preserving unrelated settings. Keep the live config files
  out of Git and edit the corresponding `modify_private_*` scripts instead.
  Codex shows the model and reasoning level, remaining context, directory,
  five-hour and weekly limits, and used tokens. Antigravity shows the model,
  context bar, input/output tokens, Gemini quotas, Git branch and directory.
  It caches `agy usage --json` under `~/Library/Caches/antigravity-cli` for
  90 seconds. The first refresh may take a few seconds.
- Launch Caffeine and test its menu action. Open a fresh Ghostty window and verify
  Starship, Git aliases, completion and the theme.
- Sign in to Tailscale, approve the macOS extension if prompted, and verify a
  known tailnet device is reachable. Use the standalone app from the Brewfile.
  See [Tailscale's macOS variants](https://tailscale.com/docs/concepts/macos-variants).
- For GitHub, create a new passphrase-protected Ed25519 key for this laptop using
  a filename of the form `~/.ssh/<hostname>_<username>_<purpose>_ed25519`,
  such as `~/.ssh/M1_xmarcos_github-personal_ed25519`. Follow
  [GitHub's macOS SSH guide](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/generating-a-new-ssh-key-and-adding-it-to-the-ssh-agent)
  to add it to the agent and Apple Keychain. Register the public key, then verify
  with `ssh -T git@github.com` and an actual SSH clone. Enroll any other SSH
  destinations individually. Restore an existing key from its approved recovery
  source if a destination requires that identity. Keep the old laptop available
  until each required destination works.

- After registering the SSH key, run `gh auth status`. If you need to sign in,
  run `gh auth login --hostname github.com --git-protocol ssh --web --skip-ssh-key`.
  Verify the active account with `gh api user --jq .login`. Keep credentials
  in the macOS Keychain and out of Git.

## Prove the container workflow

Install Colima and its Docker CLI as a separate profile. Start Colima on demand
with the Docker runtime. If another Docker engine was already configured, note
the active Docker context before starting Colima so you can return to it later.
See [VS Code's Colima guidance](https://code.visualstudio.com/remote/advancedcontainers/docker-options#_macos-colima).

```sh
brew bundle install --no-upgrade --file=first-day/Brewfile.containers
colima start --runtime docker --vm-type vz
docker context show
docker --context colima info --format '{{.OSType}}/{{.Architecture}}'
code first-day/smoke
```

The active Docker context should be `colima`. In VS Code, select **Dev Containers:
Reopen in Container**. In the integrated terminal, run `python smoke.py`.
Expect `OK: Python 3.13.x on Linux`. Edit the file in VS Code and confirm the
change is visible in the host checkout. This exercises the engine, image,
editor connection, workspace mount and container runtime.

If the first VM image download times out, retry with
`COLIMA_DOWNLOADER=curl colima start --runtime docker --vm-type vz`.

For a future project, put runtimes and system dependencies in its image or
Dev Container definition. Add Compose when a project needs multiple services.

## Bring two Macs to the same baseline

Run the same reviewed revision on both Macs.

```sh
sh first-day/check.sh
```

The check reports missing packages and extensions, managed paths that would
change, and differences in the selected macOS preferences.

1. Check the new Mac first. Treat differences you deliberately kept during setup
   as candidates for the shared profile. Review specific settings before copying
   anything into Git. Keep account enrollment, private keys, credentials and
   local machine details on their respective Macs.
2. Run the check on the older Mac. Save existing shell and editor files before
   applying changes. The legacy config may have an XDG `ZDOTDIR` startup chain
   and separate app settings. Review the file diff and open a fresh terminal to
   confirm that the first-day files are the ones being loaded.
3. Test the Colima smoke workspace and required SSH destinations before retiring
   an older tool or credential. Once the baseline works on both Macs, decide
   which older workflows need their own profile.

## Maintain the setup

For package and configuration changes, edit the relevant profile and review
`sh first-day/check.sh` and `first_day diff --exclude=dirs` before applying.
Run package upgrades in their own session and repeat the smoke test after
upgrading Colima, Docker or Dev Containers.
