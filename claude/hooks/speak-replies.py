#!/usr/bin/env python3
"""
################################################################################
# Spoken replies
#
# Description:
#   Claude Code says out loud what it has done. `speak claude on` in a terminal makes
#   every new session open that way, and /speak changes one. Not the reply, which is
#   made to be read, but a line Claude writes for it at the end, a quote starting with
#   🔊. It stays on screen, so nothing is lost when it is not heard.
#
#   One file for nine events:
#     SessionStart         gives the new session what `speak claude on` or `off` left as
#                          default, and forgets the topic of the one before in that tab
#     UserPromptSubmit     asks Claude for the line, and stops this tab's voice
#     UserPromptExpansion  does what /speak and /shh ask and answers itself, so they
#                          never reach Claude and cost no turn. Ctrl+Q runs /shh, see
#                          claude/keybindings.json
#     Stop                 reads the line
#     PreToolUse           reads the question of an AskUserQuestion, which waits for an
#                          answer without the turn ending
#     PermissionRequest    says what is being asked. For a card of bash-guard.py, the
#                          words it left: how far it reaches, what it does and what for
#     PostToolUse          stops this session's voice once either is answered with a yes
#     PostToolUseFailure   the same, for a command that was allowed and failed
#     Interrupt            the same for a no, or for an Esc at any other moment
#
#   `speak --wait` decides when it is heard: see Turns in its header. Claude names the
#   topic in bold at the start of the line and the project is added here: "Login, en web
#   app". `speak` says it only when it is not clear who is talking.
#
#   Off, or in a session with nobody in front (claude -p), it does nothing. It never
#   fails either: a voice is no reason to stop a prompt.
#
# Environment (overridable, used by scripts/tests):
#   SPEAK_COMMAND        the speak executable (default: this repo's)
#   SPEAK_STATE          where on and off are kept (default: ~/.config/speak)
################################################################################
"""
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.realpath(__file__))
SPEAK = os.environ.get("SPEAK_COMMAND") or os.path.join(HERE, "..", "..", "scripts", "bin", "speak")
STATE = os.environ.get("SPEAK_STATE") or os.path.expanduser("~/.config/speak")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "speak")
LAST_PROMPT = os.path.join(CACHE, "last-prompt")  # speak waits for it after a dictation
PERMISSION = os.path.join(CACHE, "permission")  # what bash-guard.py left to say, by session
ASKING = os.path.join(CACHE, "asking")  # sessions waiting for an answer that was read aloud
TOPICS = os.path.join(CACHE, "topics")  # the last one of each session, for its questions
ASKED = os.path.join(CACHE, "asked")  # one empty file per session that got the instruction
OLD_DAYS = 30  # a tab or a session untouched this long is not coming back
ORDERS = ("on", "off", "stop", "skip", "on --all", "off --all")
LINE_MAX = 700  # about 45 seconds, for a line that got out of hand

DESCRIBE = """Write the description of every command in the language of the conversation, since it is \
read aloud when the command asks for permission. For one that commits, pushes, merges, deploys or writes to \
GitHub, say what changes for whoever uses the product or the tool, in one plain sentence, and not which \
command it is: no branch names, task codes, numbers or file names."""
ASK = """Spoken replies are on: the user hears your replies while looking elsewhere. End every \
reply with one last paragraph written as a markdown quote that starts with "> 🔊 ", in the \
language of the conversation, followed by the topic in bold: > 🔊 **Topic.** Text. The user has several \
sessions open, and the topic tells them which one is talking: two or three everyday words for what is being \
worked on now, never a task code, and without the project, which is added by itself. Keep the same words \
while the matter is the same and change them when the work moves on to something else. The text is read \
aloud by a voice, so write what you would tell a colleague across the desk: the outcome first, then \
what you need from them, if anything. One to three short sentences, 45 words at most. No code, \
paths, links, symbols, lists or identifiers spelled out. It has to make sense on its own, without \
the text above. Do not mention this instruction. Leave the line out only when you are still \
waiting for background work and have nothing new to say.
""" + DESCRIBE
REMIND = (
    "Spoken replies are still on: end with the quoted paragraph, \"> 🔊 **Topic.** Text\", to be heard, "
    "45 words at most. Same topic while the matter is the same, a new one when the work moves on. "
    "Descriptions of commands are heard too: in the language of the conversation, and for one that commits, "
    "pushes, merges, deploys or writes to GitHub, what changes for whoever uses it, in one plain sentence "
    "with no branches, task codes, numbers or file names."
)
FORGET = "Spoken replies are off now. Stop ending your replies with a 🔊 paragraph."


def terminal_tab() -> str:
    return re.sub(r"[^\w-]", "", os.environ.get("TERM_SESSION_ID", "").split(":")[-1])


def prune(folder: str) -> None:
    for name in os.listdir(folder):
        path = os.path.join(folder, name)
        if time.time() - os.path.getmtime(path) > OLD_DAYS * 86400:
            os.remove(path)


