#!/usr/bin/env bash
################################################################################
# Tests for claude/hooks/bash-guard.py
#
# Tested from both sides, like the secret screen. A guard that lets a write
# through does it with nobody asked. A guard that asks on every read is
# the reason it exists, so a safe command that starts asking again is a failure
# too.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

GUARD="$DOTFILES/claude/hooks/bash-guard.py"

# Prints allow, ask, or "-" when the hook stays out of the decision.
guard() { # command [cwd]
  local out
  out="$(jq -n --arg c "$1" --arg d "${2:-/Users/x/project}" \
    '{tool_name: "Bash", tool_input: {command: $c}, cwd: $d}' | TMPDIR=/var/folders/xy/T/ python3 "$GUARD")"
  if [[ -z "$out" ]]; then echo "-"; else jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"; fi
}

expect() { # decision command [cwd]
  it "$1: $2${3:+  (in $3)}"
  assert_eq "$1" "$(guard "$2" "${3:-}")"
}

# ── gh api: reads go through ────────────────────────────────────────────────
expect allow 'gh api repos/o/r/pulls/1/comments'
expect allow 'gh api repos/o/r/pulls --paginate --jq ".[] | .title"'
expect allow "gh api repos/o/r/contents/README.md -q '.content' | base64 -d"
expect allow 'gh api -X GET search/issues -f q=repo:o/r'
expect allow 'gh api --method=get repos/o/r'
expect allow 'gh api repos/o/r 2>/dev/null | jq .name'
expect allow 'gh api repos/o/r 2>&1 | head -20'
expect allow "gh api graphql -f query='{ viewer { login } }'"
expect allow 'gh api repos/o/r/pulls && gh api repos/o/r/issues'
expect allow 'cd ~/project && gh api repos/o/r'

# ── gh api: writes ask ──────────────────────────────────────────────────────
expect ask 'gh api -X POST repos/o/r/issues'
expect ask 'gh api -XDELETE repos/o/r'
expect ask 'gh api --method PATCH repos/o/r -f name=x'
expect ask 'gh api repos/o/r/issues -f title=x'
expect ask 'gh api repos/o/r/issues -Ftitle=x'
expect ask 'gh api repos/o/r/issues --input body.json'
expect ask "gh api graphql -f query='mutation { addStar(input: {}) { clientMutationId } }'"
expect ask 'gh api repos/o/r | jq . && gh api -X PUT repos/o/r/topics'
expect ask 'echo $(gh api -X DELETE repos/o/r)'
expect ask "gh api repos/o/r -q '.name"

# ── gh api: the question says what it writes ────────────────────────────────
reason() { jq -n --arg c "$1" '{tool_input: {command: $c}}' | python3 "$GUARD" | jq -r '.hookSpecificOutput.permissionDecisionReason'; }
it "a REST write names its method and endpoint, not its body"
assert_eq "Writes to GitHub: POST repos/o/r/pulls/1/comments/2/replies" \
  "$(reason 'gh api repos/o/r/pulls/1/comments/2/replies -f body="Done in abc: a long reply" --jq .html_url')"
it "the endpoint is found after the options too"
assert_eq "Writes to GitHub: PATCH repos/o/r" "$(reason 'gh api -f name=x --method PATCH repos/o/r')"
it "a GraphQL write names its mutations"
assert_eq "Writes to GitHub: GraphQL mutation addReply, resolveThread" \
  "$(reason "gh api graphql -f query='mutation(\$t:ID!){addReply(input:{id:\$t}){id} resolveThread(input:{id:\$t}){id}}'")"
it "several writes are all in the question"
assert_eq "Writes to GitHub: DELETE repos/o/a · DELETE repos/o/b" \
  "$(reason 'gh api -X DELETE repos/o/a && gh api -X DELETE repos/o/b')"

# Heredoc bodies are data, not commands
expect allow $'cat <<EOF\ngh api -X DELETE repos/o/r\nEOF'

# ── everything else is left to the normal rules ─────────────────────────────
expect - 'git status'
expect - 'gh pr view 1'
expect - 'npm run format'
expect - 'gh api repos/o/r > out.json'
expect - 'gh api repos/o/r | sh'
expect - 'cat $(gh api repos/o/r -q .name)'
expect - 'gh api repos/o/r && git push'
expect - 'gh api repos/o/r && rm -rf build'
expect - 'rm -f login.out'
expect - 'git reset --hard'
