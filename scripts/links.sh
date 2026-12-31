#!/usr/bin/env bash
################################################################################
# The symlink map: single source of truth
#
# Description:
#   Sourced by scripts/install.sh, which creates these links, and by
#   scripts/doctor.sh, which verifies them. One map read by both, so what gets
#   created and what gets checked cannot disagree, since a copy in each would drift
#   and a doctor that checks a shorter list reports all-green over a gap.
#
#   Format: "<path relative to the repo>|<absolute destination>"
#
#   Not executable on its own, it only declares the array.
################################################################################

# shellcheck disable=SC2034  # read by install.sh, doctor.sh and the tests that source this
LINKS=(
  "ssh/config|$HOME/.ssh/config"
  "fish/conf.d|$HOME/.config/fish/conf.d"
  "fish/functions|$HOME/.config/fish/functions"
  "fish/config.fish|$HOME/.config/fish/config.fish"
  "starship/starship.toml|$HOME/.config/starship.toml"
  "git/config|$HOME/.config/git/config"
  "git/ignore|$HOME/.config/git/ignore"
  "git/allowed_signers|$HOME/.config/git/allowed_signers"
  "micro/settings.json|$HOME/.config/micro/settings.json"
  "micro/colorschemes/linked-data-dark-rainbow.micro|$HOME/.config/micro/colorschemes/linked-data-dark-rainbow.micro"
  "bat/themes|$HOME/.config/bat/themes"
  "claude/CLAUDE.md|$HOME/.claude/CLAUDE.md"
  "claude/settings.json|$HOME/.claude/settings.json"
  "claude/statusline.sh|$HOME/.claude/statusline.sh"
  "claude/hooks|$HOME/.claude/hooks"
  "claude/rules|$HOME/.claude/rules"
  "claude/skills/speak|$HOME/.claude/skills/speak"
  "claude/skills/shh|$HOME/.claude/skills/shh"
  "claude/keybindings.json|$HOME/.claude/keybindings.json"
  "scripts/bin/brew-maintenance|$HOME/.local/bin/brew-maintenance"
  "scripts/bin/slack-clip|$HOME/.local/bin/slack-clip"
  "scripts/bin/speak|$HOME/.local/bin/speak"
  "scripts/bin/strait-update|$HOME/.local/bin/strait-update"
  "scripts/bin/transcribe|$HOME/.local/bin/transcribe"
  "scripts/bin/voice-setup|$HOME/.local/bin/voice-setup"
  "gh/config.yml|$HOME/.config/gh/config.yml"
)
