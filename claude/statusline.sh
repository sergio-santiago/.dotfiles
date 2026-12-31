#!/bin/bash
################################################################################
# Claude Code Status Line Generator
#
# Description:
#   Generates a responsive 2-column boxed statusline showing:
#     Left column:  project icon + folder, git branch + commits to push or pull,
#                   changed files + diff stats (+added / -deleted)
#     Right column: AI model + voice + context window + effort level,
#                   context bar + zone tag, usage bar + reset time
#
#   Column widths auto-fit the longest cell on each side (responsive layout).
#   The effort, zone and clock icons share a column: when the model row needs more
#   room it moves right and both bars grow to meet it, filled in proportion.
#   The middle │ stays vertically aligned regardless of content length.
#   The icon comes from the first LANG_MARKERS entry with a marker in the root.
#   Frameworks and languages are also looked for in direct subdirectories
#   before the runtimes and build tools get a say (see find_lang_entry), and
#   the folder icon shows when nothing matches.
#
# Input (via stdin):
#   JSON object matching Claude Code statusLine schema.
#   Fields consumed (all native, no external trackers):
#     .model.display_name                        → model name
#     .effort.level                              → effort level, absent on models without one
#     .workspace.current_dir  (fallback .cwd)    → folder
#     .context_window.total_input_tokens         → context bar % (tokens in context)
#     .context_window.context_window_size        → context bar % and the window beside the model
#     .rate_limits.five_hour.used_percentage     → usage bar %
#     .rate_limits.five_hour.resets_at           → reset countdown and the time mark in the usage bar
#
# Context bar:
#   The % is tokens in context against the model's whole window,
#   and settings.json sets autoCompactWindow to 1M, so compacting is a manual call
#   and auto-compaction (~967K) is only a safety net.
#   Not .context_window.used_percentage: since Claude Code 2.1.336 it measures
#   against the auto-compact window, so its meaning would follow that setting
#   (it read 25% at 100K tokens under the 400K `auto` of 2.1.334).
#
# Context zones, by what they mean on a 1M window:
#   <20% fresh     under 200K, no noticeable degradation
#   20-40% warm    200K-400K, inside the 400K Anthropic tunes `auto` to
#   40-60% heavy   400K-600K, past that point: more cost per turn, and long
#                  context degrades as a slope, not at a cliff
#   60%+ compact!  600K and up, time to /compact
#   The bar's gradient is spread over these zones, not over its length.
#   The 400K line is a judgement call (Anthropic picked it for cost and some
#   community status lines turn red there), not a measured quality cliff.
#
# Output:
#   5-line table with ANSI colors:
#     ╭──────────────────────┬───────────────────────────────╮
#     │  folder             │ 󰧑 Model · 󰗋  ┊ size · 󰪣 level │
#     │ 󰘬 branch ⇡N ⇣N $N    │ ctx% context-bar 󰖙 zone       │
#     │ +N !N ?N (N+ 󰓢 -N)   │ use% usage-bar 󱎫 reset        │
#     ╰──────────────────────┴───────────────────────────────╯
#
# Voice, after the model name: 󰗋 in pink when this session says its replies out loud,
# 󰻔 in grey when it does not. It reads the files of `speak claude on` and
# `off` (scripts/bin/speak).
#
# Separators of the model row: a dot joins two that go together (the model and its voice,
# the window and the effort), a dotted line splits the two pairs. The voice always shows,
# so the row keeps its shape.
#
# External dependencies: jq, python3 (both typically pre-installed on macOS).
# Optional: lolcat, rainbows the model name when present.
################################################################################

set -euo pipefail

# This runs on every repaint, so a git call that takes .git/index.lock makes a
# concurrent `git commit` in the same repo fail with "index.lock: File exists".
# Read-only from here: skip the optional index refresh that status would write.
export GIT_OPTIONAL_LOCKS=0

# Without a UTF-8 locale lolcat drops the model name and ${#text} counts bytes, not
# characters. A terminal sets one, a session started some other way may not.
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
    *[Uu][Tt][Ff]8*|*[Uu][Tt][Ff]-8*) ;;
    *) export LC_ALL=en_US.UTF-8 ;;
esac

################################################################################
# Color definitions (real ESC bytes via $'...')
################################################################################
readonly COLOR_BLUE=$'\033[38;2;104;213;255m'     # Folder name, untracked files
readonly COLOR_CYAN=$'\033[38;2;127;255;212m'     # Fresh context zone (matches starship docker)
readonly COLOR_YELLOW=$'\033[38;2;255;236;153m'   # Git branch (normal), warm context zone
readonly COLOR_ORANGE=$'\033[38;2;255;184;108m'   # Git special states, modified files, heavy context zone
readonly COLOR_GREEN=$'\033[38;2;68;243;115m'     # Added lines, staged files / fallback model
readonly COLOR_PURPLE=$'\033[38;2;189;147;249m'   # Clock icon and the time mark in the usage bar
readonly COLOR_RED=$'\033[38;2;255;85;85m'        # Deleted lines and files, conflicts, compact! context zone
readonly COLOR_WINDOW=$'\033[38;2;166;173;200m'   # Context window (blue-grey, no other cell uses it)
readonly COLOR_EFFORT=$'\033[38;2;177;185;249m'   # Effort level (the lavender Claude Code gives inline code)
readonly COLOR_PINK=$'\033[38;2;240;166;220m'     # The voice, in a session that says its replies out loud
readonly COLOR_DIM=$'\033[38;2;108;108;108m'      # Placeholders, zero counts, leading zeros, separators after the model
readonly COLOR_DIM_BRIGHT=$'\033[38;2;170;170;170m' # Diff arrows when changes present, commits and stash after the branch, parentheses
readonly COLOR_BAR_EMPTY=$'\033[38;2;70;70;70m'     # Empty part of both bars, darker than the dim text so it stays in the background
readonly COLOR_BORDER_GRADIENT='170;170;170 70;70;70 170;170;170' # Box border, left to right: light grey, dark grey, light grey
readonly COLOR_RESET=$'\033[0m'

