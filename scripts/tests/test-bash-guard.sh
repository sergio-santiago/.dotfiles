#!/usr/bin/env bash
################################################################################
# Tests for claude/hooks/bash-guard.py and guard_cards.py
#
# No case runs the command it tests: the hook only reads the text. GitHub is a
# fake `gh` that answers reads and fails the suite on anything else, and the git
# side uses repositories made here.
#
# Tested from both sides: an action of the list that goes through does it with
# nobody asked, and a question about anything else is the noise that ended in
# approving without reading.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

HOOKS="$DOTFILES/claude/hooks"
G="$SCRATCH/guard"
mkdir -p "$G/bin" "$G/free"

# ── A fake GitHub, and repositories to read ─────────────────────────────────
cat >"$G/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "$*" >>"$GH_LOG"
case "$*" in
  "pr view 404"*) exit 1 ;;
  "pr view 7 "*) exec sleep 6 ;;
  "pr view 8 "*) printf '%s' '{"number":8,"title":"feat: list","body":"","baseRefName":"feature/dev-1-a-branch-with-a-name-too-long-for-one-line-of-the-box","headRefName":"feature/y","isDraft":false,"additions":1,"deletions":0,"changedFiles":1,"reviewDecision":"","statusCheckRollup":[]}' ;;
  "pr view"*) printf '%s' '{"number":12,"title":"feat: reports","body":"One\nTwo\nThree","baseRefName":"master","headRefName":"feature/x","isDraft":false,"additions":10,"deletions":2,"changedFiles":3,"reviewDecision":"APPROVED","statusCheckRollup":[{"conclusion":"SUCCESS"},{"conclusion":"SKIPPED"},{"conclusion":"FAILURE"},{"status":"IN_PROGRESS","conclusion":""}]}' ;;
  "api graphql -f id=PRRT_x"*) printf '[12,"feat: reports","ana","Why this?"]' ;;
  "api repos/o/web/pulls/comments/5"*) printf '["ana","Why this?"]' ;;
  *) echo "UNEXPECTED $*" >>"$GH_LOG"; exit 1 ;;
esac
GH
chmod +x "$G/bin/gh"
export GH_LOG="$G/gh.log"; : >"$GH_LOG"

