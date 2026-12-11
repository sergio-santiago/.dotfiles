#!/usr/bin/env bash
################################################################################
# Tests for claude/settings.json
#
# ~/.claude/settings.json is a symlink into this public repo, so anything Claude
# Code writes there lands in a tracked file. /auto-mode-setup is the dangerous
# writer: it fills autoMode.environment with a description of the repo it ran
# in, which for a private project means private data. Claude Code only reads
# autoMode from user scope, managed settings or --settings, never from a
# project's own settings, so there is no safe place for it inside this repo.
#
# The check runs against two fixtures first, so a jq path that silently stopped
# matching would fail here rather than pass the real file by accident.
################################################################################

SETTINGS="$DOTFILES/claude/settings.json"

# Prints the number of autoMode.environment entries, 0 when the key is absent.
env_entries() { # settings_file
  jq '.autoMode.environment // [] | length' "$1"
}

FIXTURES="$(mktemp -d "$SCRATCH/settings.XXXXXX")"
printf '%s\n' '{"autoMode":{"allow":["$defaults"],"environment":["**Trusted repo**: x"]}}' \
  >"$FIXTURES/leaked.json"
printf '%s\n' '{"autoMode":{"allow":["$defaults"]}}' >"$FIXTURES/clean.json"

it "the check counts a planted autoMode.environment entry"
assert_eq "1" "$(env_entries "$FIXTURES/leaked.json")"

it "the check counts nothing when only autoMode.allow is set"
assert_eq "0" "$(env_entries "$FIXTURES/clean.json")"

it "claude/settings.json is valid JSON"
if jq empty "$SETTINGS" 2>/dev/null; then _ok; else _bad "jq could not parse it"; fi

it "claude/settings.json has no autoMode.environment (it describes private repos)"
assert_eq "0" "$(env_entries "$SETTINGS")"

# ── Every command it runs is a file this repo links ─────────────────────────
# The hook and the status line are named by their linked path under ~/.claude.
# A rename in the repo, or a link dropped from links.sh, leaves settings.json
# pointing at nothing, and Claude Code says so only as a hook error or an empty
# status line. Each ~/ path is mapped back through links.sh to the repo file.
repo_path_for() { # ~/.claude/... → repo-relative path, empty if not linked
  local dest="$1" entry src link
  while IFS= read -r entry; do
    src="${entry%%|*}" link="${entry#*|}"
    link="${link/\$HOME/~}"
    if [[ "$dest" == "$link" ]]; then printf '%s\n' "$src"; return; fi
    if [[ "$dest" == "$link"/* ]]; then printf '%s\n' "$src${dest#"$link"}"; return; fi
  done < <(sed -nE 's%^[[:space:]]*"([^|]+[|][^"]+)".*%\1%p' "$DOTFILES/scripts/links.sh")
}

COMMANDS="$(jq -r '[.hooks[]?[]?.hooks[]?.command, .statusLine.command] | .[] | select(. != null)' "$SETTINGS")"

it "settings.json names commands the test can read"
assert_eq 0 "$([[ -n "$COMMANDS" ]] && echo 0 || echo 1)"

UNRESOLVED=""
while IFS= read -r cmd; do
  rel="$(repo_path_for "${cmd%% *}")"
  if [[ -z "$rel" || ! -x "$DOTFILES/$rel" ]] || ! git -C "$DOTFILES" ls-files --error-unmatch "$rel" >/dev/null 2>&1; then
    UNRESOLVED+="$cmd "
  fi
done <<<"$COMMANDS"

it "every hook and status line command is a tracked, executable file that links.sh links"
assert_eq "" "${UNRESOLVED% }"

it "the Bash guard hook runs on Bash calls"
assert_eq "~/.claude/hooks/bash-guard.py" \
  "$(jq -r '.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[].command' "$SETTINGS")"
