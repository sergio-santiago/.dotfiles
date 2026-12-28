#!/usr/bin/env bash
################################################################################
# Tests that no tracked file names what the public repo must not
#
# test-git-identity.sh stops a work email address. A company or client name in
# a comment, a path or a function description gets past it, and this repo is
# public. The names cannot be listed here, since listing them publishes them, so
# the list lives in the private repo as leak-denylist: one word or phrase per
# line, matched case-insensitively, `#` for comments.
#
# Without the private repo the check is skipped with a visible note rather than
# passed in silence. A failure names the file and the line of the denylist, never
# the word, so the output is safe to paste anywhere.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

DENYLIST="${DOTFILES_PRIVATE:-$HOME/.dotfiles-private}/leak-denylist"

# Prints "path (denylist line N)" for every tracked file of a repo that contains
# an entry of the list, nothing when it is clean.
leak_hits() { # repo denylist
  local repo="$1" list="$2" n=0 word
  while IFS= read -r word || [[ -n "$word" ]]; do
    n=$((n + 1))
    [[ -z "${word// }" || "$word" == \#* ]] && continue
    git -C "$repo" ls-files -z |
      (cd "$repo" && xargs -0 grep -liF -- "$word" 2>/dev/null) |
      sed "s/\$/ (denylist line $n)/"
  done <"$list"
}

# ── The check itself works ──────────────────────────────────────────────────
# A throwaway repo with one planted name, so a check that silently stopped
# matching fails here rather than passing the real repo by accident.
FIXTURE="$(mktemp -d "$SCRATCH/leak.XXXXXX")"
git init -q "$FIXTURE/repo"
printf 'path = ~/Projects/Example-Corp/app\n' >"$FIXTURE/repo/config"
printf 'nothing to see\n' >"$FIXTURE/repo/clean"
git -C "$FIXTURE/repo" add config clean
printf '# employers\n\nexample-corp\n' >"$FIXTURE/denylist"

it "a planted name is found, case-insensitively, with the denylist line it matched"
assert_eq "config (denylist line 3)" "$(leak_hits "$FIXTURE/repo" "$FIXTURE/denylist")"

printf '# only a comment\n\n' >"$FIXTURE/empty"
it "comments and blank lines in the denylist match nothing"
assert_eq "" "$(leak_hits "$FIXTURE/repo" "$FIXTURE/empty")"

# ── This repo ───────────────────────────────────────────────────────────────
if [[ -f "$DENYLIST" ]]; then
  it "no tracked file names anything in the private leak-denylist"
  assert_eq "" "$(leak_hits "$DOTFILES" "$DENYLIST" | tr '\n' ' ' | sed 's/ $//')"
else
  printf "  ! skipped: no %s, so tracked files were not checked for private names\n" \
    "${DENYLIST/#$HOME/~}"
fi