################################################################################
# Icon definitions (Nerd Fonts)
################################################################################
readonly ICON_FOLDER=""
readonly ICON_GIT_BRANCH="󰘬 "
readonly ICON_GIT_REBASING=""
readonly ICON_GIT_MERGING=""
readonly ICON_GIT_CHERRY=""
readonly ICON_GIT_REVERTING=""
readonly ICON_GIT_DETACHED="󰃻"
readonly ICON_AI="󰧑"
readonly ICON_VOICE="󰗋"
readonly ICON_VOICE_OFF="󰻔"
readonly ICON_PAIR_SEPARATOR="·" # Joins two of a pair, where the dotted line splits
readonly ICON_CONFLICT="="
readonly ICON_STAGED="+"
readonly ICON_MODIFIED="!"
readonly ICON_DELETED="✘"
readonly ICON_UNTRACKED="?"
readonly ICON_AHEAD="⇡"
readonly ICON_BEHIND="⇣"
readonly ICON_STASH="$"
readonly ICON_BAR_FILLED='󱑽'
readonly ICON_BAR_CURRENT=''
readonly ICON_BAR_EMPTY='󰼮'
readonly ICON_USAGE_BAR_FILLED='▓'
readonly ICON_USAGE_BAR_TWO_THIRDS='▒'
readonly ICON_USAGE_BAR_THIRD='░'
readonly ICON_USAGE_BAR_TIME='│'
readonly ICON_USAGE_BAR_EMPTY='░'
readonly ICON_DIFF_ARROWS='󰓢'
readonly ICON_CLOCK='󱎫'
readonly ICON_ZONE_FRESH='󰜗'
readonly ICON_ZONE_WARM='󰖙'
readonly ICON_ZONE_HEAVY='󱗗'
readonly ICON_ZONE_COMPACT='󰚌'

# A circle that fills with the level: a quarter, half, three quarters, almost
# full, full. From the Material set, like the zone and clock icons it stacks on.
readonly ICON_EFFORT_LOW='󰪟'
readonly ICON_EFFORT_MEDIUM='󰪡'
readonly ICON_EFFORT_HIGH='󰪣'
readonly ICON_EFFORT_XHIGH='󰪤'
readonly ICON_EFFORT_MAX='󰪥'
readonly ICON_EFFORT_OTHER='󰺕'

# Between the model, its window and the effort level. Dotted: a solid │ fills the
# row's height and reads as a loose piece of the box.
readonly ICON_MODEL_SEPARATOR=''

# The effort, zone and clock icons share a column. The bars reach it, so it is
# also what sets their length: 10 cells at least, more when the model row needs it.
readonly MIN_BAR_LENGTH=10
readonly SEPARATOR_WIDTH=3 # A separator and the space on each side
readonly PERCENT_WIDTH=3 # "NN%"

readonly MAX_BRANCH_LENGTH=40
# Where each context zone starts, in % of the window (see the header)
readonly ZONE_WARM=20
readonly ZONE_HEAVY=40
readonly ZONE_COMPACT=60

readonly USAGE_WINDOW_SECONDS=18000 # The 5 hours of .rate_limits.five_hour

readonly ICON_SEPARATOR_LINE='─'
readonly ICON_SEPARATOR_T_TOP='┬'
readonly ICON_SEPARATOR_T_BOTTOM='┴'
readonly ICON_SEPARATOR_TOP_LEFT='╭'
readonly ICON_SEPARATOR_TOP_RIGHT='╮'
readonly ICON_SEPARATOR_BOTTOM_LEFT='╰'
readonly ICON_SEPARATOR_BOTTOM_RIGHT='╯'
readonly ICON_VBAR='│'

################################################################################
# Context/usage bar gradient colors (green -> yellow -> orange -> red)
################################################################################
readonly GRADIENT_COLORS=(
    $'\033[38;2;80;250;123m'    # 1: Green (Dracula green #50fa7b)
    $'\033[38;2;120;248;100m'   # 2: Green-lime
    $'\033[38;2;160;250;85m'    # 3: Lime
    $'\033[38;2;200;252;100m'   # 4: Yellow-lime
    $'\033[38;2;241;250;140m'   # 5: Yellow (Dracula yellow #f1fa8c)
    $'\033[38;2;255;210;100m'   # 6: Yellow-orange
    $'\033[38;2;255;184;108m'   # 7: Orange (Dracula orange #ffb86c)
    $'\033[38;2;255;140;90m'    # 8: Orange-red
    $'\033[38;2;255;100;70m'    # 9: Red-orange
    $'\033[38;2;255;85;85m'     # 10: Red (Dracula red #ff5555)
)

