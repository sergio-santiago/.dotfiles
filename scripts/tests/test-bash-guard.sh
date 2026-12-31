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
  "pr view feature/x "*) exit 1 ;;
  "pr view 8 "*) printf '%s' '{"number":8,"title":"feat: list","body":"","state":"OPEN","baseRefName":"feature/dev-1-a-branch-with-a-name-too-long-for-one-line-of-it","headRefName":"feature/y","isDraft":false,"changedFiles":1,"mergeable":"CONFLICTING","reviewDecision":"","reviewRequests":[],"statusCheckRollup":[]}' ;;
  "pr view"*) printf '%s' '{"number":12,"title":"feat: reports","body":"The list shows every report, with a link.\n\n## Limits\n\nTwo","state":"OPEN","baseRefName":"main","headRefName":"feature/x","isDraft":false,"changedFiles":3,"mergeable":"MERGEABLE","reviewDecision":"APPROVED","reviewRequests":[{"login":"luis"},{"name":"Core"}],"statusCheckRollup":[{"name":"unit","conclusion":"SUCCESS"},{"name":"docs","conclusion":"SKIPPED"},{"name":"lint","conclusion":"FAILURE"},{"name":"e2e","status":"IN_PROGRESS","conclusion":""}]}' ;;
  *"e[]=staging") printf '{"data":{"repository":{"defaultBranchRef":{"name":"main"},"head":{"oid":"bbb"},"deployments":{"nodes":[]}}}}' ;;
  "api graphql -f query=query(\$o"*) printf '{"data":{"repository":{"defaultBranchRef":{"name":"main"},"files":{"entries":[{"name":"deploy.yaml"}]},"head":{"oid":"bbb","statusCheckRollup":{"state":"SUCCESS"}},"deployments":{"nodes":[{"createdAt":"2026-01-01T10:00:00Z","commit":{"oid":"aaa"},"latestStatus":{"state":"SUCCESS"}}]}}}}' ;;
  "api repos/o/web/compare/aaa...bbb"*) printf '[2,0,["fix: date (#8)","feat: filter (#9)"]]' ;;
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
  # A branch where Ana has a commit in GitHub that is not here
  git switch -qc feature/y; echo d >d.txt; git add d.txt; fake_git commit -qm "feat: from Ana" --author "Ana <ana@example.com>"
  git push -q origin feature/y; git reset -q --hard main; git switch -q main
  git switch -qc feature/x; echo b >b.txt; git add b.txt; fake_git commit -qm "feat: second"
  echo c >c.txt; git add c.txt; echo changed >>a.txt
  mkdir -p .github/workflows; echo x >.github/workflows/deploy.yaml
  git remote set-url origin https://example.invalid/o/web.git
)
git clone -q "$G/remote.git" "$G/clone"

