#!/usr/bin/env bash
################################################################################
# Tests for claude/statusline.sh: project kind detection and the rendered box
#
# The icon beside the folder name comes from an ordered marker table where the
# first match wins, so the order is the whole policy and the easy thing to break.
# Each case builds a throwaway project root with only the files named and asserts
# the NAME the table picks, which reads in a diff where a glyph would not.
#
# The precedence cases are the point: a framework beats its language, TypeScript
# beats Node, a language beats both a package.json that only builds its assets
# and Docker, and a bare Makefile says nothing.
#
# The render cases draw the whole box and check that its rows line up, and that
# an empty usage field from the JSON stays empty instead of shifting into the
# field beside it.
#
# The context cases check that the bar measures tokens against the model's whole
# window, and where each zone starts.
#
# The git cases build one throwaway repository per state and read the branch and
# diff cells. The rest feed the script what a real session can: decimals, a reset
# in the past, odd folder names, no lolcat, no locale and broken JSON.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

STATUSLINE="$DOTFILES/claude/statusline.sh"
SL_ROOT="$(mktemp -d "$SCRATCH/statusline.XXXXXX")"

# case name, expected NAME (empty for none), then the files to create
SL_CASES=(
  "makefile-alone||Makefile"
  "empty||"
  "laravel|LARAVEL|artisan composer.json docker-compose.yml"
  "symfony|SYMFONY|symfony.lock composer.json"
  "rails|RAILS|bin/rails Gemfile"
  "django|DJANGO|manage.py requirements.txt"
  "next|NEXT|next.config.mjs tsconfig.json package.json"
  "typescript|TYPESCRIPT|tsconfig.json package.json"
  "node|NODE|package.json"
  "deno|DENO|deno.json"
  "php-in-docker|PHP|composer.json docker-compose.yml Makefile"
  "php-with-assets|PHP|composer.json package.json"
  "python-with-assets|PYTHON|pyproject.toml package.json node_modules"
  "python-uv|PYTHON|uv.lock"
  "rust|RUST|Cargo.toml"
  "go|GO|go.mod"
  "kotlin-glob|KOTLIN|Main.kt"
  "ruby|RUBY|Gemfile"
  "swift|SWIFT|Package.swift"
  "elixir|ELIXIR|mix.exs"
  "csharp-glob|CSHARP|App.csproj"
  "cpp-beats-c|CPP|main.cpp util.h"
  "c|C|main.c Makefile"
  "cmake-alone|CMAKE|CMakeLists.txt"
  "terraform|TERRAFORM|main.tf"
  "docker-alone|DOCKER|Dockerfile"
  # one level down: frameworks and languages before the root's runtimes
  "nested-symfony|SYMFONY|app/symfony.lock app/composer.json tsconfig.json package.json docker-compose.yaml"
  "nested-php-in-docker|PHP|api/composer.json docker-compose.yml"
  "root-language-wins|PYTHON|pyproject.toml web/symfony.lock"
  "nested-ts-stays-root-only|NODE|package.json web/tsconfig.json"
  "hidden-subdir-ignored|NODE|package.json .cache/Cargo.toml"
  "nested-rails-path|RAILS|api/bin/rails package.json"
  "nested-glob|CSHARP|src/App.csproj package.json"
  "brackets-[id]|KOTLIN|Main.kt"
)

for c in "${SL_CASES[@]}"; do
  IFS='|' read -r name _ files <<< "$c"
  mkdir -p "$SL_ROOT/$name"
  for f in $files; do
    mkdir -p "$SL_ROOT/$name/$(dirname "$f")"
    : > "$SL_ROOT/$name/$f"
  done
done

