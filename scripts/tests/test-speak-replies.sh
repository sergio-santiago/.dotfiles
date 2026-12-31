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
[[ "$1" == stop ]] && { echo "stop $3" >>"$RP_LOG"; exit; }
# --background --wait --tag X --topic Y [--urgent] -
echo "say [$4|$6]$([[ "$7" == --urgent ]] && echo " urgent") $(cat)" >>"$RP_LOG"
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
SPOKEN=$'Hecho.\n\n| a | b |\n\n> 🔊 **Footer.** Ya está arreglado.\n> Falta que lo pruebes.'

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
it "only the last paragraph is read, in one line, with its topic apart"
assert_eq "say [s1|Footer, en my project] Ya está arreglado. Falta que lo pruebes." "$HLOG"

hook s2 Stop "$(reply $'> **🔊 Con adornos.**')"
it "bold around the line does not get in the way, and the project stands for a missing topic"
assert_eq "say [s2|En my project] Con adornos." "$HLOG"

git init -q "$RP/web-app"
git -C "$RP/web-app" -c user.name=x -c user.email=x@x -c commit.gpgsign=false commit -q --allow-empty -m x
git -C "$RP/web-app" worktree add -q "$RP/task-12" 2>/dev/null
hook s3 Stop "$(reply "$SPOKEN")" CLAUDE_PROJECT_DIR="$RP/task-12"
it "in a worktree the project is the repo, not the folder named like the task"
assert_contains "$HLOG" "say [s3|Footer, en web app]"
hook s3 Stop "$(reply '> 🔊 **Informes de Web App.** Ya.')" CLAUDE_PROJECT_DIR="$RP/web-app"
it "and it is not said twice when the topic has it"
assert_contains "$HLOG" "say [s3|Informes de Web App]"

hook s2 Stop "$(reply $'🔊 Un ejemplo.\n\nY aquí sigue la respuesta.')"
it "a line that is not the last paragraph is not read"
assert_eq "" "$HLOG"
hook s2 Stop "$(reply 'Sin línea.')"
it "nor is a reply without one"
assert_eq "" "$HLOG"

hook s3 Stop "$(reply '> 🔊 **Rapidez.** Ya.')" CLAUDE_PROJECT_DIR=/x/api
it "but a project inside another word is not the project"
assert_contains "$HLOG" "say [s3|Rapidez, en api]"

hook s2 PreToolUse '{tool_name: "AskUserQuestion", tool_input: {questions: [{question: "¿Seguimos?", options: []}]}}'
it "a question with options is read, ahead of the rest"
assert_eq "say [s2|En my project] urgent ¿Seguimos?" "$HLOG"
hook s1 PreToolUse '{tool_name: "AskUserQuestion", tool_input: {questions: [{question: "¿Vale?"}]}}'
it "with the topic its session had"
assert_eq "say [s1|Footer, en my project] urgent ¿Vale?" "$HLOG"
hook s2 PostToolUse '{tool_name: "AskUserQuestion"}'
it "and stops being read once it is answered"
assert_eq "stop s2" "$HLOG"
hook s1 PostToolUseFailure '{tool_name: "AskUserQuestion"}'
it "or when what was allowed fails"
assert_eq "stop s1" "$HLOG"
hook s2 PostToolUse '{tool_name: "Bash"}'
it "a command nobody was asked about stops nothing"
assert_eq "" "$HLOG"

