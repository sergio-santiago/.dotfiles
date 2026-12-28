#!/usr/bin/env bash
################################################################################
# Tests for the README's lists that restate the tree
#
# Several README sections are hand-written copies of something a machine can read:
# the Make targets table, the conf.d and functions lists, the
# fish load order diagram and the symlink table. Each was in sync when this test
# was written, and each is where the next drift lands, because nothing fails when
# a target, a test or a fish file is added and the README is not.
#
# Every list is compared as a set, in both directions, and a failure reports the
# names that differ rather than two counts, so it says what to add or remove.
#
# The table of tests in docs/TESTS.md is compared here too, for the same reason.
#
# One claim is not a list: that nothing in fish/ writes a universal variable.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

README="$DOTFILES/README.md"

# Lines under the heading that matches $1, up to the next heading of any level.
section() { # heading-regex
  awk -v h="$1" '$0 ~ h {on = 1; next} on && /^#/ {exit} on' "$README"
}

# The difference between two sorted lists, one line, empty when they agree.
set_diff() { # list-a list-b
  comm -3 <(printf '%s\n' "$1" | grep . | sort -u) <(printf '%s\n' "$2" | grep . | sort -u) |
    tr -d '\t' | tr '\n' ' ' | sed 's/ $//'
}

# ── Make targets ────────────────────────────────────────────────────────────
# `help` lists the targets itself and is not a row of the table.
MAKE_TARGETS="$(sed -nE 's/^([a-zA-Z0-9_-]+):.*## .*/\1/p' "$DOTFILES/Makefile" | grep -vx help)"
README_TARGETS="$(section '^#### Make targets' | sed -nE 's/^\| `make ([a-zA-Z0-9_-]+)` \|.*/\1/p')"

it "the README's Make targets table has a row for every documented target, and no others"
assert_eq "" "$(set_diff "$MAKE_TARGETS" "$README_TARGETS")"

it "the Makefile declares targets the test can read"
assert_eq 0 "$([[ -n "$MAKE_TARGETS" ]] && echo 0 || echo 1)"

# ── Tests table, in docs/TESTS.md ───────────────────────────────────────────
TEST_FILES="$(cd "$DOTFILES/scripts/tests" && ls test-*.sh)"
DOC_TESTS="$(sed -nE 's/^\| `(test-[a-z0-9-]+\.sh)` \|.*/\1/p' "$DOTFILES/docs/TESTS.md")"

it "the table in docs/TESTS.md names every test file, and no others"
assert_eq "" "$(set_diff "$TEST_FILES" "$DOC_TESTS")"

# ── fish/conf.d and fish/functions ──────────────────────────────────────────
CONFD_FILES="$(find "$DOTFILES/fish/conf.d" -maxdepth 1 -name '*.fish' -exec basename {} \; | sort)"
README_CONFD="$(section '^#### conf\.d/ files' | sed -nE 's/^- `([^`]+\.fish)`.*/\1/p')"

it "the README's conf.d list names every fragment, and no others"
assert_eq "" "$(set_diff "$CONFD_FILES" "$README_CONFD")"

FUNCTION_FILES="$(find "$DOTFILES/fish/functions" -maxdepth 1 -name '*.fish' -exec basename {} \; | sort)"
README_FUNCTIONS="$(section '^#### functions/ directory' | sed -nE 's/^- `([^`]+\.fish)`.*/\1/p')"

it "the README's functions list names every function file, and no others"
assert_eq "" "$(set_diff "$FUNCTION_FILES" "$README_FUNCTIONS")"

# The load order diagram labels each fragment by its number, "NN · name".
CONFD_NUMBERS="$(printf '%s\n' "$CONFD_FILES" | cut -c1-2)"
DIAGRAM_NUMBERS="$(grep -oE '\["[0-9]{2} · ' "$README" | grep -oE '[0-9]{2}')"

it "the fish load order diagram has a node for every conf.d number, and no others"
assert_eq "" "$(set_diff "$CONFD_NUMBERS" "$DIAGRAM_NUMBERS")"

it "the lists are not empty, so the comparisons above prove something"
assert_eq 0 "$([[ -n "$README_CONFD" && -n "$README_FUNCTIONS" && -n "$DOC_TESTS" ]] && echo 0 || echo 1)"

