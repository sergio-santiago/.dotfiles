#!/usr/bin/env bash
################################################################################
# Tests for scripts/colors-check.sh
#
# The checker compares two copies of the palette, so each case hands it a
# drifted copy of one side and expects exit 1. The real repo has to pass, or
# `make colors-check` would already be failing on main.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

COLORS_CHECK="$DOTFILES/scripts/colors-check.sh"

colors_run() { # starship doc
  OUT="$(env STARSHIP="$1" COLORS_DOC="$2" bash "$COLORS_CHECK" 2>&1)"
  RC=$?
}

colors_run "$DOTFILES/starship/starship.toml" "$DOTFILES/docs/COLORS.md"
it "the repo's own palette passes"
assert_eq 0 "$RC"

it "it compares every colour Starship declares, read from the doc's table"
assert_eq 9 "$(grep -c '✓ [a-z]* #' <<<"$OUT")"

CC_DIR="$(mktemp -d "$SCRATCH/colors.XXXXXX")"

sed 's/"#ff4d4d"/"#ff0000"/I' "$DOTFILES/starship/starship.toml" >"$CC_DIR/starship.toml"
colors_run "$CC_DIR/starship.toml" "$DOTFILES/docs/COLORS.md"
it "a Starship colour that drifted from the doc exits 1"
assert_eq 1 "$RC"

it "and names the colour"
assert_contains "$OUT" "red = #ff0000"

sed -E 's/(Total unique colors:\*\*) 28/\1 29/' "$DOTFILES/docs/COLORS.md" >"$CC_DIR/count.md"
colors_run "$DOTFILES/starship/starship.toml" "$CC_DIR/count.md"
it "a declared total that no longer matches the tables exits 1"
assert_eq 1 "$RC"

sed 's/^### Core Colors.*/### Renamed/' "$DOTFILES/docs/COLORS.md" >"$CC_DIR/nocore.md"
colors_run "$DOTFILES/starship/starship.toml" "$CC_DIR/nocore.md"
it "a doc whose core table cannot be read exits 1 rather than comparing nothing"
assert_eq 1 "$RC"

# ── The checks on copies outside the palette tables ─────────────────────────
# Each case drifts one copy and leaves everything else real.
cc_env_run() { # VAR=value...
  OUT="$(env STARSHIP="$DOTFILES/starship/starship.toml" COLORS_DOC="$DOTFILES/docs/COLORS.md" \
    "$@" bash "$COLORS_CHECK" 2>&1)"
  RC=$?
}

sed 's/28-color palette/29-color palette/' "$DOTFILES/README.md" >"$CC_DIR/readme.md"
cc_env_run README_DOC="$CC_DIR/readme.md"
it "a copy of the total in the README that disagrees exits 1"
assert_eq 1 "$RC"

it "and says which number is wrong"
assert_contains "$OUT" "says 29 instead of 28"

sed "s/'#4af0d1'/'#123456'/" \
  "$DOTFILES/fish/conf.d/09-theme.fish" >"$CC_DIR/theme.fish"
it "the drifted fish theme copy really changed, so the case below proves something"
assert_contains "$(cat "$CC_DIR/theme.fish")" "#123456"

cc_env_run FISH_THEME="$CC_DIR/theme.fish"
it "a fish theme hex missing from COLORS.md exits 1"
assert_eq 1 "$RC"

it "and names the hex"
assert_contains "$OUT" "#123456"

# The Tab menu's colours are fish_pager_color_*, a prefix of their own that the check
# once left out.
sed "/^set -g fish_pager_color_description /s/'#737994'/'#abcdef'/" \
  "$DOTFILES/fish/conf.d/09-theme.fish" >"$CC_DIR/pager.fish"
cc_env_run FISH_THEME="$CC_DIR/pager.fish"
it "a pager hex missing from COLORS.md is caught too, and named"
assert_eq "1 #abcdef" "$RC $(grep -o '#abcdef' <<<"$OUT")"

sed 's/marker:84/marker:85/' "$DOTFILES/fish/conf.d/05-fzf.fish" >"$CC_DIR/fzf.fish"
cc_env_run FZF_CONF="$CC_DIR/fzf.fish"
it "an FZF --color string that no longer matches the quote in COLORS.md exits 1"
assert_eq 1 "$RC"

sed 's/104;213;255m/104;213;254m/' "$DOTFILES/claude/statusline.sh" >"$CC_DIR/statusline.sh"
cc_env_run STATUSLINE="$CC_DIR/statusline.sh"
it "a statusline COLOR_ line that no longer matches the quote in COLORS.md exits 1"
assert_eq 1 "$RC"

it "and names the colour"
assert_contains "$OUT" "COLOR_BLUE"