# One bash for every case: sourcing the script is the slow part, and it renders
# nothing when sourced. Run from a bait directory whose files match the glob
# markers under other names: a glob that expanded here instead of under $dir would
# come back as Bait.kt, find no such file in the case, and miss the detection.
SL_BAIT="$(mktemp -d "$SCRATCH/statusline-bait.XXXXXX")"
: > "$SL_BAIT/Bait.kt"; : > "$SL_BAIT/Bait.csproj"; : > "$SL_BAIT/bait.tf"; : > "$SL_BAIT/bait.c"
SL_GOT="$(cd "$SL_BAIT" && bash -c '
  source "$1"; shift
  for d in "$@"; do printf "%s=%s\n" "$(basename "$d")" "$(detect_language_name "$d")"; done
' _ "$STATUSLINE" "$SL_ROOT"/*)"

for c in "${SL_CASES[@]}"; do
  IFS='|' read -r name want _ <<< "$c"
  got="$(awk -v n="$name=" 'index($0, n) == 1 { print substr($0, length(n) + 1) }' <<< "$SL_GOT")"
  it "$name → ${want:-nothing}"
  assert_eq "$want" "$got"
done

it "every table entry has a name, an icon and at least one marker"
assert_eq "" "$(bash -c '
  source "$1"
  for e in "${LANG_MARKERS[@]}"; do
    IFS="|" read -r n i m <<< "$e"
    [[ -n "$n" && -n "$i" && -n "$m" ]] || printf "%s " "$e"
  done
' _ "$STATUSLINE")"