# ── No universal variables ──────────────────────────────────────────────────
# The README promises that nothing in fish/ writes a universal variable. `set -U` is
# the obvious way to break that. A bare `set -x` is the quiet one: when a universal of
# that name exists it writes to it, and fish saves it in fish_variables.
unscoped_sets() { # file... → file:line of each export with no -g, or universal
  awk '$1 == "set" {
    flags = ""
    for (i = 2; i <= NF && $i ~ /^-/; i++) flags = flags " " $i
    universal = flags ~ / -[a-zA-Z]*U/ || flags ~ / --universal/
    exported = flags ~ / -[a-zA-Z]*x/ || flags ~ / --export/
    scoped = flags ~ / -[a-zA-Z]*[gl]/ || flags ~ / --(global|local)/
    if (universal || (exported && !scoped)) print FILENAME ":" FNR
  }' "$@"
}

SETS="$(mktemp -d "$SCRATCH/sets.XXXXXX")/planted.fish"
printf '%s\n' 'set -gx GOOD 1' 'set -x BAD 1' '    set -Ux BAD 1' 'set -l x 0' 'set -g -x GOOD 1' >"$SETS"
it "a planted bare export and a planted universal are both found, and nothing else"
assert_eq "$SETS:2 $SETS:3" "$(unscoped_sets "$SETS" | tr '\n' ' ' | sed 's/ $//')"

it "no fish file writes a universal variable, as the README says"
assert_eq "" "$(unscoped_sets "$DOTFILES"/fish/*.fish "$DOTFILES"/fish/*/*.fish | tr '\n' ' ')"

# ── Symlink table ───────────────────────────────────────────────────────────
# Rows group sources with braces, `git/{config,ignore}`, and may end in `…` for
# "everything under here". Each row is expanded and compared with the sources in
# scripts/links.sh. A `…` entry covers every link under that prefix.
LINK_SOURCES="$(sed -nE 's%^[[:space:]]*"([^|]+)[|].*%\1%p' "$DOTFILES/scripts/links.sh")"
TABLE_ROWS="$(sed -nE 's/^\| `([^`]+)` \| `~[^`]*` \|$/\1/p' "$README")"

expand_row() { # a/{b,c/…} → a/b, a/c/…
  local row="$1" pre body post part
  if [[ "$row" =~ ^([^{]*)\{([^}]*)\}(.*)$ ]]; then
    pre="${BASH_REMATCH[1]}" body="${BASH_REMATCH[2]}" post="${BASH_REMATCH[3]}"
    IFS=',' read -ra parts <<<"$body"
    for part in "${parts[@]}"; do printf '%s%s%s\n' "$pre" "$part" "$post"; done
  else
    printf '%s\n' "$row"
  fi
}
TABLE_SOURCES="$(while IFS= read -r row; do expand_row "$row"; done <<<"$TABLE_ROWS")"

# Each link source must be named by the table, exactly or under a `…` prefix.
UNLISTED=""
while IFS= read -r src; do
  covered=0
  while IFS= read -r entry; do
    if [[ "$entry" == *"…" ]]; then
      [[ "$src" == "${entry%…}"* ]] && covered=1
    elif [[ "$src" == "$entry" ]]; then
      covered=1
    fi
  done <<<"$TABLE_SOURCES"
  ((covered)) || UNLISTED+="$src "
done <<<"$LINK_SOURCES"

it "the README's symlink table covers every source in links.sh"
assert_eq "" "${UNLISTED% }"

# And each table entry names something links.sh really links.
STALE=""
while IFS= read -r entry; do
  found=0
  while IFS= read -r src; do
    if [[ "$entry" == *"…" ]]; then
      [[ "$src" == "${entry%…}"* ]] && found=1
    elif [[ "$src" == "$entry" ]]; then
      found=1
    fi
  done <<<"$LINK_SOURCES"
  ((found)) || STALE+="$entry "
done <<<"$TABLE_SOURCES"

it "the README's symlink table names nothing links.sh does not link"
assert_eq "" "${STALE% }"

it "the symlink table has rows the test can read"
assert_eq 0 "$([[ -n "$TABLE_SOURCES" ]] && echo 0 || echo 1)"
