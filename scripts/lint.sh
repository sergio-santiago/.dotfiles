#!/bin/bash
################################################################################
# Shell Script Linter
#
# Description:
#   Runs ShellCheck over every tracked bash script in the repo: the *.sh files
#   plus any extensionless file whose shebang names bash or sh, such as the
#   commands under scripts/bin/. Settings and the few rules disabled on purpose
#   live in .shellcheckrc at the repo root, each with its reason. Then fish's
#   own parser over every tracked *.fish file, since ShellCheck does not read
#   fish and a syntax error there only shows at the next shell start.
#
#   Asks git for the file list rather than walking the tree, so a scratch file
#   or anything ignored never fails the lint.
#
# Usage:
#   ./scripts/lint.sh   |   make lint
################################################################################

set -uo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! command -v shellcheck >/dev/null 2>&1; then
  echo "shellcheck not found. Run 'make brew'" >&2
  exit 1
fi

files=()
while IFS= read -r f; do
  [[ -f "$DOTFILES/$f" ]] || continue
  case "$f" in
    *.sh) files+=("$f") ;;
    *.*)  ;;
    *)    grep -qE '^#!.*\b(bash|sh)\b' <<< "$(head -n 1 "$DOTFILES/$f")" && files+=("$f") ;;
  esac
done < <(git -C "$DOTFILES" ls-files)

cd "$DOTFILES" || exit 1
status=0
if shellcheck "${files[@]}"; then
  echo "✓ ${#files[@]} scripts, no findings"
else
  status=1
fi

fish_files=()
while IFS= read -r f; do fish_files+=("$f"); done < <(git ls-files '*.fish')
if ! command -v fish >/dev/null 2>&1; then
  echo "! fish not found, ${#fish_files[@]} fish files not checked. Run 'make brew'" >&2
  status=1
else
  bad=0
  for f in "${fish_files[@]}"; do
    fish --no-execute "$f" || bad=$((bad + 1))
  done
  if ((bad)); then
    echo "✗ $bad of ${#fish_files[@]} fish files do not parse" >&2
    status=1
  else
    echo "✓ ${#fish_files[@]} fish files, no syntax errors"
  fi
fi
exit "$status"
