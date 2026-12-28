#!/usr/bin/env bash
################################################################################
# Tests for the git identity map
#
# Which address a commit is authored with is decided by git/config and the
# git/config-* files it pulls in, and the README restates that map in a table.
# Two copies of the same fact, so this compares them.
#
# The work identities are not here at all: git/config pulls them from
# ~/.config/git/config.private, which the private repo backs up. This repo is
# public, so the test also checks that no other address has crept back in.
#
# It is worth pinning because getting it wrong is silent and permanent. GitHub
# links a commit to an account by matching the author address against the
# addresses on it, so a repository that quietly picks up the wrong identity ends
# up with commits that stop counting the day that address leaves the account.
# There is no error at commit time and nothing to notice afterwards.
#
# The README is allowed to mask the local part of the personal address, so the
# comparison is on the domain.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

GITCFG="$DOTFILES/git/config"
GITREADME="$DOTFILES/README.md"

# Every includeIf and the file it pulls in, as "gitdir|path" pairs. The paths are
# written with a leading ~ because git expands them itself, so they are mapped
# back onto this checkout rather than onto whatever $HOME happens to be.
include_pairs() {
  awk '
    /^\[includeIf "gitdir:/ {
      line = $0
      sub(/^\[includeIf "gitdir:/, "", line)
      sub(/"\]$/, "", line)
      dir = line
      next
    }
    dir != "" && /^[[:space:]]*path[[:space:]]*=/ {
      p = $0
      sub(/^[[:space:]]*path[[:space:]]*=[[:space:]]*/, "", p)
      print dir "|" p
      dir = ""
    }
  ' "$GITCFG"
}

resolve() { # ~/.dotfiles/git/config-x -> this checkout
  printf '%s' "${1/#\~\/.dotfiles/$DOTFILES}"
}

email_in() { # path to an identity file
  grep -oE '^[[:space:]]*email[[:space:]]*=[[:space:]]*\S+' "$1" | sed 's/.*=[[:space:]]*//'
}

domain_of() { printf '%s' "${1#*@}"; }

# ── Every includeIf points at a file that is actually there ─────────────────
# A typo here does not fail, it just silently applies nothing, which is the
# whole failure mode this test exists for.
MISSING=""
while IFS='|' read -r dir path; do
  [[ -n "$dir" ]] || continue
  [[ -f "$(resolve "$path")" ]] || MISSING+="$dir -> $path "
done < <(include_pairs)

it "every includeIf in git/config points at an identity file that exists"
assert_eq "" "$MISSING"

# ── No identity file is left orphaned ───────────────────────────────────────
ORPHANS=""
for f in "$DOTFILES"/git/config-*; do
  [[ -f "$f" ]] || continue
  include_pairs | grep -q "|.*$(basename "$f")\$" || ORPHANS+="$(basename "$f") "
done

it "every git/config-* file is pulled in by at least one includeIf"
assert_eq "" "$ORPHANS"

# ── The README names the same identity files the config does ────────────────
CONFIG_FILES="$(include_pairs | sed 's|.*/||' | sort -u)"
README_FILES="$(grep -E '^\| .*`git/config-[a-z]+`' "$GITREADME" | grep -oE 'git/config-[a-z]+' | sed 's|git/||' | sort -u)"

it "the README's identity table names exactly the identity files in use"
assert_eq "$CONFIG_FILES" "$README_FILES"

# ── Each address in the README matches the file it claims to describe ───────
# Row shape: | <locations> | `git/config-x` | `someone@domain` |
MISMATCHED=""
CHECKED=0
while IFS= read -r row; do
  file="$(printf '%s' "$row" | grep -oE 'git/config-[a-z]+' | head -1)"
  claimed="$(printf '%s' "$row" | grep -oE '`[^`]*@[^`]+`' | tail -1 | tr -d '`')"
  [[ -n "$file" && -n "$claimed" ]] || continue
  CHECKED=$((CHECKED + 1))
  actual="$(email_in "$DOTFILES/$file")"
  [[ "$(domain_of "$claimed")" == "$(domain_of "$actual")" ]] \
    || MISMATCHED+="$file: README says $claimed, file says $actual "
done < <(grep -E '^\| .*`git/config-[a-z]+`' "$GITREADME")

it "every address in the README matches the identity file it points at"
assert_eq "" "$MISMATCHED"

# Without this an empty or reworded table checks nothing and still passes.
it "the README's table has one row with an address per identity file"
assert_eq "$(grep -c . <<<"$CONFIG_FILES")" "$CHECKED"

# ── There is no default address, and git refuses rather than guessing ───────
# Either default has a wrong direction: a work one put the wrong author on
# hundreds of public personal commits, a personal one puts gmail on work repos
# cloned outside their directory. So there is none, and useConfigOnly stops git
# from inventing one out of the login and the hostname instead.
USER_SECTION="$(awk '/^\[user\]/{u=1;next} /^\[/{u=0} u' "$GITCFG")"
PERSONAL_EMAIL="$(email_in "$DOTFILES/git/config-personal")"

it "git/config sets no default address"
assert_eq "" "$(printf '%s\n' "$USER_SECTION" | grep -E '^[[:space:]]*email[[:space:]]*=')"

it "git/config sets useConfigOnly, so an uncovered repo refuses to commit"
assert_contains "$USER_SECTION" "useConfigOnly = true"

# ── The repositories that live outside ~/Projects are covered explicitly ────
# These two are personal (one public, one private) and not under ~/Projects, which is exactly the
# gap the old config had.
UNCOVERED=""
for repo in '~/.dotfiles/' '~/.dotfiles-private/'; do
  include_pairs | grep -q "^$repo|" || UNCOVERED+="$repo "
done

it "~/.dotfiles and ~/.dotfiles-private have an identity rule of their own"
assert_eq "" "$UNCOVERED"

# ── Work identities come from the private include, and only from there ──────
it "git/config pulls the work identities from ~/.config/git/config.private"
assert_contains "$(awk '/^\[include\]/{i=1;next} /^\[/{i=0} i' "$GITCFG")" "path = ~/.config/git/config.private"

# ── Local signature verification ────────────────────────────────────────────
SIGNERS="$DOTFILES/git/allowed_signers"
SIGNKEY="$(git config -f "$GITCFG" user.signingkey)"

it "git/config points gpg.ssh.allowedSignersFile at the symlinked git/allowed_signers"
assert_eq "~/.config/git/allowed_signers" "$(git config -f "$GITCFG" gpg.ssh.allowedSignersFile)"

it "git/allowed_signers trusts user.signingkey for the personal address, and nothing else"
assert_eq "$PERSONAL_EMAIL $SIGNKEY" "$(grep -v '^#' "$SIGNERS" | grep -v '^$')"

it "git/allowed_signers holds no private key material"
assert_eq "" "$(grep -c 'PRIVATE KEY' "$SIGNERS" | grep -vx 0)"

it "the work signers file is in the private file map"
assert_contains "$(cat "$DOTFILES/scripts/private-files.sh")" '"$HOME/.config/git/allowed_signers-work|git/allowed_signers-work"'

# Every address in a tracked file is the personal one, GitHub's ssh user, or a
# reserved example domain. A work address here would publish an employer.
LEAKED="$(git -C "$DOTFILES" ls-files -z \
  | (cd "$DOTFILES" && xargs -0 grep -ohIE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}') \
  | sort -u \
  | grep -vxF -e "$PERSONAL_EMAIL" -e 'git@github.com' \
  | grep -vE '@example\.(invalid|com|org)$')"

it "no tracked file carries an address other than the personal one"
assert_eq "" "$LEAKED"