fake_git() { git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
git init -q --bare "$G/remote.git"
git init -q -b main "$G/web"
(
  cd "$G/web" || exit
  echo a >a.txt; git add a.txt; fake_git commit -qm "feat: first"
  git remote add origin "$G/remote.git"; git push -q -u origin main; git remote set-head origin main
  git switch -qc feature/x; echo b >b.txt; git add b.txt; fake_git commit -qm "feat: second"
  echo c >c.txt; git add c.txt; echo changed >>a.txt
  git remote set-url origin https://example.invalid/o/web.git
)
git clone -q "$G/remote.git" "$G/clone"

# Runs the hook with only $G/free as a temporary folder, since the scratch is one
hook() { # command [cwd]
  jq -n --arg c "$1" --arg d "${2:-$G/web}" '{tool_input: {command: $c, description: "d", timeout: 9}, cwd: $d}' |
    PATH="$G/bin:$PATH" PYTHONDONTWRITEBYTECODE=1 python3 -c '
import importlib.util, os, sys
sys.path.insert(0, sys.argv[1])
spec = importlib.util.spec_from_file_location("guard", sys.argv[1] + "/bash-guard.py")
guard = importlib.util.module_from_spec(spec); spec.loader.exec_module(guard)
guard.TEMPORARY = (os.path.realpath(sys.argv[2]) + "/", "/private/tmp/x/")
guard.SECONDS = 1
guard.main() if not sys.argv[3] else [print(guard.decide(*case)[0]) for case in map(guard.json.loads, open(sys.argv[3]))]
' "$HOOKS" "$G/free" "$CASES"
}
CASES=""
shown() { hook "$@" | jq -r '.hookSpecificOutput.updatedInput.description'; }
# The decisions are taken in one go at the end, since a process for each is slow
WANTED=(); COMMANDS=(); PLACES=()
expect() { WANTED+=("$1"); COMMANDS+=("$2"); PLACES+=("${3:-$G/web}"); }
has() { it "the card of \`${2//$'\n'/ ⏎ }\` says: ${1//$'\n'/ ⏎ }"; assert_contains "$(shown "$2" "${3:-}")" "$1"; }

# ── The list asks, however it is written ────────────────────────────────────
for c in 'gh pr merge 12 --squash' 'gh -R o/web pr merge 12' 'gh pr merge 12 -R o/web -m' '/opt/homebrew/bin/gh pr merge 12' \
  'GH_PAGER= gh pr merge 12' 'gh stack merge 12 --yes' 'gh api -X PUT repos/o/web/pulls/12/merge' \
  'gh api -X PUT repos/o/web/pulls/12/merge-async -f merge_method=squash -f sha=abc' 'gh api --method=PUT repos/o/web/pulls/12/merge' \
  'gh api -X POST repos/o/web/merges -f base=master -f head=x' \
  "gh api graphql -f query='mutation{mergePullRequest(input:{pullRequestId:\"x\"}){clientMutationId}}'" \
  'gh workflow run deploy.yaml -f environment=prod' 'gh release create v1.0.0 --notes x' 'gh repo delete o/web --yes' \
  'git push' 'git push origin main' 'git push origin HEAD:main' 'git push --force-with-lease' 'git push origin --delete feature/x' \
  'git push origin :feature/x' "git -C $G/web push" 'git -c push.default=current push origin main' 'git --no-pager push' \
  'git commit -m "feat: x"' "git -C $G/web commit -qam 'feat: x'" 'git rebase origin/main' 'git branch -D old' 'git branch -qD old' \
  'git clean -fd' 'gh pr create --draft --title t --body b' 'gh pr edit 12 --title t' 'gh pr ready 12' 'gh pr close 12' \
  'gh pr comment 12 --body hi' 'gh pr review 12 --approve' 'gh issue create --title t --body b' 'gh run rerun 9 --failed' \
  'gh api -X DELETE repos/o/web/git/refs/heads/x' 'gh api repos/o/web/issues/12/comments -f body=hi'; do
  expect ask "$c"
done

# ── Mixed with something else, it goes back to Claude ───────────────────────
for c in 'cd /x && git push origin main' 'git add . && git commit -m x' 'gh pr merge 12 | tail -1' 'gh pr merge 12 2>&1' 'gh pr merge $n' \
  'for n in 1 2; do gh pr merge $n --squash; done' "bash -c 'gh pr merge 12'" 'echo hi; gh pr merge 12' 'echo $(gh pr merge 12)' \
  'sleep 5 && gh workflow run deploy.yaml -f environment=prod' 'P=repos/o/web/pulls/12/merge; gh api -X PUT $P' \
  'W=/x/web; git -C $W push -q' 'if true; then git push; fi' 'echo 12 | xargs gh pr merge' 'git -C "$W" -c a=b push' \
  $'cat > b.md <<\'EOF\'\ntext\nEOF\ngh pr edit 12 --body-file b.md' $'bash <<EOF\ngh pr merge 12\nEOF' \
  "q='mutation{x}'; gh api graphql -f query=\"\$q\"" 'gh api graphql -F query=@m.graphql | cat' 'git commit -m "costs $5"' \
  "git commit -m \"don't\" && gh pr merge 12 --subject 'x'" 'git rebase -q origin/main; cd /private/tmp/x' $'git commit -F - <<EOF\nx\nEOF'; do
  expect deny "$c"
done
it "says how to send it"
assert_contains "$(hook 'cd /x && git push' | jq -r '.hookSpecificOutput.permissionDecisionReason')" "Bash call of its own"

# ── Everything else is not its business ─────────────────────────────────────
for c in 'ls -la' 'rm -rf /private/tmp/claude/x' 'rm -rf "$S"/old/*' 'make test' 'git status' 'git log --oneline | head' 'git push --dry-run' \
  'git fetch origin main' 'git switch main' 'git branch --list' 'git branch -d merged' 'git rebase --continue' 'git rebase --abort' \
  'git reset --hard HEAD~1' 'git clean -nd' 'git stash push' 'git commit-tree x' 'gh pr view 12 --json title' 'gh pr checks 12 | cat' \
  'gh pr merge --help' 'gh run list' 'gh stack view' 'gh api repos/o/web/pulls/12/comments' 'gh api -X GET search/issues -f q=x' \
  'gh api repos/o/web/pulls/12/merge-async/uuid | jq .' "gh api graphql -f query='{ viewer { login } }'" \
  "q='query{viewer{login}}'; gh api graphql -f query=\"\$q\"" 'grep -rn "gh pr merge" docs' "echo 'git push origin main'" \
  $'cat > notes.md <<\'EOF\'\ngit push origin main\nEOF' 'python3 -c "print(1)" && git diff'; do
  expect - "$c"
done

# ── Local actions are free in temporary folders and in marked repositories ──
git init -q "$G/free/repo"; git init -q "$G/notes"; git -C "$G/notes" config claude.askLocal false
for c in 'git commit -m x' 'git add . && git commit -m x' 'git rebase main' 'git branch -D old'; do
  expect - "$c" "$G/free/repo"
  expect - "$c" "$G/notes"
done
expect - "cd $G/notes && git add -A && git commit -qm x"
expect - "N=$G/notes; git -C \$N add -A; git -C \$N commit -qm x"
expect - 'D=$(mktemp -d); cd $D && git init -q && git commit -qm x'
expect ask 'git push https://example.invalid/o/notes.git main' "$G/notes"
expect - 'git push' "$G/clone"
expect - 'git push origin main' "$G/clone"
expect - "git push $G/remote.git main"
expect ask 'gh pr merge 12' "$G/free/repo"
expect deny "cd $G/notes && git commit -qm x; git -C $G/web commit -qm y"

for i in "${!COMMANDS[@]}"; do printf '%s\0%s\0' "${COMMANDS[i]}" "${PLACES[i]}"; done |
  jq -Rsc 'split("\u0000")[:-1] | [range(0; length; 2) as $i | [.[$i], .[$i + 1]]][]' >"$G/cases"
CASES="$G/cases"; GOT="$(hook "")"; CASES=""; i=0
while read -r got; do
  it "${WANTED[i]}: ${COMMANDS[i]//$'\n'/ ⏎ }"; assert_eq "${WANTED[i]}" "$got"; i=$((i + 1))
done <<<"$GOT"
it "every case was decided"; assert_eq "${#COMMANDS[@]}" "$i"

# ── What the cards say ──────────────────────────────────────────────────────
has $'║ 🔀  MERGE A MASTER                                              🛑 CRÍTICO ║' 'gh pr merge 12 -R o/web --squash'
has $'  PR         #12 · web\n  Título     feat: reports\n  Cambios    3 archivos   +10 −2\n  CI         ✅ 2 bien   ❌ 1 mal   ⏳ 1 sin acabar\n  Review     ✅ aprobada' 'gh pr merge 12 -R o/web'
has $'║ 🔀  MERGE A FEATURE/DEV-1-A-BRANCH-WITH-A-NAME-TOO-LONG-FOR-    🛑 CRÍTICO ║\n║     ONE-LINE-OF-THE-BOX                                                    ║\n╚' 'gh pr merge 8 -R o/web'
has '🔀  MERGE A MASTER' 'gh api -X PUT repos/o/web/pulls/12/merge-async -f sha=abc'
has 'Ojo        Se salta las reglas' 'gh pr merge 12 --admin'
has 'debajo en el stack' 'gh stack merge 12'
has 'No he podido leer la PR' 'gh pr merge 404'
has '🚀  DEPLOY A PRODUCCIÓN ' 'gh workflow run deploy.yaml -R o/web -f environment=prod'
has $'  Rama       la principal · web\n  Workflow   deploy.yaml\n  Opciones   environment=prod' 'gh workflow run deploy.yaml -R o/web -f environment=prod'
has '🤖  LANZAR UN WORKFLOW' 'gh workflow run lint.yaml'
has '📤  PUSH A MAIN ' 'git push origin HEAD:main'
has $'  Rama       main · web\n\n  Commits    1 nuevo' 'git push origin HEAD:main'
has '💥  PUSH FORZADO A MAIN' 'git push -f origin main'
has $'│ 📤  PUSH A TU RAMA                                               🔶 REMOTO │' 'git push'
has '  feat: second' 'git push -u origin HEAD'
has '💥  PUSH FORZADO A TU RAMA' 'git push --force-with-lease origin feature/x'
has '🔥  BORRAR UNA RAMA REMOTA' 'git push origin --delete feature/x'
has $'│ 📝  COMMIT                                                        🔹 LOCAL │' 'git commit -m x'
has $'  Rama       feature/x · web\n  Mensaje    feat: x\n             (y 2 líneas de detalle)\n\n  Archivos   1   +1 −0\n             c.txt   +1 −0        nuevo' 'git commit -m "feat: x" -m "- one
- two"'
has $'  Archivos   2   +2 −0\n             a.txt   +1 −0\n             c.txt   +1 −0        nuevo' 'git commit -qam "feat: x"'
has 'Cambia el último commit' 'git commit --amend -m x'
has 'Sobre      origin/main' 'git rebase origin/main'
has 'feat: second' 'git branch -D feature/x'
printf 'One\nTwo, changed\nThree' >"$G/body.md"
has $'  Título     feat: reports\n\n  Antes      Two\n  Ahora      Two, changed' "gh pr edit 12 --body-file $G/body.md"
has '+ Revisor  ana' 'gh pr edit 12 --add-reviewer ana'
has '👀  PR LISTA PARA REVISAR' 'gh pr ready 12'
has $'  Título     t\n  Rama       feature/x → main\n  Estado     en borrador · web\n\n  Texto      One\n             Two, changed' "gh pr create -R o/web --draft --base main --title t --body-file $G/body.md"
has $'  Título     feat: reports\n\n  Texto      It\'s done' "gh pr comment 12 --body \"It's done\""
has '✅  APROBAR UNA PR' 'gh pr review 12 --approve'
has $'  PR         #12 · web\n  Para ana   «Why this?»\n\n  Texto      Done' 'gh api repos/o/web/pulls/12/comments/5/replies -f body=Done'
thread="gh api graphql -f query='mutation(\$t:ID!,\$b:String!){addPullRequestReviewThreadReply(input:{pullRequestReviewThreadId:\$t,body:\$b}){clientMutationId} resolveReviewThread(input:{threadId:\$t}){clientMutationId}}' -f t=PRRT_x -f b=Done"
has '💬  RESPONDER Y CERRAR EL HILO' "$thread"
has $'  PR         #12\n  Título     feat: reports\n  Para ana   «Why this?»\n\n  Texto      Done' "$thread"
has '🔥  BORRAR EN GITHUB' 'gh api -X DELETE repos/o/web/git/refs/heads/x'

mkdir -p "$G/web/src/a/very/long/path/of/folders/inside/others" && for ((i = 0; i < 9; i++)); do echo x >"$G/web/src/a/very/long/path/of/folders/inside/others/f$i"; done
git -C "$G/web" add src
has $'src/…/path/of/folders/inside/others   +9 −0        9 archivos' 'git commit -m x'

# Every line of a box has the same width, counting an emoji as two columns. One
# that ends in U+FE0F is one column in some terminals, and would bend the side.
it "the emoji of every box have a width that all terminals agree on"
assert_eq "" "$(cd "$HOOKS" && PYTHONDONTWRITEBYTECODE=1 python3 -c '
import guard_cards as g
used = [icon for _, icon, _ in g.GH.values()] + [icon for icon, _ in g.GIT_LOCAL.values()] + [level.split()[0] for level in g.REACH]
import re
used += re.findall(r"\"([^\x00-\u2fff]|[\u2600-\u27bf])\"", open("guard_cards.py").read())
print(*sorted({i for i in used if g.columns(i) != 2}), end="")
for level in g.REACH:
    for title in ("TITLE", "MERGE A FEATURE/" + "LONG-NAME-" * 12, "X" * 200):
        widths = {g.columns(line) for line in g.box(level, "📝", title)}
        if widths != {g.WIDTH + 2}: print(level, title, widths)')"

it "a long text says how much of it is missing, and fits"
for ((i = 0; i < 90; i++)); do echo "Line $i of a long text to publish"; done >"$G/long.md"
long="$(shown "gh pr create --title t --body-file $G/long.md")"
assert_contains "$long" "🔎 Faltan "
it "a long card stays under the limit of Claude Code"
assert_eq "${#long}" "$((${#long} < 1990 ? ${#long} : 1990))"
it "and is short enough to keep its title on screen"
rows=$(($(wc -l <<<"$long")))
assert_eq "$rows" "$((rows <= 23 ? rows : 23))"
it "one endless line does not hide the rest of the card"
endless="$(head -c 3000 /dev/zero | tr '\\0' x)"
assert_contains "$(shown "gh pr comment 12 --body $endless")" "feat: reports"
it "and tells the user to say no when the rest was not shown"
assert_contains "$long" "di que no"

it "a slow GitHub still asks, before the timeout of the hook"
start=$SECONDS; slow="$(hook 'gh pr merge 7')"
assert_eq "ask yes" "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$slow") $([[ $((SECONDS - start)) -le 4 ]] && echo yes)"
it "and says that the details are missing"
assert_contains "$(jq -r '.hookSpecificOutput.updatedInput.description' <<<"$slow")" "No he podido leer los detalles"
it "a crash asks"
assert_contains "$(echo 'not json' | python3 "$HOOKS/bash-guard.py")" '"ask"'
it "the command and its other options are not changed"
assert_eq '{"command":"git push","timeout":9}' "$(hook 'git push' | jq -c '.hookSpecificOutput.updatedInput | del(.description)')"
it "nothing but reads reached GitHub"
assert_eq "" "$(grep UNEXPECTED "$GH_LOG" || true)"

# The part that decides has to stay small. If it does not fit, drop an action
# from the list: the version that kept growing is the one that failed.
it "bash-guard.py stays under 230 lines"
lines=$(($(wc -l <"$HOOKS/bash-guard.py")))
assert_eq "$lines" "$((lines <= 230 ? lines : 230))"