# Runs the hook with only $G/free as a temporary folder, since the scratch is one
hook() { # command [cwd]
  jq -n --arg c "$1" --arg d "${2:-$G/web}" '{tool_input: {command: $c, description: "d", timeout: 9}, cwd: $d}' |
    PATH="$G/bin:$PATH" XDG_CACHE_HOME="$G/cache" PYTHONDONTWRITEBYTECODE=1 python3 -c '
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
has $'   █▀▄▀█ █▀▀ █▀█ █▀▀ █▀▀                                       🛑 CRÍTICO\n   █ ▀ █ ██▄ █▀▄ █▄█ ██▄                                     PR #12 · web\n\n   ●━━━' 'gh pr merge 12 -R o/web --squash'
has $'━━━ 🔀 ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄○\n   local                rama                    MAIN           producción' 'gh pr merge 12 -R o/web'
has $'\n   The list shows every report, with a link.\n\n   ✅  Está aprobada\n   ❌  La CI está mal: lint\n   ⏳  La CI no ha acabado: 1 paso pendiente\n\n   3 archivos  ·  feature/x' 'gh pr merge 12 -R o/web'
has 'PR #12 · web' 'gh api -X PUT repos/o/web/pulls/12/merge-async -f sha=abc'
has 'Se salta las reglas' 'gh pr merge 12 --admin'
has 'Borra la rama después' 'gh pr merge 12 -d'
has 'debajo en el stack' 'gh stack merge 12'
has 'No he podido leer la PR' 'gh pr merge 404'
for c in 'comment 404 --body hi' 'edit 404 --title t' 'review 404 --approve' 'ready 404' 'close 404'; do has 'PR #404 · web' "gh pr $c"; done
has $'OTRA RAMA          main      producción' 'gh pr merge 8 -R o/web'
has $'❌  Tiene conflictos con esa rama\n   👀  Nadie la ha aprobado\n   👀  No tiene CI' 'gh pr merge 8 -R o/web'
has 'hacia feature/dev-1-a-branch-with-a-name-too-long-for-one-line-of-it' 'gh pr merge 8 -R o/web'
deploy='gh workflow run deploy.yaml -R o/web --ref main -f environment=prod -f tag=latest'
has $'━━━ 🚀\n   local                rama                   main            PRODUCCIÓN' "$deploy"
has $'   Entran 2 cambios desde el último deploy\n\n   #9  feat: filter\n   #8  fix: date' "$deploy"
has $'✅  La CI de main está bien\n\n   último deploy hace ' "$deploy"
has 'Sale de la rama feature/x, no de main' "${deploy/--ref main/--ref feature/x}"
has 'no sé qué cambios entran' "${deploy/prod/staging}"
has $'━━━ 🤖\n   local                                                   GITHUB ACTIONS' 'gh workflow run lint.yaml'
has $'\n   Según Claude: d\n' 'gh workflow run lint.yaml'
has 'CRÍTICO' 'git push origin HEAD:main'
has $'\n   ·  feat: second' 'git push origin HEAD:main'
has $'   PUSH A TU RAMA                                               🔶 REMOTO\n\n\n   ●━━━' 'git push'
has 'sin PR abierta  ·  web  ·  feature/x' 'git push'
has $'🚨  Pisa 1 commit de Ana que ya está en GitHub' 'git push --force-with-lease origin feature/y'
has 'no encuentro nope en este ordenador' 'git push origin nope'
has $'█▀█ █ █ █▀ █ █                                              🛑' 'git push --all'
has 'No pisa a nadie, según tu último fetch' 'git push --force origin main:main'
has 'Se pierde 1 commit que solo está ahí' 'git push origin --delete feature/y'
has $'   COMMIT                                                        🔹 LOCAL\n\n\n   📝 ┄┄┄' 'git commit -m x'
has $'\n   feat: x\n\n   ·  one\n   ·  two\n\n   feature/x  ·  web  ·  1 archivo' $'git commit -m "feat: x" -m "- one\n- two"'
has '2 archivos' 'git commit -qam "feat: x"'
has $'\n   feat: second\n\n   🔁  Cambia el último commit, no crea otro' 'git commit --amend --no-edit'
has $'   Pone 1 commit encima de origin/main\n\n   ·  feat: second' 'git rebase origin/main'
has '1 commit solo está ahí, ni en otra rama ni en GitHub' 'git branch -D feature/x'
has 'Sus commits están también en otro sitio' 'git branch -D main'
printf 'The list shows every report, with a link.\n\n## Limits\n\nTwo, changed' >"$G/body.md"
has $'\n   Limits\n   −  Two\n   +  Two, changed\n\n   PR #12 · web  ·  feat: reports' "gh pr edit 12 --body-file $G/body.md"
{ printf 'The list shows every report, with a link.\n\n## Limits\n'; printf '\nLine %s' 1 2 3 4 5 6 7 8; printf '\n\n## 👁 Screens\n\n![a](b)\n'; } >"$G/long-body.md"
has $'   Cambian 2 de sus 3 apartados\n\n   ~  Limits     +8 −1 líneas\n   +  Screens    apartado nuevo, 1 captura nueva' "gh pr edit 12 --body-file $G/long-body.md"
has '+  Revisor: ana' 'gh pr edit 12 --add-reviewer ana'
has 'Avisa a luis, Core' 'gh pr ready 12'
has $'\n   t\n\n   The list shows every report, with a link.\n\n   ## Limits\n\n   Two, changed\n\n   web  ·  en borrador  ·  feature/x → main' "gh pr create -R o/web --draft --base main --title t --body-file $G/body.md"
has $'   Apartados: Limits, Screens\n\n   🔎  El texto tiene ' "gh pr create -R o/web --title t --body-file $G/long-body.md"
has $'\n   It\'s done\n\n   PR #12 · web  ·  feat: reports' "gh pr comment 12 --body \"It's done\""
has 'APROBAR UNA PR' 'gh pr review 12 --approve'
has $'   RESPONDER A ANA ' 'gh api repos/o/web/pulls/12/comments/5/replies -f body=Done'
has $'\n   ▏ Why this?\n\n   Done\n\n   PR #12 · web' 'gh api repos/o/web/pulls/12/comments/5/replies -f body=Done'
thread="gh api graphql -f query='mutation(\$t:ID!,\$b:String!){addPullRequestReviewThreadReply(input:{pullRequestReviewThreadId:\$t,body:\$b}){clientMutationId} resolveReviewThread(input:{threadId:\$t}){clientMutationId}}' -f t=PRRT_x -f b=Done"
has $'\n   ▏ Why this?\n\n   Done\n\n   ✅  Y cierra el hilo\n\n   PR #12 · web  ·  feat: reports' "$thread"
has $'\n   Según Claude: d\n\n   DELETE repos/o/web/git/refs/heads/x' 'gh api -X DELETE repos/o/web/git/refs/heads/x'

# ── The words for the ear ───────────────────────────────────────────────────
aloud() { hook "$1" >/dev/null; cat "$G/cache/speak/permission/session"; }
it "a commit is said with its reach, the action and what Claude says it is for"
assert_eq "Permiso local: guardar un commit. d." "$(aloud 'git commit -m x')"
it "a merge is said as critical, in plain words and without the marks of the card"
merge="$(aloud 'gh pr merge 12')"
assert_contains "$merge" "Permiso crítico: mergear una PR."
assert_eq "" "$(grep -E '[·🚨✅👀]|#|web' <<<"$merge" || true)"
it "a comment reaches GitHub, and its text is not read out"
assert_eq "Permiso remoto: comentar en una PR. d." "$(aloud 'gh pr comment 12 -b "Some long text"')"
it "a PR is said with the sentence of its summary that tells what is new"
printf '> [!TIP]\n> El aviso solo traía un enlace. Ahora trae también el comentario.\n>\n> Lo nota el equipo.\n' >"$G/es.md"
assert_eq "Permiso remoto: abrir una PR. Ahora trae también el comentario." "$(aloud "gh pr create -t 'feat: x' --body-file $G/es.md")"

ear() { (cd "$HOOKS" && PYTHONDONTWRITEBYTECODE=1 python3 -c 'import sys, guard_cards as g; print(g.for_the_ear(sys.argv[1]))' "$1"); }
it "codes, numbers and branches are left out"
assert_eq "Sube el arreglo de las facturas." "$(ear 'Sube el arreglo de las facturas de DEV-1234 (PR #567).')"
assert_eq "Despliega el buscador" "$(ear 'Despliega el buscador, con las PR 8914 y 9077')"
it "a text in English is not read by a Spanish voice"
assert_eq "" "$(ear 'Push the panel branch to GitHub')"
it "«hasta ahora» tells how it was, and not what is new"
assert_eq "El equipo recibe un aviso." "$(ear 'El equipo recibe un aviso. Hasta ahora había que entrar en la web.')"

# An emoji that ends in U+FE0F is one column in some terminals, and would move the
# line. Every card has to fit in its width, whatever the title or the text.
it "the emoji have a width that all terminals agree on, and no line is too long"
assert_eq "" "$(cd "$HOOKS" && PYTHONDONTWRITEBYTECODE=1 python3 -c '
import guard_cards as g
source = open("guard_cards.py", encoding="utf-8").read()
if "\ufe0f" in source: print("U+FE0F")
print(*sorted({c for c in source if c > "\u2600" and g.columns(c) != 2}), end="")
titles = [t for _, _, t in g.GH.values()] + [t for _, t in g.GIT_LOCAL.values()] + ["PUSH A MASTER", "X" * 90, "ÑU"]
for level in g.REACH:
    for title in titles:
        for stops in (["local", "GitHub"], ["local", "rama", "main", "producción"], ["local", "rama", "otra rama", "master", "producción"]):
            for stop in range(len(stops)):
                card = g.draw(level, "📝", title, stops, stop, "✅ word " * 300, ["🚨  " + "alert " * 20], ["a" * 60, "b" * 60], "PR #12345 · a-repository")
                wide = max(map(g.columns, card.split("\n")))
                if wide > g.WIDTH + 3 or len(card.split("\n")) > g.ROWS: print(level, title, stop, wide, len(card.split("\n")))')"
it "every critical title can be drawn in big letters, and fits"
assert_eq "" "$(cd "$HOOKS" && PYTHONDONTWRITEBYTECODE=1 python3 -c '
import guard_cards as g
titles = [t for level, _, t in g.GH.values() if level == g.CRITICAL] + ["DEPLOY", "TAG", "ELIMINAR RAMA", "PUSH A MASTER"]
print(*[t for t in titles if "B" in t or not g.big(t) or g.columns(g.big(t)[0] + g.CRITICAL) + 2 > g.WIDTH], end="")')"

it "a long text says how much of it is missing, and fits"
for ((i = 0; i < 90; i++)); do echo "Line $i of a long text to publish"; done >"$G/long.md"
long="$(shown "gh pr comment 12 --body-file $G/long.md")"
assert_contains "$long" "🔎  Faltan "
it "a long card stays under the limit of Claude Code"
assert_eq "${#long}" "$((${#long} < 1990 ? ${#long} : 1990))"
it "and is short enough to keep its title on screen"
rows=$(($(wc -l <<<"$long")))
assert_eq "$rows" "$((rows <= 22 ? rows : 22))"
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