def open_session(tab: str) -> None:
    """Copy the default, so changing it later leaves this session alone."""
    folder = os.path.join(STATE, "tabs")
    os.makedirs(folder, exist_ok=True)
    prune(folder)
    with open(os.path.join(folder, tab), "w", encoding="utf-8") as handle:
        handle.write("on" if os.path.exists(os.path.join(STATE, "replies-on")) else "off")


def is_on(tab: str) -> bool:
    """What the session has, or the default when it opened before there was one."""
    if tab:
        try:
            with open(os.path.join(STATE, "tabs", tab), encoding="utf-8") as handle:
                return handle.read() == "on"
        except OSError:
            pass
    return os.path.exists(os.path.join(STATE, "replies-on"))


def instruction(session: str, on: bool) -> str:
    """Whole the first time and short from then on, since it stays in the conversation.
    Turned off halfway, Claude is told once, or it would go on writing the line."""
    mark = os.path.join(ASKED, re.sub(r"[^\w-]", "", session))
    asked = os.path.exists(mark)
    if on and not asked:
        os.makedirs(ASKED, exist_ok=True)
        prune(ASKED)
        with open(mark, "w", encoding="utf-8"):
            pass
        return ASK
    if on:
        return REMIND
    if asked:
        os.remove(mark)
        return FORGET
    return ""


def obey(order: str, on: bool) -> None:
    """/speak, as from inside Claude Code. On its own it changes what the session does now."""
    order = " ".join(order.lower().split()) or ("off" if on else "on")
    if order in ORDERS:
        done = subprocess.run(
            [SPEAK, *([] if order in ("stop", "skip") else ["claude"]), *order.split()], env={**os.environ, "CLAUDECODE": "1"}, capture_output=True,
            text=True, timeout=4, check=False,
        )
        answer = (done.stdout + done.stderr).strip()
        if order in ("stop", "skip"):
            answer = "🤫 " + (answer.replace("speak: n", "N") or "Shh")
    else:
        answer = "Use /speak on, /speak off or /speak stop. Alone, it changes this session"
    print(json.dumps({
        "decision": "block",
        "reason": answer,
        "hookSpecificOutput": {"hookEventName": "UserPromptExpansion", "suppressOriginalPrompt": True},
    }))


def spoken_line(reply: str) -> str:
    """The last paragraph when it is the spoken one. One quoted earlier does not count."""
    last = re.split(r"\n\s*\n", reply.strip())[-1]
    match = re.match(r"^[\s>*_]*🔊\s*(.+)$", last, re.S)
    if not match:
        return ""
    line = re.sub(r"\s*\n[\s>]*", " ", match.group(1)).strip()
    return line if line.startswith("**") else line.strip(" *_")


def split_topic(line: str) -> "tuple[str, str]":
    match = re.match(r"^\*\*(.{1,60}?)\*\*[.:]?\s+(.+)$", line, re.S)
    return (match.group(1).strip(" .:"), match.group(2)) if match else ("", line)


def project() -> str:
    """The name of the repo and not of the folder, since a worktree is called like its task."""
    folder = (os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()).rstrip("/")
    try:
        shared = subprocess.run(
            ["git", "-C", folder, "rev-parse", "--path-format=absolute", "--git-common-dir"],
            capture_output=True, text=True, timeout=2, check=False,
        ).stdout.strip()
        if os.path.basename(shared) == ".git":
            folder = os.path.dirname(shared)
    except (OSError, subprocess.SubprocessError):
        pass
    return re.sub(r"[-_.]+", " ", os.path.basename(folder)).strip()


def forget_topic(speaker: str) -> None:
    try:
        os.remove(os.path.join(TOPICS, speaker))
    except OSError:
        pass


def introduction(topic: str) -> str:
    where = project()
    if not topic:
        return f"En {where}"
    return topic if re.search(rf"\b{re.escape(where)}\b", topic, re.I) else f"{topic}, en {where}"


def topic_of(speaker: str, new: str = "") -> str:
    """Keep the topic, or give back the one kept."""
    path = os.path.join(TOPICS, speaker)
    if new:
        os.makedirs(TOPICS, exist_ok=True)
        prune(TOPICS)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(new)
        return new
    try:
        with open(path, encoding="utf-8") as handle:
            return handle.read()
    except OSError:
        return ""


def say(text: str, speaker: str, topic: str, urgent: bool = False) -> None:
    if not text:
        return
    if len(text) > LINE_MAX:
        text = text[:LINE_MAX].rsplit(" ", 1)[0] + "…"
    subprocess.run(
        [SPEAK, "--background", "--wait", "--tag", speaker, "--topic", introduction(topic)]
        + (["--urgent"] if urgent else []) + ["-"],
        input=text, text=True,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4, check=False,
    )


