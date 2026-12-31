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
    env HOME="$RP/home" XDG_CACHE_HOME="$RP/cache" SPEAK_COMMAND="$RP/speak" SPEAK_STATE="$RP/state" RP_LOG="$RP/log" \
      CLAUDE_CODE_ENTRYPOINT=cli TERM_SESSION_ID="" CLAUDE_PROJECT_DIR="/x/.my-project" "$@" python3 -B "$REPLIES" 2>&1)"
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

mkdir -p "$RP/state"; : >"$RP/state/replies-on"
hook s1 UserPromptSubmit '{}'
it "on, it asks Claude for the spoken line"
assert_contains "$HOUT" 'starts with "> 🔊 "'
it "and silences the session that gets the prompt, by its name"
assert_eq "stop s1" "$HLOG"

hook s1 UserPromptSubmit '{}'
it "the second time it only reminds"
assert_contains "$HOUT" "still on"
mv "$RP/state/replies-on" "$RP/state/x"
hook s1 UserPromptSubmit '{}'
it "turned off halfway, it says so, or Claude would go on writing the line"
assert_contains "$HOUT" "off now"
hook s1 UserPromptSubmit '{}'
it "and only once"
assert_eq "" "$HOUT"
mv "$RP/state/x" "$RP/state/replies-on"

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
hook s2 PostToolUse '{tool_name: "AskUserQuestion"}'
it "and stops being read once it is answered"
assert_eq "stop s2" "$HLOG"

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
assert_eq "0" "$(printf 'null' | env HOME="$RP/home" SPEAK_STATE="$RP/state" CLAUDE_CODE_ENTRYPOINT=cli python3 -B "$REPLIES" 2>&1; echo $?)"

# ── The default and each session ──────────────────────────────────────────────
# The real speak writes the choice, and the hook and the status line have to read the
# same thing in it: three readers of the same files, in two languages.
mkdir -p "$RP/voice/venv/bin"; : >"$RP/voice/model.safetensors"; : >"$RP/voice/venv/bin/python"
rm -rf "$RP/state"
switch() { # tab claudecode args...
  local tab="$1" inside="$2"; shift 2
  env HOME="$RP/home" XDG_CACHE_HOME="$RP/cache" SPEAK_HOME="$RP/voice" SPEAK_STATE="$RP/state" \
    TERM_SESSION_ID="w0t0p0:$tab" CLAUDECODE="$inside" python3 -B "$DOTFILES/scripts/bin/speak" "$@" >/dev/null 2>&1
}
seen() { # tab → what the hook does, then what the status line shows
  local icon
  rm -rf "$RP/cache/speak/asked"
  hook s9 UserPromptSubmit '{}' TERM_SESSION_ID="w0t0p0:$1"
  icon="$(env HOME="$RP/home" SPEAK_STATE="$RP/state" TERM_SESSION_ID="w0t0p0:$1" \
    bash -c 'source "$1"; build_voice_tag' _ "$DOTFILES/claude/statusline.sh" | sed $'s/\x1b\\[[0-9;]*m//g')"
  case "$icon" in "󰗋") icon=shown ;; "󰻔") icon=crossed ;; esac
  printf '%s %s' "$([[ -n "$HOUT" ]] && echo talks || echo silent)" "$icon"
}

start() { # tab source → a session opens, or goes on after a /clear
  hook s9 SessionStart "{source: \"$2\"}" TERM_SESSION_ID="w0t0p0:$1"
}
start AAA startup
it "with the voice never turned on, a session opens silent"
assert_eq "silent crossed" "$(seen AAA)"
it "and opening it adds nothing to the conversation"
start AAA startup
assert_eq "" "$HOUT$HLOG"

switch ZZZ "" claude on
it "on from a terminal leaves the open session as it was"
assert_eq "silent crossed" "$(seen AAA)"
start BBB startup
it "and the next one opens talking"
assert_eq "talks shown" "$(seen BBB)"

switch BBB 1 claude off
it "off from inside Claude Code silences that session"
assert_eq "silent crossed" "$(seen BBB)"
start BBB clear
it "which stays silent after a /clear"
assert_eq "silent crossed" "$(seen BBB)"
start BBB startup
it "and a new one in the same tab opens with the default again"
assert_eq "talks shown" "$(seen BBB)"

switch ZZZ "" claude off
it "off from a terminal leaves the open session talking"
assert_eq "talks shown" "$(seen BBB)"
switch ZZZ "" claude off --all
it "with --all the open ones change too"
assert_eq "silent crossed, silent crossed" "$(seen AAA), $(seen BBB)"
switch ZZZ "" claude on --all
assert_eq "talks shown, talks shown" "$(seen AAA), $(seen BBB)"

slash() { # tab args → /speak as Claude Code hands it over
  hook s9 UserPromptExpansion "{command_name: \"speak\", command_args: \"$2\"}" TERM_SESSION_ID="w0t0p0:$1" \
    SPEAK_COMMAND="$DOTFILES/scripts/bin/speak" SPEAK_HOME="$RP/voice"
  jq -r '"\(.decision): \(.reason)"' <<<"$HOUT"
}
it "/speak off silences the session and never reaches Claude"
assert_eq "block: This session is silent" "$(slash AAA off)"
assert_eq "silent crossed, talks shown" "$(seen AAA), $(seen BBB)"
it "/speak alone changes what the session does"
assert_eq "block: This session talks, from its next reply on" "$(slash AAA "")"
assert_eq "block: This session is silent" "$(slash AAA "")"
it "/speak with anything else explains itself instead of reading it"
assert_contains "$(slash AAA "hola")" "block: Use /speak on"

it "settings.json runs it on the six events it handles"
assert_eq "PostToolUse:AskUserQuestion PreToolUse:AskUserQuestion SessionStart: Stop: UserPromptExpansion:speak UserPromptSubmit:" "$(jq -r '.hooks | to_entries[] | .key as $e | .value[] |
  select(any(.hooks[]; .command == "~/.claude/hooks/speak-replies.py")) | "\($e):\(.matcher // "")"' \
  "$DOTFILES/claude/settings.json" | sort | tr '\n' ' ' | sed 's/ $//')"
