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

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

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

it "every setting is explained in docs/CLAUDE-CODE.md"
assert_eq "" "$(jq -r 'keys[] | select(. != "env" and . != "hooks" and . != "statusLine")' "$SETTINGS" |
  while IFS= read -r key; do grep -qF -- "$key" "$DOTFILES/docs/CLAUDE-CODE.md" || printf '%s ' "$key"; done)"

it "the Bash guard hook runs on Bash calls"
assert_eq "~/.claude/hooks/bash-guard.py" \
  "$(jq -r '.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[].command' "$SETTINGS")"

# ── This repo's own settings make the risky make targets ask ────────────────
# The global settings allow every `make`, which is right for other projects and
# wrong for the targets CLAUDE.md says never to run without asking. The repo's
# .claude/settings.json turns those into a prompt. Rules are `make X *`, with a
# space, so `make link` asks while the read-only `make link-dry` does not.
PROJECT="$DOTFILES/.claude/settings.json"

it "the repo's .claude/settings.json is tracked and valid JSON"
if git -C "$DOTFILES" ls-files --error-unmatch .claude/settings.json >/dev/null 2>&1 &&
  jq empty "$PROJECT" 2>/dev/null; then _ok; else _bad "missing, untracked or not JSON"; fi

ASKED="$(jq -r '.permissions.ask[]?' "$PROJECT" 2>/dev/null | sed -nE 's/^Bash\(make ([a-z-]+) \*\)$/\1/p' | sort)"
NOT_ASKED=""
for target in install brew link default-shell voice-setup brew-maintenance private-init private-push private-pull memory-snapshot; do
  grep -qx -- "$target" <<<"$ASKED" || NOT_ASKED+="$target "
done
it "every make target that installs, links or touches the private repo asks here"
assert_eq "" "${NOT_ASKED% }"

MAKE_TARGETS="$(sed -nE 's/^([a-zA-Z0-9_-]+):.*/\1/p' "$DOTFILES/Makefile" | sort -u)"
UNKNOWN="$(comm -23 <(printf '%s\n' "$ASKED") <(printf '%s\n' "$MAKE_TARGETS") | tr '\n' ' ')"
it "every make target the repo asks about exists, so a rename does not leave a dead rule"
assert_eq "" "${UNKNOWN% }"

it "the rules end in a spaced wildcard, so make link-dry stays free"
assert_eq "" "$(jq -r '.permissions.ask[]?' "$PROJECT" | grep -E '^Bash\(make ' | grep -vE ' \*\)$')"

# bash-guard.py asks for the git and gh actions that matter, with a card. A rule here
# would match the same command and show its own text in place of the reason, and
# `git -C <dir> push` would get past it.
it "the global settings leave the Bash questions to the hook"
assert_eq "" "$(jq -r '.permissions.ask[]?' "$SETTINGS" | grep '^Bash(' || true)"
