#!/usr/bin/env bash
################################################################################
# Tests for claude/hooks/speak-replies.py
#
# A fake speak writes down what it was asked to say. The hook runs before every
# prompt and after every reply of every session, so half of these are about when it
# must do nothing.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

REPLIES="$DOTFILES/claude/hooks/speak-replies.py"
RP="$(mktemp -d "$SCRATCH/replies.XXXXXX")"
mkdir -p "$RP/home"
cat >"$RP/speak" <<'FAKE'
#!/usr/bin/env bash
if [[ "$1" == stop ]]; then echo "stop $3" >>"$RP_LOG"; else echo "say [$4] $(cat)" >>"$RP_LOG"; fi
FAKE
chmod +x "$RP/speak"

hook() { # session event json-fields [env...]
  local session="$1" event="$2" fields="$3"; shift 3
  : >"$RP/log"
  HOUT="$(jq -nc --arg s "$session" --arg e "$event" "{session_id: \$s, hook_event_name: \$e} + $fields" |
    env HOME="$RP/home" XDG_CACHE_HOME="$RP/cache" SPEAK_COMMAND="$RP/speak" SPEAK_REPLIES_FLAG="$RP/on" RP_LOG="$RP/log" \
      CLAUDE_CODE_ENTRYPOINT=cli CLAUDE_PROJECT_DIR="/x/.my-project" "$@" python3 -B "$REPLIES" 2>&1)"
  HRC=$?
  HLOG="$(cat "$RP/log")"
}
reply() { jq -nc --arg m "$1" '{last_assistant_message: $m}'; }
SPOKEN=$'Hecho.\n\n| a | b |\n\n🔊 Ya está arreglado.\nFalta que lo pruebes.'

hook s1 UserPromptSubmit '{}'
it "off, it adds nothing to a prompt"
assert_eq "" "$HOUT$HLOG"
hook s1 Stop "$(reply "$SPOKEN")"
it "and reads nothing"
assert_eq "" "$HLOG"

: >"$RP/on"
hook s1 UserPromptSubmit '{}'
it "on, it asks Claude for the spoken line"
assert_contains "$HOUT" "starts with 🔊"
it "and silences the session that gets the prompt, by its name"
assert_eq "stop s1" "$HLOG"

hook s1 Stop "$(reply "$SPOKEN")"
it "only the last paragraph is read, in one line and without its mark"
assert_eq "say [s1] Ya está arreglado. Falta que lo pruebes." "$HLOG"

hook s2 Stop "$(reply "$SPOKEN")"
it "another session says its project first"
assert_eq "say [s2] my project. Ya está arreglado. Falta que lo pruebes." "$HLOG"
hook s2 Stop "$(reply "$SPOKEN")"
it "and does not repeat it while it is the same one"
assert_not_contains "$HLOG" "my project"

hook s2 Stop "$(reply $'> **🔊 Con adornos.**')"
it "a quote or bold around the line does not get in the way"
assert_eq "say [s2] Con adornos." "$HLOG"

hook s2 Stop "$(reply $'🔊 Un ejemplo.\n\nY aquí sigue la respuesta.')"
it "a line that is not the last paragraph is not read"
assert_eq "" "$HLOG"
hook s2 Stop "$(reply 'Sin línea.')"
it "nor is a reply without one"
assert_eq "" "$HLOG"

hook s2 PreToolUse '{tool_name: "AskUserQuestion", tool_input: {questions: [{question: "¿Seguimos?", options: []}]}}'
it "a question with options is read"
assert_eq "say [s2] ¿Seguimos?" "$HLOG"

hook s2 Stop "$(reply "$SPOKEN")" CLAUDE_CODE_ENTRYPOINT=sdk-cli
it "a session with nobody in front never talks"
assert_eq "" "$HLOG"
hook s2 Stop "$(reply "$SPOKEN" | jq -c '. + {agent_id: "a1"}')"
it "nor does a subagent"
assert_eq "" "$HLOG"

hook s2 Stop "$(reply "$SPOKEN")" SPEAK_COMMAND=/nonexistent
it "without speak it still ends well and says nothing on screen"
assert_eq "0" "$HRC$HOUT"
it "and so it does with an input that is not JSON"
assert_eq "0" "$(printf 'null' | env HOME="$RP/home" SPEAK_REPLIES_FLAG="$RP/on" CLAUDE_CODE_ENTRYPOINT=cli python3 -B "$REPLIES" 2>&1; echo $?)"

it "settings.json runs it on the three events it handles"
assert_eq "PreToolUse:AskUserQuestion Stop: UserPromptSubmit:" "$(jq -r '.hooks | to_entries[] | .key as $e | .value[] |
  select(any(.hooks[]; .command == "~/.claude/hooks/speak-replies.py")) | "\($e):\(.matcher // "")"' \
  "$DOTFILES/claude/settings.json" | sort | tr '\n' ' ' | sed 's/ $//')"