################################################################################
# Verify dependencies (jq for JSON parsing, python3 for column layout)
################################################################################
check_dependencies() {
    local missing=()
    command -v jq      &>/dev/null || missing+=("jq")
    command -v python3 &>/dev/null || missing+=("python3")
    if (( ${#missing[@]} > 0 )); then
        echo "Error: missing required dependencies: ${missing[*]}" >&2
        exit 1
    fi
}

################################################################################
# Parse JSON input from stdin
################################################################################
parse_input() {
    local input
    input=$(cat)
    if ! echo "$input" | jq empty 2>/dev/null; then
        echo "Error: Invalid JSON input" >&2
        exit 1
    fi
    echo "$input"
}

################################################################################
# Detect the project's language or framework from marker files in its root
#
# One entry per project kind: "NAME|icon|marker marker ...". NAME is for the
# tests, which assert on it rather than on a glyph nobody can read in a diff.
# The first entry with any marker present wins, so the order is the policy:
# frameworks before the language they are written in (a Laravel app also has a
# composer.json), languages before the JavaScript runtimes (a PHP or Python app
# often has a package.json for its assets), all of those before the generic build
# and deploy tools, and Docker last of all, since almost every project ships a
# compose file whatever it is.
# A marker with * is a glob, anything else a path. Looked for in the root, and the
# frameworks and languages one directory down too (see find_lang_entry).
#
# A Makefile is deliberately not a marker: every kind of project has one, so on
# its own it says nothing about the language.
################################################################################
readonly LANG_MARKERS=(
    # Frameworks
    "LARAVEL||artisan"
    "SYMFONY||symfony.lock"
    "RAILS||bin/rails"
    "DJANGO||manage.py"
    "NEXT||next.config.js next.config.mjs next.config.ts"
    "NUXT||nuxt.config.js nuxt.config.ts"
    "ASTRO||astro.config.mjs astro.config.js astro.config.ts"
    "SVELTE||svelte.config.js svelte.config.ts"
    "ANGULAR||angular.json"
    # Languages
    "PYTHON||requirements.txt pyproject.toml setup.py Pipfile uv.lock .python-version venv .venv"
    "RUST||Cargo.toml Cargo.lock"
    "GO||go.mod go.sum"
    "PHP||composer.json composer.lock"
    "JAVA||pom.xml build.gradle"
    "KOTLIN||build.gradle.kts *.kt"
    "HASKELL||stack.yaml cabal.project *.hs"
    "RUBY||Gemfile .ruby-version"
    "SWIFT||Package.swift *.xcodeproj"
    "DART||pubspec.yaml"
    "ELIXIR||mix.exs"
    "ERLANG||rebar.config"
    "SCALA||build.sbt"
    "CLOJURE||deps.edn project.clj"
    "OCAML||dune-project *.opam"
    "ELM||elm.json"
    "ZIG||build.zig"
    "NIM||*.nimble"
    "CRYSTAL||shard.yml"
    "V||v.mod"
    "LUA||*.rockspec .luarc.json"
    "JULIA||Project.toml"
    "PERL||cpanfile Makefile.PL"
    "R|󰟔|*.Rproj"
    "CSHARP||*.csproj *.sln"
    "FSHARP||*.fsproj"
    "CPP||*.cpp *.cc *.hpp"
    "C||*.c *.h"
    # JavaScript runtimes, the most specific first, after the languages since a
    # PHP or Python app often carries a package.json just for its front-end assets
    "DENO||deno.json deno.jsonc"
    "BUN||bun.lock bun.lockb"
    "TYPESCRIPT||tsconfig.json"
    "NODE||package.json node_modules .nvmrc"
    # Build and deploy tools, when no language said anything
    "CMAKE||CMakeLists.txt"
    "TERRAFORM||*.tf"
    "NIX||flake.nix default.nix"
    "DOCKER||Dockerfile compose.yaml compose.yml docker-compose.yaml docker-compose.yml"
)

# From this NAME on (JavaScript runtimes, build tools) an entry only counts in
# the root. The ones before it are also looked for one level down.
readonly ROOT_ONLY_FROM="DENO"

# Prints the path of each marker found directly in the given directories, one per line.
# One find for every marker and directory: a glob per marker and subdirectory took
# 8.5 ms per subdirectory, so a folder with 200 of them needed almost 2 seconds.
list_markers() {
    local entry marker markers tests=()
    for entry in "${LANG_MARKERS[@]}"; do
        # read, not an unquoted expansion, which would glob the markers against
        # this process's cwd
        read -ra markers <<< "${entry##*|}"
        for marker in "${markers[@]}"; do
            [[ "$marker" == */* ]] || tests+=(-o -name "$marker")
        done
    done
    find -L "$@" -mindepth 1 -maxdepth 1 \( "${tests[@]:1}" \) 2>/dev/null || true
}

# Succeeds when the entry in $1 has a marker among the paths in $2 (from
# list_markers), or as a path inside one of the directories that follow
entry_matches() {
    local entry="$1" found="$2" marker markers dir
    shift 2
    read -ra markers <<< "${entry##*|}"
    for marker in "${markers[@]}"; do
        if [[ "$marker" == */* ]]; then
            for dir in "$@"; do
                [[ -e "$dir/$marker" ]] && return 0
            done
        else
            # Unquoted on purpose, so the * of a marker works as one
            # shellcheck disable=SC2053
            [[ "$found"$'\n' == */$marker$'\n'* ]] && return 0
        fi
    done
    return 1
}

# Prints the detected LANG_MARKERS entry for $1, or nothing. Three passes:
#   1. frameworks and languages in the root
#   2. the same entries in each direct, non-hidden subdirectory, so a repo whose
#      backend lives in app/ next to a root tsconfig.json still shows the backend
#   3. the root-only entries (runtimes, build tools) in the root
# Within each pass the table order decides, as before.
find_lang_entry() {
    local dir="${1:-.}"
    local entry found sub sub_found subs=() root_only=0
    found=$(list_markers "$dir")
    for entry in "${LANG_MARKERS[@]}"; do
        [[ "${entry%%|*}" == "$ROOT_ONLY_FROM" ]] && break
        entry_matches "$entry" "$found" "$dir" && { printf '%s' "$entry"; return; }
    done
    for sub in "$dir"/*/; do
        [[ -d "$sub" ]] && subs+=("${sub%/}")
    done
    if (( ${#subs[@]} > 0 )); then
        sub_found=$(list_markers "${subs[@]}")
        for entry in "${LANG_MARKERS[@]}"; do
            [[ "${entry%%|*}" == "$ROOT_ONLY_FROM" ]] && break
            entry_matches "$entry" "$sub_found" "${subs[@]}" && { printf '%s' "$entry"; return; }
        done
    fi
    for entry in "${LANG_MARKERS[@]}"; do
        [[ "${entry%%|*}" == "$ROOT_ONLY_FROM" ]] && root_only=1
        (( root_only )) || continue
        entry_matches "$entry" "$found" "$dir" && { printf '%s' "$entry"; return; }
    done
}

# The NAME of the detected kind, for the tests
detect_language_name() {
    local entry
    entry=$(find_lang_entry "$1")
    printf '%s' "${entry%%|*}"
}

# The icon of the detected kind, or nothing
detect_language() {
    local entry
    entry=$(find_lang_entry "$1")
    entry="${entry#*|}"
    printf '%s' "${entry%%|*}"
}

################################################################################
# Extract git information with detailed status
# Output: two cells split by \x1f, or nothing outside a repository. The first is the
# branch in yellow, a state left halfway in orange, and commits and stash in grey. The
# second counts files, each kind in its colour, and is empty when nothing changed.
################################################################################
get_git_info() {
    # The session's directory, passed in and given to every git invocation. Run in
    # the process cwd instead, these cells could describe a different repository
    # from the folder cell beside them, which reads the same value from the payload.
    local dir="${1:-.}"

    # --absolute-git-dir, not --git-dir: the latter answers relative to $dir, so from
    # the repo root it prints a bare ".git" and the rebase/merge/cherry-pick tests
    # below resolved against this process's cwd instead. A conflicted rebase rendered
    # as DETACHED whenever the status line ran from anywhere but the repo itself.
    # It exits non-zero outside a repository just as --git-dir did, so one probe
    # serves as both the guard and the value.
    local git_dir
    if ! git_dir=$(git -C "$dir" rev-parse --absolute-git-dir 2>/dev/null); then
        echo ""
        return
    fi

    # One status call gives the branch, the counts against the upstream, the stash and
    # the files. In this format an unchanged side is a dot and a conflict its own line.
    local branch="" ahead=0 behind=0 stash_count=0
    local conflicts=0 staged=0 modified=0 deleted=0 untracked=0
    local line
    while IFS= read -r line; do
        case "$line" in
            "# branch.head "*) branch="${line#\# branch.head }" ;;
            "# branch.ab "*)
                read -r ahead behind <<< "${line#\# branch.ab }"
                ahead="${ahead#+}"
                behind="${behind#-}"
                ;;
            "# stash "*) stash_count="${line#\# stash }" ;;
            "u "*)  conflicts=$(( conflicts + 1 )) ;;
            "? "*)  untracked=$(( untracked + 1 )) ;;
            [12]" "*)
                [[ "${line:2:1}" != "." ]] && staged=$(( staged + 1 ))
                case "${line:3:1}" in
                    .) ;;
                    D) deleted=$(( deleted + 1 )) ;;
                    *) modified=$(( modified + 1 )) ;;
                esac
                ;;
        esac
    done < <(git -C "$dir" status --porcelain=v2 --branch --show-stash 2>/dev/null)

    if [[ "$branch" == "(detached)" ]]; then
        branch=""
    elif [[ -z "$branch" ]]; then
        # No status in a bare repository or inside .git
        branch=$(git -C "$dir" branch --show-current 2>/dev/null || true)
    fi
    if (( ${#branch} > MAX_BRANCH_LENGTH )); then
        branch="${branch:0:MAX_BRANCH_LENGTH-1}…"
    fi

    # A rebase detaches HEAD, the other three usually stay on the branch
    local state=""
    if [[ -d "${git_dir}/rebase-merge" || -d "${git_dir}/rebase-apply" ]]; then
        state="${ICON_GIT_REBASING} REBASING"
    elif [[ -f "${git_dir}/MERGE_HEAD" ]]; then
        state="${ICON_GIT_MERGING} MERGING"
    elif [[ -f "${git_dir}/CHERRY_PICK_HEAD" ]]; then
        state="${ICON_GIT_CHERRY} CHERRY-PICK"
    elif [[ -f "${git_dir}/REVERT_HEAD" ]]; then
        state="${ICON_GIT_REVERTING} REVERTING"
    elif [[ -z "$branch" ]]; then
        state="${ICON_GIT_DETACHED} DETACHED"
    fi

    [[ -n "$branch" ]] && branch="${COLOR_YELLOW}${ICON_GIT_BRANCH}${branch}"
    [[ -n "$state" ]] && state="${branch:+ }${COLOR_ORANGE}${state}"

    # Commits and stash belong to the branch, files to the row below
    local commits="" files=""
    [[ $ahead -gt 0 ]] && commits+=" ${ICON_AHEAD}${ahead}"
    [[ $behind -gt 0 ]] && commits+=" ${ICON_BEHIND}${behind}"
    [[ $stash_count -gt 0 ]] && commits+=" ${ICON_STASH}${stash_count}"
    [[ $conflicts -gt 0 ]] && files+=" ${COLOR_RED}${ICON_CONFLICT}${conflicts}"
    [[ $staged -gt 0 ]] && files+=" ${COLOR_GREEN}${ICON_STAGED}${staged}"
    [[ $modified -gt 0 ]] && files+=" ${COLOR_ORANGE}${ICON_MODIFIED}${modified}"
    [[ $deleted -gt 0 ]] && files+=" ${COLOR_RED}${ICON_DELETED}${deleted}"
    [[ $untracked -gt 0 ]] && files+=" ${COLOR_BLUE}${ICON_UNTRACKED}${untracked}"

    printf '%s\x1f%s' "${branch}${state}${commits:+$COLOR_DIM_BRIGHT$commits}" "${files# }"
}

################################################################################
# Get diff stats vs HEAD (staged + unstaged combined)
# Output: "added:deleted"
################################################################################
get_diff_stats() {
    local dir="${1:-.}"
    local added=0 deleted=0
    local stats
    # diff-index, not `diff HEAD`: porcelain diff rewrites the index when it
    # finishes even with GIT_OPTIONAL_LOCKS=0, and that still raced commits.
    # Before the first commit there is no HEAD, so it compares with an empty tree.
    stats=$(git -C "$dir" diff-index --shortstat HEAD 2>/dev/null) ||
        stats=$(git -C "$dir" diff-index --shortstat "$(git -C "$dir" hash-object -t tree /dev/null 2>/dev/null)" 2>/dev/null) ||
        stats=""
    if [[ "$stats" =~ ([0-9]+)[[:space:]]+insertion ]]; then
        added="${BASH_REMATCH[1]}"
    fi
    if [[ "$stats" =~ ([0-9]+)[[:space:]]+deletion ]]; then
        deleted="${BASH_REMATCH[1]}"
    fi
    echo "${added}:${deleted}"
}

################################################################################
# Format Unix epoch timestamp to relative time (e.g. 23m, 1h12m)
################################################################################
format_relative_time() {
    local target_epoch="${1%.*}"

    local now_epoch
    now_epoch=$(date +%s)

    local diff=$(( target_epoch - now_epoch ))
    [[ $diff -lt 0 ]] && diff=0

    local hours=$(( diff / 3600 ))
    local minutes=$(( (diff % 3600) / 60 ))

    if [[ $hours -gt 0 ]]; then
        printf '%dh%02dm' "$hours" "$minutes"
    else
        printf '%dm' "$minutes"
    fi
}

################################################################################
# Set REPLY to the gradient color of a context percentage. The gradient follows the
# zones instead of the whole bar: greens in fresh, yellows in warm, oranges in
# heavy, and red where compact! starts, so the bar and the word beside it agree.
# Not printed: a subshell per cell would add that many forks to every repaint.
################################################################################
get_context_color() {
    local percent="$1"
    local index=9
    if (( percent < ZONE_WARM )); then
        index=$(( percent * 3 / ZONE_WARM ))
    elif (( percent < ZONE_HEAVY )); then
        index=$(( 3 + (percent - ZONE_WARM) * 3 / (ZONE_HEAVY - ZONE_WARM) ))
    elif (( percent < ZONE_COMPACT )); then
        index=$(( 6 + (percent - ZONE_HEAVY) * 2 / (ZONE_COMPACT - ZONE_HEAVY) ))
    fi
    REPLY="${GRADIENT_COLORS[$index]}"
}

################################################################################
# Generate context usage bar with gradient colors, $2 cells long
#
# The arrow sits in the cell the percentage falls in, so the count rounds down,
# and takes the color of the percentage. Only a full bar has no arrow.
################################################################################
generate_context_bar() {
    local percent="${1:-0}"
    local bar_length="${2:-$MIN_BAR_LENGTH}"
    local filled=$(( percent * bar_length / 100 ))
    [[ $filled -gt $bar_length ]] && filled=$bar_length
    [[ $filled -lt 0 ]] && filled=0

    local bar=""
    local i
    for ((i=0; i<filled; i++)); do
        get_context_color $(( i * 100 / bar_length ))
        bar+="${REPLY}${ICON_BAR_FILLED}"
    done
    if [[ $filled -lt $bar_length ]]; then
        get_context_color "$percent"
        bar+="${REPLY}${ICON_BAR_CURRENT}"
    fi
    bar+="${COLOR_BAR_EMPTY}"
    for ((i=filled+1; i<bar_length; i++)); do
        bar+="${ICON_BAR_EMPTY}"
    done
    bar+="${COLOR_RESET}"
    printf '%s' "$bar"
}

################################################################################
# Generate usage bar with block characters, $2 cells long
#
# Each cell fills in thirds (░ ▒ ▓ in colour), so 13 cells make 39 steps. Any use
# at all paints the first third, or a low percentage would look like none.
# $3 is the share of the 5-hour window already gone, empty when unknown. A line
# marks it: colour past the line means using it up faster than it lasts. It stays
# out of the first cell until the colour goes past it, or it would hide all of it.
################################################################################
generate_usage_bar() {
    local percent="${1:-0}"
    local bar_length="${2:-$MIN_BAR_LENGTH}"
    local elapsed="${3:-}"
    local total=$(( bar_length * 3 ))
    local thirds=$(( (percent * total + 50) / 100 ))
    (( percent > 0 && thirds == 0 )) && thirds=1
    [[ $thirds -gt $total ]] && thirds=$total
    [[ $thirds -lt 0 ]] && thirds=0

    local mark=-1
    if [[ -n "$elapsed" ]]; then
        mark=$(( elapsed * bar_length / 100 ))
        [[ $mark -ge $bar_length ]] && mark=$(( bar_length - 1 ))
        (( mark == 0 && thirds <= 3 )) && mark=-1
    fi

    local bar=""
    local i color
    for ((i=0; i<bar_length; i++)); do
        color="${GRADIENT_COLORS[$(( i * 10 / bar_length ))]}"
        if (( i == mark )); then
            bar+="${COLOR_PURPLE}${ICON_USAGE_BAR_TIME}"
        elif (( thirds >= (i + 1) * 3 )); then
            bar+="${color}${ICON_USAGE_BAR_FILLED}"
        elif (( thirds == i * 3 + 2 )); then
            bar+="${color}${ICON_USAGE_BAR_TWO_THIRDS}"
        elif (( thirds == i * 3 + 1 )); then
            bar+="${color}${ICON_USAGE_BAR_THIRD}"
        else
            bar+="${COLOR_BAR_EMPTY}${ICON_USAGE_BAR_EMPTY}"
        fi
    done
    bar+="${COLOR_RESET}"
    printf '%s' "$bar"
}

################################################################################
# Print the share of the 5-hour window already gone (0-100), from its reset epoch
################################################################################
window_elapsed_percent() {
    local target_epoch="${1%.*}"
    local left=$(( target_epoch - $(date +%s) ))
    [[ $left -lt 0 ]] && left=0
    [[ $left -gt $USAGE_WINDOW_SECONDS ]] && left=$USAGE_WINDOW_SECONDS
    printf '%d' $(( (USAGE_WINDOW_SECONDS - left) * 100 / USAGE_WINDOW_SECONDS ))
}

################################################################################
# Get color for the usage percentage
################################################################################
get_percent_color() {
    local percent="${1:-0}"
    local filled=$(( (percent + 5) / 10 ))
    [[ $filled -gt 10 ]] && filled=10
    [[ $filled -lt 1 ]] && filled=1
    local index=$((filled - 1))
    printf '%s' "${GRADIENT_COLORS[$index]}"
}

################################################################################
# Format a 2-digit percentage. If value < 10, the leading "0" is dimmed.
################################################################################
format_percent() {
    local value="$1"
    local color="$2"
    if (( value < 10 )); then
        printf '%s0%s%d%%%s' "$COLOR_DIM" "$color" "$value" "$COLOR_RESET"
    else
        printf '%s%d%%%s' "$color" "$value" "$COLOR_RESET"
    fi
}

################################################################################
# Build the diff stats cell: "N+ 󰓢 -N" with + and - sides colored when nonzero
################################################################################
build_diff_cell() {
    local added="$1"
    local deleted="$2"
    local added_color="$COLOR_DIM"
    local deleted_color="$COLOR_DIM"
    local arrows_color="$COLOR_DIM"
    [[ "$added" -gt 0 ]] && added_color="$COLOR_GREEN"
    [[ "$deleted" -gt 0 ]] && deleted_color="$COLOR_RED"
    (( added > 0 || deleted > 0 )) && arrows_color="$COLOR_DIM_BRIGHT"
    printf '%s%d+ %s%s %s-%d%s' \
        "$added_color" "$added" \
        "$arrows_color" "$ICON_DIFF_ARROWS" \
        "$deleted_color" "$deleted" "$COLOR_RESET"
}

################################################################################
# Lay out 6 cells (3 left, 3 right) in a responsive 2-column box.
# Args: $1..$3 left rows, $4..$6 right rows (each may contain ANSI escapes).
# Computes visible widths via Python and aligns the dividing │ vertically.
# The border is drawn in a left-to-right gradient (COLOR_BORDER_GRADIENT).
################################################################################
layout_two_columns() {
    BORDER_GRADIENT="$COLOR_BORDER_GRADIENT" \
    RESET_COLOR="$COLOR_RESET" \
    SEP_LINE="$ICON_SEPARATOR_LINE" \
    SEP_T_TOP="$ICON_SEPARATOR_T_TOP" \
    SEP_T_BOTTOM="$ICON_SEPARATOR_T_BOTTOM" \
    SEP_TOP_LEFT="$ICON_SEPARATOR_TOP_LEFT" \
    SEP_TOP_RIGHT="$ICON_SEPARATOR_TOP_RIGHT" \
    SEP_BOTTOM_LEFT="$ICON_SEPARATOR_BOTTOM_LEFT" \
    SEP_BOTTOM_RIGHT="$ICON_SEPARATOR_BOTTOM_RIGHT" \
    VBAR="$ICON_VBAR" \
    python3 - "$@" <<'PYEOF'
import os, re, sys, unicodedata

ANSI = re.compile(r'\x1b\[[0-9;]*m')

def vwidth(s: str) -> int:
    """Visible cell width, ignoring ANSI escapes. Treats Nerd-Font PUA as 1 cell."""
    s = ANSI.sub('', s)
    w = 0
    for ch in s:
        cp = ord(ch)
        # Control characters, and accents stored apart from their letter (macOS
        # writes some file names that way): neither takes a cell
        if cp < 0x20 or unicodedata.combining(ch):
            continue
        # Nerd Fonts BMP PUA + Supplementary PUA, single-cell in Nerd Fonts
        if 0xE000 <= cp <= 0xF8FF or 0xF0000 <= cp <= 0x10FFFD:
            w += 1
            continue
        ea = unicodedata.east_asian_width(ch)
        w += 2 if ea in ('W', 'F') else 1
    return w

RESET = os.environ['RESET_COLOR']
SEP = os.environ['SEP_LINE']
T_TOP = os.environ['SEP_T_TOP']
T_BOT = os.environ['SEP_T_BOTTOM']
TL = os.environ['SEP_TOP_LEFT']
TR = os.environ['SEP_TOP_RIGHT']
BL = os.environ['SEP_BOTTOM_LEFT']
BR = os.environ['SEP_BOTTOM_RIGHT']
VBAR = os.environ['VBAR']

cells = sys.argv[1:7]
left  = cells[:3]
right = cells[3:]
lw = [vwidth(c) for c in left]
rw = [vwidth(c) for c in right]
lmax = max(lw) if lw else 0
rmax = max(rw) if rw else 0

# Inside-cell padding: 1 leading + content + 1 trailing  (both columns)
LEFT_LPAD, LEFT_RPAD  = 1, 1
RIGHT_LPAD, RIGHT_RPAD = 1, 1

# Every line opens with a non-whitespace char on purpose. Claude Code strips
# leading whitespace from status line rows, so a row that started with padding
# would shift left while the rule above it would not.

left_inner  = LEFT_LPAD + lmax + LEFT_RPAD
right_inner = RIGHT_LPAD + rmax + RIGHT_RPAD
width = 1 + left_inner + 1 + right_inner + 1   # total columns, borders included
mid_x = 1 + left_inner                         # column of the middle divider

# The border runs a horizontal gradient through these stops, so every border char
# takes the colour of its column, the vertical bars included.
STOPS = [tuple(int(v) for v in stop.split(';'))
         for stop in os.environ['BORDER_GRADIENT'].split()]

def colour_at(x: int) -> str:
    t = x / max(1, width - 1) * (len(STOPS) - 1)
    i = min(int(t), len(STOPS) - 2)
    f = t - i
    a, b = STOPS[i], STOPS[i + 1]
    r, g, bl = (round(a[k] + (b[k] - a[k]) * f) for k in range(3))
    return f"\x1b[38;2;{r};{g};{bl}m"

def rule(corner_l: str, tee: str, corner_r: str) -> str:
    chars = [corner_l] + [SEP] * left_inner + [tee] + [SEP] * right_inner + [corner_r]
    return ''.join(colour_at(x) + ch for x, ch in enumerate(chars)) + RESET

def bar(x: int) -> str:
    return f"{colour_at(x)}{VBAR}{RESET}"

lines = [rule(TL, T_TOP, TR)]
for i in range(3):
    lines.append(
        bar(0)
        + ' ' * LEFT_LPAD + left[i] + ' ' * (lmax - lw[i]) + ' ' * LEFT_RPAD
        + bar(mid_x)
        + ' ' * RIGHT_LPAD + right[i] + ' ' * (rmax - rw[i]) + ' ' * RIGHT_RPAD
        + bar(width - 1)
    )
lines.append(rule(BL, T_BOT, BR))
sys.stdout.write('\n'.join(lines))
PYEOF
}

################################################################################
# Shorten a token count for display: 200000 -> 200K, 1000000 -> 1M, 1500000 -> 1.5M
# Prints nothing for zero or an empty value.
################################################################################
format_window() {
    local tokens="${1:-0}"
    (( tokens > 0 )) || return 0

    if (( tokens < 1000000 )); then
        printf '%dK' $(( tokens / 1000 ))
        return
    fi
    local tenths=$(( tokens / 100000 ))
    printf '%d' $(( tenths / 10 ))
    (( tenths % 10 )) && printf '.%d' $(( tenths % 10 ))
    printf 'M'
}

################################################################################
# The voice icon that follows the model name
#   Each session has a file named after its tab, holding on or off. One that opened
#   before there was a file follows the default. Only builtins: this runs on every repaint.
################################################################################
build_voice_tag() {
    local state="${SPEAK_STATE:-$HOME/.config/speak}" tab="${TERM_SESSION_ID:-}" choice=off
    tab="${tab##*:}"
    tab="${tab//[^a-zA-Z0-9_-]/}"
    if [[ -n "$tab" && -r "$state/tabs/$tab" ]]; then
        read -r choice < "$state/tabs/$tab" || true # no newline at the end, so read returns 1
    elif [[ -e "$state/replies-on" ]]; then
        choice=on
    fi
    case "$choice" in
        on) printf '%s%s%s' "$COLOR_PINK" "$ICON_VOICE" "$COLOR_RESET" ;;
        *)  printf '%s%s%s' "$COLOR_DIM" "$ICON_VOICE_OFF" "$COLOR_RESET" ;;
    esac
}

################################################################################
# Build the effort tag: a circle that fills with the level, and its name.
# Prints nothing when the model has no effort level. An unknown one gets a plain
# circle and still shows by name.
################################################################################
build_effort_tag() {
    local level="$1"
    [[ -z "$level" ]] && return

    local icon
    case "$level" in
        low)    icon="$ICON_EFFORT_LOW" ;;
        medium) icon="$ICON_EFFORT_MEDIUM" ;;
        high)   icon="$ICON_EFFORT_HIGH" ;;
        xhigh)  icon="$ICON_EFFORT_XHIGH" ;;
        max)    icon="$ICON_EFFORT_MAX" ;;
        *)      icon="$ICON_EFFORT_OTHER" ;;
    esac
    printf '%s%s %s%s' "$COLOR_EFFORT" "$icon" "$level" "$COLOR_RESET"
}

################################################################################
# Print how many cells a bar gets so that its icon lands on the shared column.
# "100%" is one cell wider than "42%", and the bar gives that cell up.
################################################################################
bar_length_for() {
    local percent="$1"
    local icon_column="$2"
    local percent_width=$PERCENT_WIDTH
    (( percent >= 100 )) && percent_width=$(( PERCENT_WIDTH + 1 ))
    # A space on each side of the bar
    printf '%d' $(( icon_column - percent_width - 2 ))
}

################################################################################
# Build right-column cell #3: usage % + bar + reset time
################################################################################
build_usage_cell() {
    local session_pct="$1"
    local session_reset="$2"
    local icon_column="$3"

    if [[ -z "$session_pct" ]]; then
        printf '%sno usage data yet%s' "$COLOR_DIM" "$COLOR_RESET"
        return
    fi

    local session_color session_bar elapsed=""
    [[ -n "$session_reset" ]] && elapsed=$(window_elapsed_percent "$session_reset")
    session_color=$(get_percent_color "$session_pct")
    session_bar=$(generate_usage_bar "$session_pct" "$(bar_length_for "$session_pct" "$icon_column")" "$elapsed")

    printf '%s %s' "$(format_percent "$session_pct" "$session_color")" "$session_bar"

    if [[ -n "$session_reset" ]]; then
        local reset_time
        reset_time=$(format_relative_time "$session_reset")
        if [[ -n "$reset_time" ]]; then
            printf ' %s%s %s%s' "$COLOR_PURPLE" "$ICON_CLOCK" "$reset_time" "$COLOR_RESET"
        fi
    fi
}

################################################################################
# Format and print the complete status line as a 2-column responsive box
################################################################################
format_statusline() {
    local folder_name="$1"
    local lang_icon="$2"
    local git_info="$3"
    local model_name="$4"
    local context_percent="$5"
    local session_pct="$6"
    local session_reset="$7"
    local diff_stats="$8"
    local effort_level="$9"
    local context_window="${10}"

    local diff_added="${diff_stats%%:*}"
    local diff_deleted="${diff_stats#*:}"
    local percent_int=${context_percent%.*}
    percent_int=${percent_int:-0}

    # ─────── LEFT COLUMN ───────
    local display_icon="${lang_icon:-$ICON_FOLDER}"
    local left_1
    left_1=$(printf '%s%s %s%s' "$COLOR_BLUE" "$display_icon" "$folder_name" "$COLOR_RESET")

    local left_2
    if [[ -n "$git_info" ]]; then
        left_2="${git_info%%$'\x1f'*}${COLOR_RESET}"
    else
        left_2=$(printf '%s%suntracked%s' "$COLOR_DIM" "$ICON_GIT_BRANCH" "$COLOR_RESET")
    fi

    local left_3
    left_3=$(build_diff_cell "$diff_added" "$diff_deleted")
    # The parentheses make the lines one block, since +3 files and 3+ lines look alike
    local files="${git_info#*$'\x1f'}"
    [[ -n "$files" ]] && left_3="${files} ${COLOR_DIM_BRIGHT}(${left_3}${COLOR_DIM_BRIGHT})${COLOR_RESET}"

    # ─────── RIGHT COLUMN ───────
    local right_1=""
    if command -v lolcat &>/dev/null; then
        right_1=$(printf '%s %s' "$ICON_AI" "$model_name" | lolcat -f -p 0.2 -S 90 2>/dev/null) || right_1=""
    fi
    # Without lolcat, or when it fails: an error here would blank the whole line
    if [[ -z "$right_1" ]]; then
        right_1=$(printf '%s%s %s%s' "$COLOR_GREEN" "$ICON_AI" "$model_name" "$COLOR_RESET")
    fi

    # The brain icon and the space after it take 2 cells
    local model_width=$(( 2 + ${#model_name} ))
    local voice
    voice=$(build_voice_tag)
    # The icon is drawn wider than its cell, so it takes two and keeps its margin
    right_1+=$(printf ' %s%s %s ' "$COLOR_DIM" "$ICON_PAIR_SEPARATOR" "$voice")
    model_width=$(( model_width + SEPARATOR_WIDTH + 2 ))
    local window
    window=$(format_window "$context_window")
    if [[ -n "$window" ]]; then
        right_1+=$(printf ' %s%s %s%s%s' "$COLOR_DIM" "$ICON_MODEL_SEPARATOR" "$COLOR_WINDOW" "$window" "$COLOR_RESET")
        model_width=$(( model_width + SEPARATOR_WIDTH + ${#window} ))
    fi

    # Where the three icons start. A model row too long for the shortest bars
    # pushes the column right, and the bars grow with it. The separator goes right
    # before the icon, which only shows on a row short enough to leave slack.
    local icon_column=$(( PERCENT_WIDTH + 1 + MIN_BAR_LENGTH + 1 ))
    if [[ -n "$effort_level" ]]; then
        (( model_width + SEPARATOR_WIDTH > icon_column )) && icon_column=$(( model_width + SEPARATOR_WIDTH ))
        local effort_separator="$ICON_PAIR_SEPARATOR"
        [[ -n "$window" ]] || effort_separator="$ICON_MODEL_SEPARATOR"
        right_1+=$(printf '%*s%s%s %s' $(( icon_column - model_width - 2 )) '' "$COLOR_DIM" "$effort_separator" "$(build_effort_tag "$effort_level")")
    fi

    local context_bar percent_color
    context_bar=$(generate_context_bar "$percent_int" "$(bar_length_for "$percent_int" "$icon_column")")
    get_context_color "$percent_int"
    percent_color="$REPLY"
    local right_2
    right_2=$(printf '%s %s' "$(format_percent "$percent_int" "$percent_color")" "$context_bar")

    local zone_icon zone_text zone_color
    if   (( percent_int < ZONE_WARM )); then zone_icon="$ICON_ZONE_FRESH";   zone_text="fresh";    zone_color="$COLOR_CYAN"
    elif (( percent_int < ZONE_HEAVY )); then zone_icon="$ICON_ZONE_WARM";    zone_text="warm";     zone_color="$COLOR_YELLOW"
    elif (( percent_int < ZONE_COMPACT )); then zone_icon="$ICON_ZONE_HEAVY";   zone_text="heavy";    zone_color="$COLOR_ORANGE"
    else                              zone_icon="$ICON_ZONE_COMPACT"; zone_text="compact!"; zone_color="$COLOR_RED"
    fi
    right_2+=$(printf ' %s%s %s%s' "$zone_color" "$zone_icon" "$zone_text" "$COLOR_RESET")

    local right_3
    right_3=$(build_usage_cell "$session_pct" "$session_reset" "$icon_column")

    layout_two_columns "$left_1" "$left_2" "$left_3" "$right_1" "$right_2" "$right_3"
}

################################################################################
# Main execution
################################################################################
main() {
    check_dependencies

    local input
    input=$(parse_input)

    local json_output model_name current_dir folder_name context_percent context_window effort_level session_pct session_reset
    json_output=$(echo "$input" | jq -r '
        # The context rounds down, so a zone starts at its exact token count. The usage
        # rounds to the nearest, as 0.58 * 100 arrives as 57.99, and any use is 1% at least.
        (.context_window.context_window_size // 0) as $window
        | [
        .model.display_name // "Claude",
        .workspace.current_dir // .cwd // ".",
        (if $window > 0 then (.context_window.total_input_tokens // 0) * 100 / $window | floor else 0 end),
        $window,
        .effort.level // "",
        (.rate_limits.five_hour.used_percentage // "" | if type == "number" then (if . > 0 and . < 1 then 1 else round end) else . end),
        .rate_limits.five_hour.resets_at // ""
    ] | map(tostring) | join("\u001f")')
    # Split with parameter expansion rather than one `echo | cut` pipeline per
    # field. This runs on every repaint, and those cost ten forks and 10.4 ms against 0.22 ms
    # here, measured over 20 renders. The separator is the ASCII unit separator, which
    # no field contains. Not @tsv: it doubles the backslashes of a folder name, and
    # that path does not exist.
    #
    # Not `read -r a b c d e f`: the last three fields are `// ""` and can be empty, and
    # IFS splitting collapses a run of trailing separators, which would leave
    # session_pct holding what session_reset should. Peeling one field at a time
    # keeps an empty field empty.
    local rest="$json_output" sep=$'\x1f'
    model_name="${rest%%"$sep"*}";      rest="${rest#*"$sep"}"
    current_dir="${rest%%"$sep"*}";     rest="${rest#*"$sep"}"
    context_percent="${rest%%"$sep"*}"; rest="${rest#*"$sep"}"
    context_window="${rest%%"$sep"*}";  rest="${rest#*"$sep"}"
    effort_level="${rest%%"$sep"*}";    rest="${rest#*"$sep"}"
    session_pct="${rest%%"$sep"*}";     rest="${rest#*"$sep"}"
    session_reset="$rest"
    folder_name=$(basename "$current_dir")
    folder_name="${folder_name//[[:cntrl:]]/?}" # A tab or a line break would tear the box

    local lang_icon
    lang_icon=$(detect_language "$current_dir")

    local git_info
    git_info=$(get_git_info "$current_dir")

    local diff_stats
    diff_stats=$(get_diff_stats "$current_dir")

    format_statusline "$folder_name" "$lang_icon" "$git_info" "$model_name" "$context_percent" "$session_pct" "$session_reset" "$diff_stats" "$effort_level" "$context_window"
}


# Sourced by the test suite to reach single functions, so render only when run
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main
fi