# ── Permissions ─────────────────────────────────────────────────────────────
mkdir -p "$RP/cache/speak/permission"
echo "Permiso crítico: push a main en web. Sube el arreglo." >"$RP/cache/speak/permission/s1"
hook s1 PermissionRequest '{tool_name: "Bash", tool_input: {command: "git push", description: "a\ncard"}}'
it "a card is said with the words it left, ahead of the rest"
assert_eq "say [s1|Footer, en my project] urgent Permiso crítico: push a main en web. Sube el arreglo." "$HLOG"
hook s1 PostToolUse '{tool_name: "Bash", tool_input: {command: "ls"}}'
it "it goes on when something else ends meanwhile"
assert_eq "" "$HLOG"
hook s1 PostToolUse '{tool_name: "Bash", tool_input: {command: "git push", description: "a"}}'
it "and it stops when the command goes ahead"
assert_eq "stop s1" "$HLOG"
hook s1 PermissionRequest '{tool_name: "Bash", tool_input: {command: "make link", description: "Enlaza los comandos nuevos"}}'
it "any other command is said with what Claude wrote about it, and never with the words of an old card"
assert_eq "say [s1|Footer, en my project] urgent Necesito tu permiso para un comando. Enlaza los comandos nuevos." "$HLOG"
hook s1 PermissionRequest '{tool_name: "Write", tool_input: {file_path: "/a/b/notas.md"}}'
it "a file is said by its name"
assert_contains "$HLOG" "cambiar el archivo notas.md."
hook s1 PermissionRequest '{tool_name: "AskUserQuestion", tool_input: {}}'
it "a question is not said twice"
assert_eq "" "$HLOG"
hook s1 PermissionRequest '{tool_name: "Bash", agent_id: "a1", tool_input: {}}'
it "a subagent that needs permission does talk, since it holds everything up"
assert_contains "$HLOG" "Necesito tu permiso"
hook s1 PostToolUse '{tool_name: "Bash", agent_id: "a1", tool_input: {}}'
it "and stops when it gets it"
assert_eq "stop s1" "$HLOG"
hook s1 PermissionRequest '{tool_name: "mcp__claude_ai_Google_Docs__update_doc", tool_input: {}}'
it "a connector is said by its name"
assert_contains "$HLOG" "para usar Google Docs."
hook s1 Interrupt '{}'
it "and a no, or an Esc, silences it like a yes"
assert_eq "stop s1" "$HLOG"
hook s1 UserPromptSubmit '{prompt: "/shh"}'
it "the orders for the voice are not taken for a message"
assert_eq "" "$HLOG$HOUT"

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

hook s9 Stop "$(reply "$SPOKEN")" TERM_SESSION_ID=w0t0p0:BBB
start BBB compact
hook s9 PermissionRequest '{tool_name: "Write", tool_input: {}}' TERM_SESSION_ID=w0t0p0:BBB
it "a compaction keeps the topic"
assert_contains "$HLOG" "[BBB|Footer, en my project]"
start BBB clear
hook s9 PermissionRequest '{tool_name: "Write", tool_input: {}}' TERM_SESSION_ID=w0t0p0:BBB
it "and a new conversation does not take the one of the last"
assert_contains "$HLOG" "[BBB|En my project]"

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
hook s9 UserPromptExpansion '{command_name: "shh", command_args: ""}' TERM_SESSION_ID=w0t0p0:AAA \
  SPEAK_COMMAND="$DOTFILES/scripts/bin/speak" SPEAK_HOME="$RP/voice"
it "/shh skips what is being said, without reaching Claude either"
assert_eq "block: 🤫 Nothing was playing" "$(jq -r '"\(.decision): \(.reason)"' <<<"$HOUT")"
it "and Ctrl+Q runs it"
assert_eq "command:shh" "$(jq -r '.bindings[].bindings["ctrl+q"]' "$DOTFILES/claude/keybindings.json")"
it "/speak with anything else explains itself instead of reading it"
assert_contains "$(slash AAA "hola")" "block: Use /speak on"

it "settings.json runs it on the nine events it handles"
assert_eq "Interrupt: PermissionRequest: PostToolUse: PostToolUseFailure: PreToolUse:AskUserQuestion SessionStart: Stop: UserPromptExpansion:speak|shh UserPromptSubmit:" "$(jq -r '.hooks | to_entries[] | .key as $e | .value[] |
  select(any(.hooks[]; .command == "~/.claude/hooks/speak-replies.py")) | "\($e):\(.matcher // "")"' \
  "$DOTFILES/claude/settings.json" | sort | tr '\n' ' ' | sed 's/ $//')"
