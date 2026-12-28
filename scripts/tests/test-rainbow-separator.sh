#!/usr/bin/env bash
################################################################################
# Tests for fish/conf.d/99-rainbow_separator.fish
#
# The separator prints after every command, so what matters is that it fills the
# terminal exactly (one column more wraps into a second row), that it follows a
# resize, and that it starts no program: PATH is empty while it draws.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

if ! command -v fish >/dev/null 2>&1; then
  it "fish is installed (skipping the separator tests without it)"
  _bad "fish not found"
  return 0
fi

SEPARATOR="$DOTFILES/fish/conf.d/99-rainbow_separator.fish"

# Runs fish statements with the separator loaded, in an interactive shell with no
# config.
sep_run() { # fish statements
  env XDG_DATA_HOME="$SCRATCH/sep-data" fish --no-config -i -c "
    source '$SEPARATOR'; $1" 2>&1
}

sep_plain() { sed $'s/\x1b\\[[0-9;]*m//g'; }

it "the line fills the terminal width exactly"
assert_eq 73 "$(sep_run 'set -g COLUMNS 73; rainbow_separator' | sep_plain | tr -d '\n' | python3 -c 'import sys; print(sys.stdin.buffer.read().decode().count("─"))')"

it "and it is a single row"
assert_eq 1 "$(sep_run 'set -g COLUMNS 73; rainbow_separator' | grep -c .)"

it "a resize redraws it at the new width"
assert_eq "40 60" "$(sep_run 'for w in 40 60; set -g COLUMNS $w; rainbow_separator; end' | sep_plain |
  python3 -c 'import sys; print(*[l.count("─") for l in sys.stdin.buffer.read().decode().splitlines()])')"

it "it starts no program"
assert_eq "$(printf '─%.0s' {1..20})" "$(sep_run 'set -g COLUMNS 20; set -g PATH /nonexistent; rainbow_separator' | sep_plain)"

it "it runs after each command, through fish_postexec"
assert_contains "$(sep_run 'set -g COLUMNS 20; emit fish_postexec')" "─"

it "the ends are the first and last palette colours at half intensity"
OUT="$(sep_run 'set -g COLUMNS 20; rainbow_separator' | cat -v)"
if [[ "$OUT" == *"38;2;52;107;128m"* && "$OUT" == *"38;2;102;83;128m"* ]]; then _ok; else _bad "got: ${OUT:0:60}"; fi