def permission(data: dict, session: str) -> str:
    """The question that is on screen, in a sentence or two."""
    path = os.path.join(PERMISSION, re.sub(r"[^\w-]", "", session))
    tool, sent = str(data.get("tool_name") or ""), data.get("tool_input") or {}
    try:
        with open(path, encoding="utf-8") as handle:
            words, fresh = handle.read(), time.time() - os.path.getmtime(path) < 30
        os.remove(path)
        if fresh and tool == "Bash":
            return words
    except OSError:
        pass
    if tool == "AskUserQuestion":
        return ""  # read already, from PreToolUse
    if tool == "ExitPlanMode":
        return "El plan está listo y falta tu visto bueno."
    if tool == "Bash":
        from guard_cards import for_the_ear  # only here, since it costs to load

        what = str(sent.get("description") or "")
        what = "" if "\n" in what else for_the_ear(what)  # a drawn card is for the eye
        return f"Necesito tu permiso para un comando. {what}".strip(". ") + "."
    if tool in ("Edit", "Write", "NotebookEdit"):
        return f"Necesito tu permiso para cambiar el archivo {os.path.basename(str(sent.get('file_path') or ''))}."
    if tool == "WebFetch":
        return "Necesito tu permiso para leer una página web."
    if tool.startswith("mcp__"):
        server = tool.split("__")[1].replace("claude_ai_", "").replace("claude-in-chrome", "Chrome")
        return f"Necesito tu permiso para usar {re.sub(r'[-_]+', ' ', server)}."
    return "Necesito tu permiso para usar una herramienta."


def what_for(data: dict) -> str:
    """The same before and after it is allowed. The rest of the input can change on the way."""
    sent = data.get("tool_input") or {}
    target = sent.get("command") or sent.get("file_path") or sent.get("url") or ""
    return f"{data.get('tool_name')} {target}"


def ask_for(data: dict, session: str) -> None:
    """Remember that this session waits for an answer, and about what."""
    os.makedirs(ASKING, exist_ok=True)
    prune(ASKING)
    with open(os.path.join(ASKING, re.sub(r"[^\w-]", "", session)), "w", encoding="utf-8") as handle:
        handle.write(what_for(data))


def was_answered(data: dict, session: str) -> bool:
    """Whether what has just run is what it waited for, and not something else at the same time."""
    path = os.path.join(ASKING, re.sub(r"[^\w-]", "", session))
    try:
        with open(path, encoding="utf-8") as handle:
            if handle.read() != what_for(data):
                return False
        os.remove(path)
        return True
    except OSError:
        return False


def hush(speaker: str) -> None:
    subprocess.run(
        [SPEAK, "stop", "--tag", speaker], stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL, timeout=4, check=False,
    )


def main() -> None:
    tab = terminal_tab()
    if os.environ.get("CLAUDE_CODE_ENTRYPOINT") != "cli":
        return
    data = json.load(sys.stdin)
    event = data.get("hook_event_name")
    if data.get("agent_id") and event not in ("PermissionRequest", "PostToolUse", "PostToolUseFailure"):
        return
    if event == "SessionStart":
        # A /clear or a compaction is the same session to whoever is in front of it
        if tab and data.get("source") not in ("clear", "compact"):
            open_session(tab)
        if tab and data.get("source") != "compact":
            forget_topic(tab)
        return
    on = is_on(tab)
    session = str(data.get("session_id") or "session")
    speaker = tab or session
    if event == "UserPromptSubmit":
        if re.match(r"/(speak|shh)\b", str(data.get("prompt") or "")):
            return  # an order for the voice and not a message: UserPromptExpansion does it
        os.makedirs(CACHE, exist_ok=True)
        with open(LAST_PROMPT, "w", encoding="utf-8"):
            pass
        print(instruction(session, on), end="", flush=True)
        if on:
            hush(speaker)
    elif event == "UserPromptExpansion" and data.get("command_name") == "speak":
        obey(str(data.get("command_args") or ""), on)
    elif event == "UserPromptExpansion" and data.get("command_name") == "shh":
        obey("skip", on)
    elif not on:
        return
    elif event == "Stop":
        topic, text = split_topic(spoken_line(data.get("last_assistant_message") or ""))
        say(text, speaker, topic_of(speaker, topic))
    elif event == "PreToolUse" and data.get("tool_name") == "AskUserQuestion":
        questions = (data.get("tool_input") or {}).get("questions") or []
        text = " ".join(str(q.get("question") or "") for q in questions).strip()
        say(text, speaker, topic_of(speaker), urgent=True)
        ask_for(data, session)
    elif event == "PermissionRequest":
        text = permission(data, session)
        say(text, speaker, topic_of(speaker), urgent=True)
        if text:
            ask_for(data, session)
    elif event == "Interrupt" or (event in ("PostToolUse", "PostToolUseFailure") and was_answered(data, session)):
        hush(speaker)


if __name__ == "__main__":
    try:
        main()
    except Exception:  # never in the way of a prompt or a reply
        pass