it "detect_language returns the icon of the detected entry"
assert_eq "$(bash -c 'source "$1"; for e in "${LANG_MARKERS[@]}"; do [[ $e == RUST\|* ]] && { e="${e#*|}"; printf "%s" "${e%%|*}"; }; done' _ "$STATUSLINE")" \
  "$(bash -c 'source "$1"; detect_language "$2"' _ "$STATUSLINE" "$SL_ROOT/rust")"

# ── The rendered box ─────────────────────────────────────────────────────────
# Full renders from a JSON fixture, with a throwaway $HOME so no local
# state leaks in, and the ANSI stripped. Widths are measured here with the rule
# the layout documents (Nerd Font private-use glyphs are one cell, East Asian
# wide two), so a padding mistake shows up as rows of different widths.

sl_render() { # dir context_tokens rate_limits_json [context_window_size]
  printf '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"%s"},"context_window":{"total_input_tokens":%s,"context_window_size":%s},"rate_limits":%s}' \
    "$1" "$2" "${4:-1000000}" "$3" |
    env HOME="$SL_HOME" bash "$STATUSLINE" | sed $'s/\x1b\\[[0-9;]*m//g'
}

# Prints "<width>:<column of the middle divider>" for each row
sl_geometry() {
  python3 -c '
import sys, unicodedata
def w(ch):
    cp = ord(ch)
    if 0xE000 <= cp <= 0xF8FF or 0xF0000 <= cp <= 0x10FFFD: return 1
    return 2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1
for line in sys.stdin.read().splitlines():
    cols, mid = 0, -1
    for i, ch in enumerate(line):
        if i > 0 and i < len(line) - 1 and ch in "┬│┴" and mid < 0: mid = cols
        cols += w(ch)
    print(f"{cols}:{mid}")
'
}

SL_HOME="$(mktemp -d "$SCRATCH/statusline-home.XXXXXX")"
SL_SHORT="$(mktemp -d "$SCRATCH/statusline-render.XXXXXX")/a"
SL_LONG="$(dirname "$SL_SHORT")/a-folder-name-long-enough-to-widen-the-left-column"
mkdir -p "$SL_SHORT" "$SL_LONG"
SL_RESET=$(( $(date +%s) + 3600 ))

for dir in "$SL_SHORT" "$SL_LONG"; do
  OUT="$(sl_render "$dir" 420000 "{\"five_hour\":{\"used_percentage\":30,\"resets_at\":$SL_RESET}}")"
  it "$(basename "$dir" | cut -c1-12): the box has five rows"
  assert_eq 5 "$(grep -c . <<< "$OUT")"
  it "$(basename "$dir" | cut -c1-12): every row has the same width and the divider in the same column"
  assert_eq 1 "$(sl_geometry <<< "$OUT" | sort -u | grep -c .)"
done

OUT="$(sl_render "$SL_SHORT" 420000 '{}')"
it "no rate limits at all says so instead of drawing an empty bar"
assert_contains "$OUT" "no usage data yet"

it "and the context cell beside it keeps its own value"
assert_contains "$OUT" "42%"

OUT="$(sl_render "$SL_SHORT" 70000 '{"five_hour":{"used_percentage":30}}')"
it "usage with no reset time keeps the percentage in the usage cell"
assert_contains "$(sed -n 4p <<< "$OUT")" "30%"

it "and the empty reset field does not pull it into the context cell"
assert_contains "$(sed -n 3p <<< "$OUT")" "7%"

OUT="$(sl_render "$SL_SHORT" 70000 "{\"five_hour\":{\"resets_at\":$SL_RESET}}")"
it "a reset time with no percentage still reads as no usage data"
assert_contains "$OUT" "no usage data yet"

# The context bar's reference and zones. Row 3 is the context cell.
sl_context() { sl_render "$SL_SHORT" "$1" '{}' "$2" | sed -n 3p; }

it "a 1M model measures against its whole window"
assert_contains "$(sl_context 100000 1000000)" "10%"

it "warm starts at 200K"
assert_contains "$(sl_context 200000 1000000)" "warm"

it "heavy starts at 400K, past the window Anthropic tunes auto to"
assert_contains "$(sl_context 400000 1000000)" "heavy"

it "and stays heavy up to the last token under 600K"
assert_contains "$(sl_context 599999 1000000)" "heavy"

it "compact! starts at 600K"
assert_contains "$(sl_context 600000 1000000)" "compact!"

it "a 200K model measures against its own window"
assert_contains "$(sl_context 120000 200000)" "compact!"

it "no token count or window yet reads as empty, not as an error"
assert_contains "$(sl_context null null)" "00%"

# The model's context window and effort level follow its name on row 2.
sl_model() { # model_name window effort_json [usage_percent]
  printf '{"model":{"display_name":"%s"},"effort":%s,"workspace":{"current_dir":"%s"},"context_window":{"total_input_tokens":100000,"context_window_size":%s},"rate_limits":{"five_hour":{"used_percentage":%s,"resets_at":%s}}}' \
    "$1" "$3" "$SL_SHORT" "$2" "${4:-50}" "$SL_RESET" |
    env HOME="$SL_HOME" bash "$STATUSLINE" | sed $'s/\x1b\\[[0-9;]*m//g'
}

# What row 2 says from the model name on, without the box. The circle is a
# private-use glyph nobody can read in a diff, so it comes out as an O, and the
# dotted separator as a ┊.
sl_settings() { # window effort_json
  sl_model "Opus 1.0" "$1" "$2" | python3 -c '
import re, sys
row = sys.stdin.read().splitlines()[1]
row = row[row.index("Opus 1.0"):].rstrip("│").rstrip()
print(re.sub("[\U000f0000-\U0010fffd]", "O", row).replace("\ue621", "┊"))
'
}

# Prints the column where the closing "<icon> <word>" of rows 2, 3 and 4 starts
sl_tag_columns() {
  python3 -c '
import re, sys
for line in sys.stdin.read().splitlines()[1:4]:
    print(re.search(r"\S \S+ *│$", line).start())
'
}

# Prints "<full cells> <length>" of the usage bar on row 4, time mark included
sl_usage_bar() {
  python3 -c '
import sys
row = sys.stdin.read().splitlines()[3].split("%")[1]
bar = row.split()[0]
print(bar.count("▓"), len(bar))
'
}

for level in low medium high xhigh max ultra; do
  it "effort $level: shows by name after the context window"
  assert_eq "Opus 1.0 · O  ┊ 1M · O $level" "$(sl_settings 1000000 "{\"level\":\"$level\"}")"
done

it "a window under a million reads in K"
assert_eq "Opus 1.0 · O  ┊ 200K · O high" "$(sl_settings 200000 '{"level":"high"}')"

it "a window between two millions keeps one decimal"
assert_eq "Opus 1.0 · O  ┊ 1.5M · O high" "$(sl_settings 1500000 '{"level":"high"}')"

it "a model with no effort level leaves no separator behind"
assert_eq "Opus 1.0 · O  ┊ 1M" "$(sl_settings 1000000 null)"

it "no window yet leaves one separator before the effort level"
assert_contains "$(sl_settings null '{"level":"high"}')" " ┊ O high"

it "with neither, the model stands alone with its voice"
assert_eq "Opus 1.0 · O" "$(sl_settings null null)"

it "a missing effort level does not shift the usage row"
assert_contains "$(sl_model "Opus 1.0" 1000000 null | sed -n 4p)" "50%"

# The three icons share a column whatever the model row needs, and the bars reach it.
for model in "X" "Opus 1.0" "A model with a long name"; do
  OUT="$(sl_model "$model" 200000 '{"level":"medium"}')"
  it "$model: the three icons share a column, and the box stays closed"
  assert_eq "1 1" "$(sl_tag_columns <<< "$OUT" | sort -u | grep -c .) $(sl_geometry <<< "$OUT" | sort -u | grep -c .)"
done

# The voice icon always shows, so a session that talks and one that does not draw the
# same box, down to the last cell.
sl_voice() { sl_model "Opus 1.0" 1000000 '{"level":"high"}'; }
SILENT="$(sl_voice)"
mkdir -p "$SL_HOME/.config/speak"; : > "$SL_HOME/.config/speak/replies-on"
TALKING="$(sl_voice)"
rm -r "$SL_HOME/.config/speak"
it "a silent session shows the voice crossed out"
assert_contains "$SILENT" "󰻔"
it "one that talks shows it whole, and nothing else changes"
assert_eq "$SILENT" "${TALKING/󰗋/󰻔}"

it "a longer bar still fills in proportion"
assert_eq "18 36" "$(sl_usage_bar <<< "$OUT")"

it "with no effort level the bars keep their shortest length"
assert_eq "5 10" "$(sl_model "Opus 1.0" 1000000 null | sl_usage_bar)"

OUT="$(sl_model "Opus 1.0" 1000000 '{"level":"high"}' 100)"
it "100% is a cell wider, and its bar gives that cell up to keep the column"
assert_eq "1 16 17" "$(sl_tag_columns <<< "$OUT" | sort -u | grep -c .) $(sl_usage_bar <<< "$OUT")"

# The usage bar on its own: thirds of a cell, and the line at the time gone. A cell
# in colour prints as its glyph, an empty one as a dot, since both can be ░.
sl_bar() { # percent length [elapsed_percent]
  bash -c 'source "$1"; generate_usage_bar "$2" "$3" "$4" | sed "s/${COLOR_BAR_EMPTY/[/\\[}░/./g"' \
    _ "$STATUSLINE" "$1" "$2" "${3:-}" | sed $'s/\x1b\\[[0-9;]*m//g'
}

# percent, elapsed (empty for unknown), expected bar of 10 cells
SL_BARS=(
  "0||.........."
  "1||░........."
  "7||▒........."
  "10||▓........."
  "50||▓▓▓▓▓....."
  "54||▓▓▓▓▓░...."
  "57||▓▓▓▓▓▒...."
  "100||▓▓▓▓▓▓▓▓▓▓"
  "2|5|░........."
  "10|5|▓........."
  "20|5|│▓........"
  "2|16|░│........"
  "20|60|▓▓....│..."
  "70|40|▓▓▓▓│▓▓..."
  "45|50|▓▓▓▓▒│...."
  "50|50|▓▓▓▓▓│...."
  "58|50|▓▓▓▓▓│...."
  "63|50|▓▓▓▓▓│░..."
  "100|100|▓▓▓▓▓▓▓▓▓│"
)
for entry in "${SL_BARS[@]}"; do
  IFS="|" read -r pct gone want <<< "$entry"
  it "usage $pct%${gone:+ with $gone% of the time gone}: the bar reads $want"
  assert_eq "$want" "$(sl_bar "$pct" 10 "$gone")"
done

it "the time gone comes from the reset, and stays within 0 and 100"
assert_eq "0 50 100" "$(bash -c 'source "$1"; n=$(date +%s)
  echo "$(window_elapsed_percent $((n + 99999))) $(window_elapsed_percent $((n + 8990))) $(window_elapsed_percent $((n - 60)))"' _ "$STATUSLINE")"

it "with no reset time there is no line"
assert_not_contains "$(sl_render "$SL_SHORT" 70000 '{"five_hour":{"used_percentage":30}}' | sed -n 4p | cut -d% -f2 | sed 's/│$//')" "│"

it "the diff cell sets its arrows between the added and deleted lines"
assert_eq "12+ X -3" "$(bash -c 'source "$1"; build_diff_cell 12 3 | sed "s/$ICON_DIFF_ARROWS/X/"' _ "$STATUSLINE" | sed $'s/\x1b\\[[0-9;]*m//g')"

# The context bar takes its colours from the zones. Prints "<gradient step>" of the
# number, then "<arrow cell> <gradient step>" of the arrow, 0 being the first.
sl_context_bar() { # percent length
  bash -c 'source "$1"; get_context_color "$2"; printf "%s\n" "$REPLY"; generate_context_bar "$2" "$3"; printf "\n"; printf "%s\n" "$ICON_BAR_CURRENT" "${GRADIENT_COLORS[@]}"' \
    _ "$STATUSLINE" "$1" "$2" | python3 -c '
import re, sys
number, bar, arrow, *steps = sys.stdin.read().splitlines()
plain = re.sub(r"\x1b\[[0-9;]*m", "", bar)
colour = re.search("(\x1b\\[[0-9;]*m)" + arrow, bar)
print(steps.index(number), plain.find(arrow), steps.index(colour[1]) if colour else "-")
'
}

# percent, expected "<step of the number> <arrow cell, -1 for none> <step of the arrow>"
SL_CONTEXT_BARS=("0|0 0 0" "19|2 2 2" "20|3 2 3" "39|5 5 5" "40|6 5 6" "45|6 5 6" "59|7 7 7" "60|9 7 9" "99|9 12 9" "100|9 -1 -")
for entry in "${SL_CONTEXT_BARS[@]}"; do
  IFS="|" read -r pct want <<< "$entry"
  it "context $pct%: number and arrow share the zone's colour, and the arrow its cell"
  assert_eq "$want" "$(sl_context_bar "$pct" 13)"
done

it "the empty part of both bars is the same grey"
assert_eq "1 1" "$(bash -c 'source "$1"
  for bar in "$(generate_context_bar 0 10)" "$(generate_usage_bar 0 10)"; do grep -cF "$COLOR_BAR_EMPTY" <<< "$bar"; done' _ "$STATUSLINE" | xargs)"

# ── Git ──────────────────────────────────────────────────────────────────────
# One repository per state, with no user or system git config behind it.
SL_GIT="$(mktemp -d "$SCRATCH/statusline-git.XXXXXX")"
(
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
  cd "$SL_GIT" || exit
  sl_repo() { git init -q -b main "$1"; printf 'a\nb\n' > "$1/f"; git -C "$1" add f; git -C "$1" commit -qm 1; }
  sl_fork() { # a repo whose branches main and other change the same line
    sl_repo "$1"
    git -C "$1" checkout -qb other; echo X > "$1/f"; git -C "$1" commit -qam 2
    git -C "$1" checkout -q main; echo Y > "$1/f"; git -C "$1" commit -qam 3
  }
  sl_repo clean
  mkdir none
  git init -q -b main unborn; printf '1\n2\n' > unborn/n; git -C unborn add n
  sl_repo detached; git -C detached checkout -q --detach
  sl_fork merge; git -C merge merge other
  sl_fork cherry; git -C cherry cherry-pick other
  sl_fork revert; echo Z > revert/f; git -C revert commit -qam 4; git -C revert revert HEAD~1
  sl_fork rebase; git -C rebase checkout -q other; git -C rebase rebase main
  sl_repo files; for f in g h i; do echo 1 > "files/$f"; done; git -C files add .; git -C files commit -qm 2
  echo 2 >> files/g; git -C files add g; echo 3 >> files/g; echo 2 >> files/h; echo n > files/new; rm files/i
  sl_repo intent; echo n > intent/new; git -C intent add -N new
  sl_repo type; rm type/f; ln -s /tmp type/f
  sl_repo stash; echo c >> stash/f; git -C stash stash; echo d >> stash/f; git -C stash stash
  git init -q --bare origin.git; sl_repo ahead; git -C ahead remote add origin ../origin.git
  echo c >> ahead/f; git -C ahead commit -qam 2; git -C ahead push -qu origin main
  git -C ahead reset -q --hard HEAD~1
  for i in 1 2; do echo "$i" >> ahead/f; git -C ahead commit -qam "$i"; done
  sl_repo long; git -C long checkout -qb feature/a-branch-name-well-over-forty-characters-long
  sl_repo worktree-main; git -C worktree-main worktree add -q ../worktree -b feature/wt
  sl_repo 'back\slash'
  sl_repo "$(printf 'cafe\xcc\x81')"
) > /dev/null 2>&1

# "<repo>=<branch cell> / <files> / <added>:<deleted>", the glyphs printed as an O
SL_GIT_GOT="$(cd "$SL_BAIT" && GIT_CONFIG_GLOBAL=/dev/null bash -c '
  source "$1"; shift
  for d in "$@"; do info="$(get_git_info "$d")"; printf "%s=%s / %s\n" "$(basename "$d")" "$info" "$(get_diff_stats "$d")"; done
' _ "$STATUSLINE" "$SL_GIT"/* | python3 -c '
import re, sys
print(re.sub("[\ue000-\uf8ff\U000f0000-\U0010fffd]", "O", re.sub(r"\x1b\[[0-9;]*m", "", sys.stdin.read()).replace("\x1f", " / ")))')"

SL_GIT_CASES=(
  "clean|O main /  / 0:0"
  "none| / 0:0"
  "unborn|O main / +1 / 2:0"
  "detached|O DETACHED /  / 0:0"
  "merge|O main O MERGING / =1 / 4:0"
  "cherry|O main O CHERRY-PICK / =1 / 4:0"
  "revert|O main O REVERTING / =1 / 5:0"
  "rebase|O REBASING / =1 / 4:0"
  "files|O main / +1 !2 ✘1 ?1 / 3:1"
  "intent|O main / !1 / 1:0"
  "type|O main / !1 / 1:2"
  "stash|O main \$2 /  / 0:0"
  "ahead|O main ⇡2 ⇣1 /  / 0:0"
  "long|O feature/a-branch-name-well-over-forty-c… /  / 0:0"
  "worktree|O feature/wt /  / 0:0"
)
for entry in "${SL_GIT_CASES[@]}"; do
  IFS="|" read -r name want <<< "$entry"
  it "git $name: reads $want"
  assert_eq "$want" "$(sed -n "s/^$name=//p" <<< "$SL_GIT_GOT")"
done

it "the branch is yellow, a state left halfway orange and its conflicts red"
assert_eq "yes" "$(GIT_CONFIG_GLOBAL=/dev/null bash -c 'source "$1"
  [[ "$(get_git_info "$2")" == "$COLOR_YELLOW$ICON_GIT_BRANCH"main" $COLOR_ORANGE$ICON_GIT_MERGING MERGING"$'\''\x1f'\''"$COLOR_RED=1" ]] && echo yes' _ "$STATUSLINE" "$SL_GIT/merge")"

# Row 4 up to the middle divider, with the arrows as an X
sl_changes() {
  sl_render "$1" 70000 '{}' | python3 -c '
import re, sys
cell = sys.stdin.read().splitlines()[3].split("│")[1].strip()
print(re.sub("[\U000f0000-\U0010fffd]", "X", cell))'
}
it "changed files go before the lines, which are in parentheses"
assert_eq "+1 !2 ✘1 ?1 (3+ X -1)" "$(sl_changes "$SL_GIT/files")"

it "with no changed files, or no repository, the lines stand alone"
assert_eq "0+ X -0,0+ X -0" "$(sl_changes "$SL_GIT/clean"),$(sl_changes "$SL_GIT/none")"

it "a render leaves the index of the repository alone"
touch -t 203001010000 "$SL_GIT/clean/f"
SL_INDEX="$(cksum < "$SL_GIT/clean/.git/index")"
sl_render "$SL_GIT/clean" 70000 '{}' > /dev/null
assert_eq "$SL_INDEX" "$(cksum < "$SL_GIT/clean/.git/index")"

it "a folder with a backslash keeps its name and its repository"
OUT="$(sl_render "$SL_GIT/back\\\\slash" 70000 '{}')"
assert_eq "1 1" "$(sed -n 2p <<< "$OUT" | grep -cF ' back\slash ') $(sed -n 3p <<< "$OUT" | grep -c ' main ')"

it "an accent stored apart from its letter takes no cell"
# In NFD the accent is a character of its own, so the row holds one more than the rest
assert_eq 1 "$(sl_render "$SL_GIT/$(printf 'cafe\xcc\x81')" 70000 '{}' | python3 -c '
import sys, unicodedata
print(len({sum(not unicodedata.combining(c) for c in l) for l in sys.stdin.read().splitlines()}))')"

# ── What a session can send ──────────────────────────────────────────────────
# percentage as it arrives, expected number
for entry in "0|00%" "0.4|01%" "28.999999999999996|29%" "57.99999999999999|58%" "99.4|99%" "150|150%"; do
  IFS="|" read -r pct want <<< "$entry"
  it "usage $pct reads $want"
  assert_contains "$(sl_render "$SL_SHORT" 70000 "{\"five_hour\":{\"used_percentage\":$pct}}" | sed -n 4p)" " $want "
done

it "the countdown reads in hours and minutes, and stays at 0m once the reset is past"
assert_eq "0m 0m 59m 1h00m 2h05m" "$(bash -c 'source "$1"
  date() { echo 1000000; } # a fixed now, so no case sits on the edge of a second
  for left in -60 59 3599 3600 7500.9; do printf "%s " "$(format_relative_time "$((1000000 + ${left%.*})).9")"; done' _ "$STATUSLINE" | xargs)"

SL_BIN="$(mktemp -d "$SCRATCH/statusline-bin.XXXXXX")"
printf '#!/bin/sh\nexit 1\n' > "$SL_BIN/lolcat"; chmod +x "$SL_BIN/lolcat"
it "a lolcat that fails leaves the model name in plain green"
assert_contains "$(PATH="$SL_BIN:$PATH" sl_render "$SL_SHORT" 70000 '{}')" " Opus "

it "with no locale the model name is still there and the rows line up"
OUT="$(unset LANG LC_ALL LC_CTYPE; sl_render "$SL_SHORT" 70000 '{}')"
assert_eq "1 1" "$(grep -c ' Opus ' <<< "$OUT") $(sl_geometry <<< "$OUT" | sort -u | grep -c .)"

it "broken JSON exits with an error and draws nothing"
assert_eq "1:" "$(OUT="$(bash "$STATUSLINE" <<< '{"model":' 2>/dev/null)"; echo "$?:$OUT")"
